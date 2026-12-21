use crate::{
    Engine, Request, Result, Trigger,
    control::{Control, Event},
    system, terminal,
};
use serde_json::{Value, json};
use std::{
    fs::File,
    io::{self, ErrorKind, IsTerminal, Read, Write},
    sync::Arc,
    thread::{self, JoinHandle},
    time::{Duration, Instant, SystemTime, UNIX_EPOCH},
};
use zeroize::Zeroizing;

const MIC: &str = "Mikrofon unterbrochen. Prüfe das Eingabegerät in PipeWire.";
const LIMIT: Duration = Duration::from_secs(8 * 60);
const TICK: Duration = Duration::from_millis(10);
const DISPLAY: &str = "Der Mikrofonpegel kann nicht angezeigt werden.";
pub const SESSION: &str = "Sitzung gesperrt, inaktiv oder nicht erkennbar. Prüfe loginctl und bei Hyprland auch hyprctl locked.";

pub trait Backend: Send + Sync + 'static {
    fn call(&self, op: &str, data: Value) -> Result<Value>;
    fn feed(&self, job: &str, pcm: &[u8]) -> i32;
}
impl Backend for Engine {
    fn call(&self, op: &str, data: Value) -> Result<Value> {
        self.call(op, data)
    }
    fn feed(&self, job: &str, pcm: &[u8]) -> i32 {
        self.feed(job, pcm)
    }
}

struct Session<'a> {
    control: &'a Control,
    id: String,
    checked: Instant,
    tty: Option<File>,
}

impl<'a> Session<'a> {
    fn new(control: &'a Control, tty: Option<File>) -> Result<Self> {
        Ok(Self {
            control,
            id: system::active_session().ok_or(SESSION)?,
            checked: Instant::now(),
            tty,
        })
    }

    fn event(&mut self, force: bool) -> Result<Event> {
        if system::interrupted() {
            return Ok(Event::Cancel);
        }
        if force || self.checked.elapsed() >= Duration::from_secs(2) {
            if system::active_session().as_deref() != Some(self.id.as_str()) {
                return Ok(Event::Cancel);
            }
            self.checked = Instant::now();
        }
        match (self.control.event()?, &mut self.tty) {
            (Event::Continue, Some(tty)) => terminal::dictation_event(tty),
            (event, _) => Ok(event),
        }
    }
}

fn level(data: &[u8]) -> u16 {
    data.as_chunks::<2>()
        .0
        .iter()
        .map(|pair| i16::from_le_bytes(*pair).unsigned_abs())
        .max()
        .unwrap_or(0)
}

fn draw(level: u16, peak: &mut u16, tty: &mut dyn Write) -> Result<()> {
    *peak = (*peak).max(level);
    let bars = (20.0 * (f32::from(level) / 32768.0).sqrt()).round() as usize;
    let tenths = (u32::from(*peak) * 1000 + 16384) / 32768;
    write!(
        tty,
        "\rPegel [{}{}]  Spitze {:>3},{} %",
        "█".repeat(bars),
        "·".repeat(20 - bars),
        tenths / 10,
        tenths % 10
    )
    .map_err(|_| DISPLAY.into())
}

