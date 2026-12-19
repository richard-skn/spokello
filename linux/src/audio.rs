//! A capture belongs to exactly one handle. All device, keyring and transcription
//! work stays off the GTK thread. Closing the handle revokes an unfinished job.
use crate::{Engine, Result};
use serde_json::{Value, json};
use std::{
    sync::{
        Arc,
        atomic::{AtomicU8, Ordering},
        mpsc::{self, Receiver, Sender},
    },
    thread::{self, JoinHandle},
    time::{Duration, Instant, SystemTime, UNIX_EPOCH},
};
use zeroize::Zeroizing;

#[path = "audio/meeting.rs"]
mod meeting;
#[cfg(unix)]
#[path = "audio/linux.rs"]
mod platform;
#[cfg(windows)]
#[path = "audio/windows.rs"]
mod platform;
pub use platform::{active_capture, devices, resolve_mic};

const HZ: usize = 24_000;
const TICK: Duration = Duration::from_millis(8);
const FAILED: &str = "Die Tonverarbeitung wurde unterbrochen.";
const STALLED: &str = "Die Tonquelle antwortet nicht. Prüfe das ausgewählte Gerät.";
const SHORT: &str = "Die Aufnahme war zu kurz. Halte die Taste beim Sprechen gedrückt.";
const NO_SIGNAL: &str = "Kein Signal. Prüfe die Stummschaltung und das gewählte Mikrofon.";

// Only the worker may open the confirmation gate. An early click may not implicitly
// allow sending a future recording, and no transition can undo cancellation.
const RECORDING: u8 = 0;
const STOP: u8 = 1;
const READY: u8 = 2;
const APPROVED: u8 = 3;
const CANCEL: u8 = 4;

pub enum Kind {
    Meter,
    Dictation {
        request: Value,
        external: bool,
    },
    Meeting {
        request: Value,
        system_audio: bool,
        automatic: Option<(u32, String)>,
    },
}

#[derive(Debug)]
pub enum Event {
    Started,
    Level(f64),
    SystemLevel(f64),
    Partial(String),
    Processing(Option<Box<Insertion>>),
    Recorded(Duration),
    Segment(String),
    Retry(String),
    Finished(Value),
    Cancelled,
    Error(String),
}

/// Kept in process memory only. The UI never reads the editor's contents.
#[derive(Debug)]
pub struct Insertion {
    session: String,
    editor: crate::desktop::Editor,
}
impl Insertion {
    pub fn insert(self, text: &str) -> Result<()> {
        crate::desktop::insert(text, &self.session, &self.editor)
    }
}

pub struct Handle {
    pub events: Receiver<Event>,
    state: Arc<AtomicU8>,
}

impl Handle {
    pub fn stop(&self) {
        let _ = self
            .state
            .compare_exchange(RECORDING, STOP, Ordering::SeqCst, Ordering::SeqCst);
    }

    pub fn transcribe(&self) {
        let _ = self
            .state
            .compare_exchange(READY, APPROVED, Ordering::SeqCst, Ordering::SeqCst);
    }

    pub fn cancel(&self) {
        self.state.store(CANCEL, Ordering::SeqCst);
    }
}

impl Drop for Handle {
    fn drop(&mut self) {
        self.cancel();
    }
}

/// This may query the session manager. Never poll it from the GTK main thread.
pub fn session_id() -> Result<String> {
    platform::session().ok_or_else(|| platform::SESSION.into())
}

pub fn start(engine: Arc<Engine>, input: String, kind: Kind) -> Result<Handle> {
    let state = Arc::new(AtomicU8::new(RECORDING));
    let (tx, events) = mpsc::channel();
    let handle = Handle {
        events,
        state: state.clone(),
    };
    thread::Builder::new()
        .name("capture".into())
        .spawn(move || {
            let mut session = Session {
                tx,
                state,
                id: None,
                checked: Instant::now(),
            };
            let result = session.run(engine, &input, kind);
            let event = if session.state() == CANCEL {
                Event::Cancelled
            } else {
                match result {
                    Ok(value) => Event::Finished(value),
                    Err(error) => Event::Error(error),
                }
            };
            let _ = session.tx.send(event);
        })
        .map_err(|_| FAILED)?;
    Ok(handle)
}

struct Session {
    tx: Sender<Event>,
    state: Arc<AtomicU8>,
    id: Option<String>,
    checked: Instant,
}

impl Session {
    fn state(&self) -> u8 {
        self.state.load(Ordering::SeqCst)
    }

    fn check(&mut self, force: bool) -> Result<()> {
        if self.state() == CANCEL {
            return Err(FAILED.into());
        }
        if force || self.id.is_none() || self.checked.elapsed() >= Duration::from_secs(1) {
            let current = session_id()?;
            if self.id.as_ref().is_some_and(|id| id != &current) {
                return Err(platform::SESSION.into());
            }
            self.id = Some(current);
            self.checked = Instant::now();
            if self.state() == CANCEL {
                return Err(FAILED.into());
            }
        }
        Ok(())
    }

    fn emit(&self, event: Event) -> Result<()> {
        self.tx.send(event).map_err(|_| FAILED.into())
    }

    fn run(&mut self, engine: Arc<Engine>, input: &str, kind: Kind) -> Result<Value> {
        self.check(true)?;
        #[cfg(unix)]
        let _exclusive = platform::exclusive()?;
        let external = matches!(kind, Kind::Dictation { external: true, .. });
        let mut caller = None;
        let mut take = match kind {
            Kind::Meter => Take::Meter,
            Kind::Dictation { request, .. } => {
                if request["retry"] == true || request["meeting"] == true {
                    return Err("Wähle ein neues Diktat.".into());
                }
                self.check_model(&engine, &request)?;
                Take::Dictation(Job::begin(engine.clone(), request)?)
            }
            Kind::Meeting {
                request,
                system_audio,
                automatic,
            } => {
                if let Some((pid, granted)) = automatic {
                    if system_audio || self.id.as_ref() != Some(&granted) {
                        return Err(platform::SESSION.into());
                    }
                    caller = Some(pid);
                }
                meeting::check_privacy(&engine)?;
                self.check_model(&engine, &request)?;
                Take::Meeting(meeting::Recording::new(request, system_audio)?)
            }
        };
        let selected = platform::Prepared::new(input, false)?;
        let monitor = matches!(&take, Take::Meeting(m) if m.system_audio)
            .then(|| platform::Prepared::new("", true))
            .transpose()?;
        // Looking up the key or checking a large local model can take time.
        // Don't open a microphone for a call that already finished.
        if caller.is_some_and(|pid| !platform::active_capture(pid)) {
            return Err("Der erkannte Anruf ist nicht mehr aktiv.".into());
        }
        self.check(true)?;
        if self.state() != RECORDING {
            self.state.store(CANCEL, Ordering::SeqCst);
            return Err(SHORT.into());
        }
        let peak = self.capture(&mut take, selected, monitor)?;
        // Both devices are closed before any final network work or confirmation.
        self.check(true)?;
        let result = match take {
            Take::Meter => meter_result(peak),
            Take::Dictation(mut job) => {
                // The foreground field at the end of speech is the only possible
                // recipient, even if recognition takes minutes. Other destinations
                // don't need to inspect an external editor.
                let recipient = if external {
                    self.id
                        .clone()
                        .zip(crate::desktop::editor_at_stop())
                        .map(|(session, editor)| Box::new(Insertion { session, editor }))
                } else {
                    None
                };
                self.emit(Event::Processing(recipient))?;
                job.finish(self)
            }
            Take::Meeting(m) => m.review(self, &engine),
        }?;
        self.check(true)?;
        Ok(result)
    }

    fn check_model(&mut self, engine: &Arc<Engine>, request: &Value) -> Result<()> {
        let model = request["model"].as_str().ok_or("Wähle ein Sprachmodell.")?;
        let local = model.starts_with("local/");
        let secondary = if !local && request["mode"] != "raw" && request["skipRewrite"] != true {
            let id = request["textModel"].as_str().unwrap_or_default();
            let key = whisperless_core::text_credential_model(id)?;
            (crate::preferences::provider(key) != crate::preferences::provider(model))
                .then_some(key)
        } else {
            None
        };
        for name in std::iter::once(model).chain(secondary) {
            self.check(false)?;
            let op = if local { "localReady" } else { "hasKey" };
            let task = worker(engine, op, json!({"model":name}))?;
            while !task.is_finished() {
                self.check(false)?;
                if self.state() == STOP {
                    self.state.store(CANCEL, Ordering::SeqCst);
                    return Err(SHORT.into());
                }
                thread::sleep(TICK);
            }
            if task.join().map_err(|_| FAILED)?? != true {
                let provider = crate::preferences::provider(name);
                return Err(format!(
                    "Hinterlege den Schlüssel für {provider} oder entsperre den Schlüsselbund."
                ));
            }
        }
        Ok(())
    }