/// Only 100 ms of PCM in memory. This path takes neither a database nor an API client.
pub fn meter(input: Option<&str>, control: &Control, tty: &mut impl Write) -> Result<()> {
    const SAMPLES: usize = 5 * 24_000;
    let recorder = system::prepare_recorder(input)?;
    let mut session = Session::new(control, None)?;
    writeln!(
        tty,
        "Lokaler Mikrofontest · maximal 5 Sekunden · Strg+C zum Abbrechen\n\
         Bitte sprich. Der Ton wird weder gespeichert noch übertragen."
    )
    .map_err(|_| DISPLAY)?;
    if session.event(false)? == Event::Cancel {
        return writeln!(tty, "Mikrofontest abgebrochen.").map_err(|_| DISPLAY.into());
    }
    let start = Instant::now();
    // Bound the stream here. Older pw-record versions have no --sample-count.
    let mut child = system::recorder(recorder)?;
    let mut frame = Zeroizing::new([0u8; 4800]);
    let mut total = 0;
    let mut peak = 0u16;
    while start.elapsed() < Duration::from_secs(5) && total < SAMPLES * 2 {
        if session.event(false)? == Event::Cancel {
            writeln!(tty, "\nMikrofontest abgebrochen.").map_err(|_| DISPLAY)?;
            return Ok(());
        }
        let pos = total % frame.len();
        match child
            .0
            .stdout
            .as_mut()
            .expect("piped")
            .read(&mut frame[pos..])
        {
            Ok(0) => return Err(MIC.into()),
            Ok(n) => total += n,
            Err(e) if matches!(e.kind(), ErrorKind::WouldBlock | ErrorKind::Interrupted) => {
                thread::sleep(TICK);
                continue;
            }
            Err(_) => return Err(MIC.into()),
        }
        if total.is_multiple_of(frame.len()) {
            draw(level(frame.as_slice()), &mut peak, tty)?;
        }
    }
    drop(child);
    let pending = total % frame.len();
    if pending >= 2 {
        draw(level(&frame[..pending]), &mut peak, tty)?;
    }
    writeln!(tty).map_err(|_| DISPLAY)?;
    if total < frame.len() {
        return Err("Keine verwertbaren Audiodaten. Prüfe deine Eingabequelle.".into());
    }
    if peak == 0 {
        return Err("Kein Signal. Prüfe die Stummschaltung oder die Eingabequelle.".into());
    }
    let result = match peak {
        1..=36 => "Sehr leises Signal. Prüfe den Eingangspegel.",
        32767.. => "Signal am Anschlag. Senke den Eingangspegel etwas.",
        _ => "Mikrofonsignal erkannt.",
    };
    writeln!(tty, "{result}").map_err(|_| DISPLAY.into())
}

fn worker(engine: &Arc<impl Backend>, op: &'static str, data: Value) -> JoinHandle<Result<Value>> {
    let engine = engine.clone();
    thread::spawn(move || engine.call(op, data))
}

fn wait(
    task: JoinHandle<Result<Value>>,
    session: &mut Session,
    preparing: bool,
) -> Result<Option<Value>> {
    loop {
        match session.event(false)? {
            Event::Cancel => return Ok(None),
            Event::Finish if preparing => return Ok(None),
            _ => {}
        }
        if task.is_finished() {
            return task
                .join()
                .map_err(|_| "Die Verarbeitung wurde unterbrochen.")?
                .map(Some);
        }
        thread::sleep(TICK);
    }
}

fn capture(
    engine: &Arc<impl Backend>,
    job: &str,
    recorder: std::process::Command,
    check_openai: bool,
    session: &mut Session,
) -> Result<Option<Value>> {
    if session.event(false)? != Event::Continue {
        return Ok(None);
    }
    let mut child = system::recorder(recorder)?;
    let mut connection = check_openai.then(|| worker(engine, "connect", json!({"id":job})));
    let start = Instant::now();
    let mut last = start;
    let mut stopping: Option<Instant> = None;
    let mut pcm = Zeroizing::new([0u8; 8192]);
    let mut total = 0;
    let mut has_signal = false;
    let mut carry = 0;
    let mut full = false;
    let mut peak = 0;
    let mut current = 0;
    let mut next_draw = start;
    loop {
        let event = session.event(false)?;
        if event == Event::Cancel {
            return Ok(None);
        }
        if stopping.is_none() {
            let expired = full || start.elapsed() >= LIMIT;
            if session.tty.is_some() {
                if expired {
                    return Err("Acht Minuten erreicht. Diktat ohne Bestätigung verworfen.".into());
                }
                if total == 0 && event == Event::Finish {
                    return Ok(None);
                }
            }
            if event == Event::Finish || expired {
                system::stop_recording(&mut child)?;
                stopping = Some(Instant::now());
            }
        }
        if last.elapsed() >= Duration::from_secs(5)
            || stopping.is_some_and(|time| time.elapsed() >= Duration::from_secs(1))
        {
            return Err(MIC.into());
        }
        if connection.as_ref().is_some_and(JoinHandle::is_finished) {
            connection
                .take()
                .expect("finished")
                .join()
                .map_err(|_| MIC)??;
        }
        let pipe = child.0.stdout.as_mut().expect("piped");
        let n = match pipe.read(&mut pcm[carry..]) {
            Ok(0) if stopping.is_some() => match child.0.try_wait().map_err(|_| MIC)? {
                Some(status) if system::recorder_exit_ok(status, true) => break,
                Some(_) if total == 0 => return Ok(None),
                Some(_) => return Err(MIC.into()),
                None => {
                    thread::sleep(TICK);
                    continue;
                }
            },
            Ok(0) => return Err(MIC.into()),
            Ok(n) => n + carry,
            Err(e) if matches!(e.kind(), ErrorKind::WouldBlock | ErrorKind::Interrupted) => {
                thread::sleep(TICK);
                continue;
            }
            Err(_) => return Err(MIC.into()),
        };
        last = Instant::now();
        if full {
            continue; // Drain through EOF to verify pw-record's exit, without forwarding another sample.
        }
        if total == 0 && n >= 2 {
            if session.tty.is_some() && session.event(false)? != Event::Continue {
                return Ok(None);
            }
            if let Some(tty) = &mut session.tty {
                writeln!(
                    tty,
                    "Aufnahme läuft. Enter auf leerer Zeile zum Verarbeiten · Strg+C zum Abbrechen."
                )
                .map_err(|_| terminal::TTY)?;
            } else if io::stderr().is_terminal() {
                terminal::status("Aufnahme läuft.");
            }
            thread::spawn(|| system::notify("Aufnahme läuft."));
        }
        let even = n & !1;
        total += even;
        has_signal = has_signal || pcm[..even].iter().any(|byte| *byte != 0);
        if let Some(tty) = &mut session.tty
            && stopping.is_none()
            && even > 0
        {
            current = current.max(level(&pcm[..even]));
            if last >= next_draw {
                draw(current, &mut peak, tty)?;
                current = 0;
                next_draw = last + Duration::from_millis(100);
            }
        }
        if even > 0 {
            match engine.feed(job, &pcm[..even]) {
                0 => {}
                1 => {
                    full = true;
                    carry = 0;
                    continue;
                }
                _ => {
                    drop(child);
                    if let Some(task) = connection
                        && wait(task, session, false)?.is_none()
                    {
                        return Ok(None);
                    }
                    return Err("Ton oder Live-Verbindung unterbrochen.".into());
                }
            }
        }
        carry = n - even;
        if carry != 0 {
            pcm[0] = pcm[even];
        }
    }
    drop(child); // close the microphone before waiting on any network operation
    if total < 8_000 {
        return Ok(None);
    }
    if carry != 0 {
        return Err(MIC.into());
    }
    if !has_signal {
        return Err("Kein Signal. Prüfe die Stummschaltung oder die Eingabequelle.".into());
    }
    if let Some(task) = connection
        && wait(task, session, false)?.is_none()
    {
        return Ok(None);
    }
    if session.event(true)? == Event::Cancel {
        return Ok(None);
    }
    if let Some(tty) = &mut session.tty {
        writeln!(tty, "\nDiktat wird verarbeitet.").map_err(|_| terminal::TTY)?;
    }
    thread::spawn(|| system::notify("Diktat wird verarbeitet."));
    wait(worker(engine, "finish", json!({"id":job})), session, false)
}