    fn capture(
        &mut self,
        take: &mut Take,
        mic: platform::Prepared,
        monitor: Option<platform::Prepared>,
    ) -> Result<u16> {
        let mut channels = vec![Channel::new(mic.open()?)];
        if let Some(output) = monitor {
            channels.push(Channel::new(output.open()?));
        }
        let seconds = match take {
            Take::Meter => 12,
            Take::Dictation(_) => 8 * 60,
            Take::Meeting(_) => 60 * 60,
        };
        let start = Instant::now();
        let mut started = false;
        let mut stopping: Option<Instant> = None;
        let mut preview = String::new();
        let mut preview_time = start;
        while channels.iter().any(|channel| !channel.eof) {
            self.check(false)?;
            if stopping.is_none()
                && (self.state() == STOP
                    || channels[0].total >= seconds * HZ * 2
                    || start.elapsed() >= Duration::from_secs(seconds as u64))
            {
                if !started {
                    self.state.store(CANCEL, Ordering::SeqCst);
                    return Err(SHORT.into());
                }
                for channel in &mut channels {
                    channel.stream.stop()?;
                }
                stopping = Some(Instant::now());
            }
            if stopping.is_some_and(|at| at.elapsed() > Duration::from_secs(1)) {
                return Err(STALLED.into());
            }
            let mut waiting = true;
            for (index, channel) in channels.iter_mut().enumerate() {
                let data = channel.read(stopping.is_some())?;
                if data.is_empty() {
                    continue;
                }
                waiting = false;
                match take {
                    Take::Meter => {}
                    Take::Dictation(job) => {
                        if !started && job.live {
                            job.connect =
                                Some(worker(&job.engine, "connect", json!({"id":job.id}))?);
                        }
                        if job.engine.feed(&job.id, data) > 1 {
                            return Err("Ton oder Live-Verbindung unterbrochen.".into());
                        }
                    }
                    Take::Meeting(m) => m.append(index, data)?,
                }
            }
            if !started && channels.iter().all(|c| c.total > 0) {
                self.emit(Event::Started)?;
                started = true;
            }
            if started && !waiting {
                for (index, channel) in channels.iter_mut().enumerate() {
                    if let Some(value) = channel.level() {
                        self.emit(if index == 0 {
                            Event::Level(value)
                        } else {
                            Event::SystemLevel(value)
                        })?;
                    }
                }
            }
            if let Take::Dictation(job) = take
                && job.live
                && started
            {
                if job.connect.as_ref().is_some_and(JoinHandle::is_finished) {
                    job.connect
                        .take()
                        .expect("completed")
                        .join()
                        .map_err(|_| FAILED)??;
                }
                if Instant::now() >= preview_time {
                    let partial = job.engine.call("partial", json!({"id":job.id}))?;
                    if let Some(text) = partial.as_str().filter(|s| !s.is_empty() && *s != preview)
                    {
                        preview = text.to_owned();
                        self.emit(Event::Partial(preview.clone()))?;
                    }
                    preview_time = Instant::now() + Duration::from_millis(180);
                }
            }
            if waiting {
                thread::sleep(TICK);
            }
        }
        if channels[0].total < HZ / 3 {
            return Err(SHORT.into());
        }
        if channels.iter().all(|channel| channel.peak == 0) {
            return Err(NO_SIGNAL.into());
        }
        Ok(channels[0].peak)
    }
}

enum Take {
    Meter,
    Dictation(Job),
    Meeting(meeting::Recording),
}

fn worker(
    engine: &Arc<Engine>,
    op: &'static str,
    args: Value,
) -> Result<JoinHandle<Result<Value>>> {
    let engine = engine.clone();
    thread::Builder::new()
        .name(format!("audio-{op}"))
        .spawn(move || engine.call(op, args))
        .map_err(|_| FAILED.into())
}

struct Job {
    engine: Arc<Engine>,
    id: String,
    live: bool,
    profile: Option<String>,
    connect: Option<JoinHandle<Result<Value>>>,
}