fn output(engine: &impl Backend, note: bool, value: Value) -> Result<&'static str> {
    let warning = !value["warning"].is_null();
    let text = value[if warning { "rawText" } else { "text" }]
        .as_str()
        .filter(|s| !s.trim().is_empty())
        .ok_or("Kein sicheres Ergebnis vorhanden.")?;
    if note {
        engine.call(
            "saveNote",
            json!({"text":text,"origin":"dictation","sourceId":value["id"]}),
        )?;
    } else {
        system::copy(text)?;
    }
    Ok(match (note, warning, value["usedOriginal"] == true) {
        (true, true, _) => "Hinweis zur Verarbeitung. Nur der Rohtext wurde als Notiz gespeichert.",
        (false, true, _) => "Hinweis zur Verarbeitung. Nur der Rohtext wurde kopiert.",
        (true, _, true) => "Überarbeitung verworfen. Ursprüngliches Diktat als Notiz gespeichert.",
        (false, _, true) => "Überarbeitung verworfen. Ursprüngliches Diktat kopiert.",
        (true, _, _) => "Notiz lokal gespeichert.",
        (false, _, _) => "Diktat kopiert.",
    })
}

pub fn dictate(
    engine: Arc<impl Backend>,
    request: &Request,
    control: &mut Control,
    mut tty: Option<File>,
) -> Result<()> {
    if control.event()? != Event::Continue || system::interrupted() {
        return Ok(());
    }
    if request.trigger == Trigger::Terminal {
        writeln!(
            tty.as_mut().ok_or(terminal::TTY)?,
            "Diktat wird vorbereitet. Warte mit dem Sprechen bis zur Aufnahme."
        )
        .map_err(|_| terminal::TTY)?;
    }
    let mut session = Session::new(control, tty)?;
    // An explicitly requested second provider needs its own key before we open the microphone.
    let secondary = (request.model.contains('/') && !request.text_model.is_empty())
        .then_some(request.text_model);
    for model in std::iter::once(request.model).chain(secondary) {
        let key = if session.event(false)? == Event::Continue {
            wait(
                worker(
                    &engine,
                    if model.starts_with("local/") {
                        "localReady"
                    } else {
                        "hasKey"
                    },
                    json!({"model":model}),
                ),
                &mut session,
                true,
            )?
        } else {
            None
        };
        let Some(key) = key else {
            if let Some(tty) = &mut session.tty {
                writeln!(tty, "Diktat vor der Aufnahme abgebrochen.").map_err(|_| terminal::TTY)?;
            }
            return Ok(());
        };
        if key != true {
            return Err(format!(
                "Entsperre deinen Schlüsselbund oder nutze spokello key set {model}."
            ));
        }
    }
    // Check PipeWire before starting a live API job. A stop during the probe still vetoes capture.
    let recorder = system::prepare_recorder(request.input.as_deref())?;
    if session.event(false)? != Event::Continue {
        return Ok(());
    }
    let stamp = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map_err(|_| "Systemzeit prüfen.")?;
    let job = format!("arch-{}-{}", std::process::id(), stamp.as_nanos());
    // Save explicit notes only after inspecting the core's warning. A corrected
    // candidate requiring review must never become the note or clipboard result.
    engine.call(
        "begin",
        json!({
            "id":job, "job":job, "mode":request.mode, "live":request.live(),
            "model":request.model, "textModel":request.text_model,
            "allowOpenAIText": !request.text_model.is_empty(), "originalOnWarning": request.mode == "standard",
            "languages":request.languages, "privateMode":request.private
        }),
    )?;
    let result = capture(
        &engine,
        &job,
        recorder,
        whisperless_core::openai_speech(request.model),
        &mut session,
    )
    .and_then(|result| {
        if result.is_some() && session.event(true)? == Event::Cancel {
            Ok(None)
        } else {
            Ok(result)
        }
    });
    // From now on the note or clipboard operation is committed. Late clients
    // must never receive an acknowledgement for an impossible cancellation.
    let interactive = session.tty.is_some();
    control.close();
    let message = match result {
        Ok(Some(value)) => output(&*engine, request.note, value)?,
        other => {
            engine.call("cancel", json!({"id":job}))?;
            other?;
            "Aufnahme abgebrochen."
        }
    };
    if interactive {
        terminal::status(&format!("\n{message}"));
    } else {
        terminal::status(message);
    }
    system::notify(message);
    Ok(())
}