impl Job {
    fn begin(engine: Arc<Engine>, mut request: Value) -> Result<Self> {
        let now = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .map_err(|_| "Prüfe die Systemzeit.")?;
        let id = format!("gtk-{}-{}", std::process::id(), now.as_nanos());
        let adaptive = request["mode"] == "standard"
            && request["privateMode"] != true
            && request["test"] != true
            && request["note"] != true;
        let profile = adaptive.then(crate::desktop::profile);
        request["id"] = json!(id);
        request["job"] = json!(id);
        request["profile"] = json!(profile.as_deref().unwrap_or("standard"));
        let live = request["live"] == true;
        engine.call("begin", request)?;
        Ok(Self {
            engine,
            id,
            live,
            profile,
            connect: None,
        })
    }

    // Retarget before file upload and during model processing. Never copy a rewrite
    // intended for a chat into a terminal which gained focus before completion.
    fn update_profile(&mut self) {
        if let Some(old) = self.profile.as_mut() {
            let profile = crate::desktop::profile();
            if *old != profile {
                let _ = self.engine.call("targetChanged", json!({"id":self.id}));
                let _ = self
                    .engine
                    .call("targetStyle", json!({"id":self.id, "profile":profile}));
                *old = profile;
            }
        }
    }

    fn finish(&mut self, session: &mut Session) -> Result<Value> {
        if let Some(connect) = self.connect.take() {
            while !connect.is_finished() {
                session.check(false)?;
                thread::sleep(TICK);
            }
            connect.join().map_err(|_| FAILED)??;
        }
        self.update_profile();
        session.check(true)?;
        let pending = worker(&self.engine, "finish", json!({"id": self.id}))?;
        let mut checked = Instant::now();
        while !pending.is_finished() {
            session.check(false)?;
            if checked.elapsed() >= Duration::from_millis(300) {
                self.update_profile();
                checked = Instant::now();
            }
            thread::sleep(TICK);
        }
        pending.join().map_err(|_| FAILED)?
    }
}

impl Drop for Job {
    fn drop(&mut self) {
        let _ = self.engine.call("cancel", json!({"id":self.id}));
    }
}

struct Channel {
    stream: platform::Stream,
    bytes: Zeroizing<[u8; 8192]>,
    carry: usize,
    eof: bool,
    last: Instant,
    total: usize,
    peak: u16,
    pending_peak: u16,
    next: Instant,
}

impl Channel {
    fn new(stream: platform::Stream) -> Self {
        Self {
            stream,
            bytes: Zeroizing::new([0; 8192]),
            carry: 0,
            eof: false,
            last: Instant::now(),
            total: 0,
            peak: 0,
            pending_peak: 0,
            next: Instant::now(),
        }
    }

    fn read(&mut self, stopping: bool) -> Result<&[u8]> {
        if self.eof {
            return Ok(&[]);
        }
        if self.last.elapsed() > Duration::from_secs(5) {
            return Err(STALLED.into());
        }
        let Some(n) = self.stream.read(&mut self.bytes[self.carry..])? else {
            if !stopping || self.carry != 0 {
                return Err(FAILED.into());
            }
            self.eof = true;
            return Ok(&[]);
        };
        if n == 0 {
            return Ok(&[]);
        }
        self.last = Instant::now();
        // Pipe boundaries need not coincide with the two-byte sample boundary.
        let count = n + self.carry;
        let even = count & !1;
        self.carry = count - even;
        self.total += even;
        let packet = &mut self.bytes[..count];
        if self.carry != 0 {
            packet.rotate_right(1);
        }
        let pcm = &packet[self.carry..];
        let peak = pcm
            .as_chunks::<2>()
            .0
            .iter()
            .map(|pair| i16::from_le_bytes(*pair).unsigned_abs())
            .max()
            .unwrap_or(0);
        self.peak = self.peak.max(peak);
        self.pending_peak = self.pending_peak.max(peak);
        Ok(pcm)
    }

    fn level(&mut self) -> Option<f64> {
        if Instant::now() < self.next {
            return None;
        }
        self.next = Instant::now() + Duration::from_millis(40);
        Some((f64::from(std::mem::take(&mut self.pending_peak)) / 32768.0).sqrt())
    }
}

fn meter_result(peak: u16) -> Result<Value> {
    let message = match peak {
        0 => return Err(NO_SIGNAL.into()),
        1..=36 => "Sehr leises Signal. Prüfe den Eingangspegel.",
        32767.. => "Signal am Anschlag. Senke den Eingangspegel etwas.",
        _ => "Mikrofonsignal erkannt.",
    };
    Ok(json!({"peak": f64::from(peak) / 32768.0, "message":message}))
}
