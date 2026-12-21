//! A capture belongs to exactly one handle. All device, keyring and transcription
//! work stays off the GTK thread. Closing the handle revokes an unfinished job.
use crate::{Engine, Result, desktop::KeyEdge};
use serde_json::{Value, json};
#[cfg(windows)]
use std::sync::OnceLock;
use std::{
    sync::{
        Arc,
        atomic::{AtomicU8, Ordering},
    },
    thread::{self, JoinHandle},
    time::{Duration, Instant, SystemTime, UNIX_EPOCH},
};
use tokio::sync::mpsc::{self, UnboundedReceiver, UnboundedSender};
use zeroize::Zeroizing;

#[path = "audio/meeting.rs"]
mod meeting;
#[cfg(unix)]
#[path = "audio/linux.rs"]
mod platform;
#[cfg(windows)]
#[path = "audio/windows.rs"]
mod platform;
pub use platform::{active_capture, capture_pid, devices, resolve_mic};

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
        external: Option<KeyEdge>,
        #[cfg(windows)]
        keep_initial: bool,
        outside: bool,
    },
    Meeting {
        request: Value,
        system_audio: bool,
        automatic: Option<(u32, String)>,
    },
}

#[derive(Debug)]
pub enum Event {
    Begun,
    Started,
    Level(f64),
    SystemLevel(f64),
    Partial(String),
    Processing,
    Recipient(Box<Insertion>),
    Recorded(Duration),
    Segment(String),
    Retry(String),
    Finished(Value),
    Cancelled,
    // Only the receiver that still owns this job may keep a recovery.
    Error(String, Option<&'static str>, Option<String>),
}

/// Job::drop has already cancelled the active slot before a terminal event.
/// If finish won the race, revoke only this job's settled private state.
pub(crate) fn discard_failure(engine: &Engine, id: &str) {
    let _ = engine.call("discardLiveRecovery", json!({"id":id}));
    let _ = engine.call("clearIssue", json!({"job":id}));
}

/// Kept in process memory only. The UI never reads the editor's contents.
#[derive(Debug)]
pub struct Insertion {
    session: String,
    editor: crate::desktop::Editor,
    state: Arc<AtomicU8>,
}
impl Insertion {
    #[cfg(windows)]
    pub fn keeps_initial_field(&self) -> bool {
        self.editor.keep_initial
    }

    pub fn assistant(&self) -> Option<&'static str> {
        self.editor.target.assistant()
    }

    pub fn insert(self, text: &str) -> Result<()> {
        crate::desktop::insert(text, &self.session, &self.editor, move || {
            self.state.load(Ordering::SeqCst) != CANCEL
        })
    }
}

pub struct Handle {
    state: Arc<AtomicU8>,
    #[cfg(windows)]
    release: Arc<OnceLock<KeyEdge>>,
}

impl Handle {
    pub fn stop(&self, _edge: KeyEdge) {
        // Publish the first release before the worker can observe STOP.
        #[cfg(windows)]
        let _ = self.release.set(_edge);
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

// Windows keeps the same session ID and logon time across a screen lock.
// Invalidate outstanding target checks even when the lock lasts less than a poll.
#[cfg(windows)]
static SESSION_REVISION: std::sync::atomic::AtomicU64 = std::sync::atomic::AtomicU64::new(0);

#[cfg(windows)]
pub fn revoke_session() {
    SESSION_REVISION.fetch_add(1, Ordering::SeqCst);
}

#[cfg(windows)]
pub(crate) fn session_revision() -> u64 {
    SESSION_REVISION.load(Ordering::SeqCst)
}

/// This may query the session manager. Never poll it from the GTK main thread.
pub fn session_status() -> Result<Option<String>> {
    #[cfg(windows)]
    {
        let revision = session_revision();
        let session = platform::session()?;
        if revision != session_revision() {
            return Ok(None);
        }
        Ok(session.map(|id| format!("{id}-{revision}")))
    }
    #[cfg(unix)]
    platform::session()
        .map(Some)
        .ok_or_else(|| platform::SESSION.into())
}

pub fn session_id() -> Result<String> {
    session_status()?.ok_or_else(|| platform::SESSION.into())
}

pub fn start(
    engine: Arc<Engine>,
    input: String,
    kind: Kind,
) -> Result<(Handle, UnboundedReceiver<Event>)> {
    let state = Arc::new(AtomicU8::new(RECORDING));
    #[cfg(windows)]
    let release = Arc::new(OnceLock::new());
    let (tx, events) = mpsc::unbounded_channel();
    let handle = Handle {
        state: state.clone(),
        #[cfg(windows)]
        release: release.clone(),
    };
    thread::Builder::new()
        .name("capture".into())
        .spawn(move || {
            let meeting = matches!(kind, Kind::Meeting { .. });
            let mut session = Session {
                tx,
                state,
                #[cfg(windows)]
                release,
                id: None,
                job: None,
                checked: Instant::now(),
                failure: Some("WL-MIC-01"),
            };
            let result = session.run(engine.clone(), &input, kind);
            let cancelled = session.state() == CANCEL;
            if (cancelled || result.as_ref().is_err_and(|e| e == platform::SESSION))
                && let Some(id) = session.job.take()
            {
                discard_failure(&engine, &id);
            }
            let event = if cancelled {
                Event::Cancelled
            } else {
                match result {
                    Ok(value) => Event::Finished(value),
                    Err(error) => {
                        let code = match error.as_str() {
                            _ if meeting => Some("WL-MEET-01"),
                            SHORT => Some("WL-MIC-04"),
                            NO_SIGNAL => Some("WL-MIC-05"),
                            platform::SESSION => Some("WL-APP-01"),
                            _ => session.failure,
                        };
                        Event::Error(error, code, session.job)
                    }
                }
            };
            if let Err(mpsc::error::SendError(Event::Error(_, _, Some(id)))) =
                session.tx.send(event)
            {
                discard_failure(&engine, &id);
            }
        })
        .map_err(|_| FAILED)?;
    Ok((handle, events))
}

struct Session {
    tx: UnboundedSender<Event>,
    state: Arc<AtomicU8>,
    #[cfg(windows)]
    release: Arc<OnceLock<KeyEdge>>,
    id: Option<String>,
    job: Option<String>,
    checked: Instant,
    // None only for a failed core finish, which supplies a more precise code.
    failure: Option<&'static str>,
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
        if self.state() == STOP {
            return Err(SHORT.into());
        }
        #[cfg(unix)]
        let _exclusive = platform::exclusive()?;
        let external = match &kind {
            Kind::Dictation { external, .. } => *external,
            _ => None,
        };
        #[cfg(windows)]
        let mut anchor = external.map(|edge| edge.focus);
        #[cfg(windows)]
        let keep_initial = matches!(
            &kind,
            Kind::Dictation {
                keep_initial: true,
                ..
            }
        );
        #[cfg(windows)]
        let mut editor = anchor.and_then(|focus| {
            let id = self.id.clone()?;
            let state = self.state.clone();
            crate::desktop::editor_at_start(focus, keep_initial, move || {
                state.load(Ordering::SeqCst) == RECORDING
                    && session_id().as_ref().ok() == Some(&id)
                    && state.load(Ordering::SeqCst) == RECORDING
            })
        });
        let mut caller = None;
        let mut take = match kind {
            Kind::Meter => Take::Meter,
            Kind::Dictation {
                request, outside, ..
            } => {
                if request["retry"] == true || request["meeting"] == true {
                    return Err(tr!("Wähle ein neues Diktat.").into());
                }
                self.failure = Some(
                    if request["model"]
                        .as_str()
                        .is_some_and(|m| m.starts_with("local/"))
                    {
                        "WL-STT-03"
                    } else {
                        "WL-KEY-01"
                    },
                );
                self.check_model(&engine, &request)?;
                if self.state() == STOP {
                    return Err(SHORT.into());
                }
                #[cfg(windows)]
                let request = if !keep_initial
                    && anchor.is_some_and(|start| !start.matches(crate::desktop::Focus::capture()))
                {
                    anchor = None;
                    let mut request = request;
                    request["allowRecovery"] = json!(false);
                    request
                } else {
                    request
                };
                self.failure = Some("WL-APP-01");
                let job = Job::begin(
                    self,
                    engine.clone(),
                    request,
                    outside,
                    #[cfg(windows)]
                    anchor.filter(|_| keep_initial),
                )?;
                self.job = Some(job.id.clone());
                let _ = engine.call("clearIssue", json!({}));
                self.emit(Event::Begun)?;
                self.failure = Some("WL-MIC-01");
                Take::Dictation(job)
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
            return Err(tr!("Der erkannte Anruf ist nicht mehr aktiv.").into());
        }
        self.check(true)?;
        if self.state() != RECORDING {
            return Err(SHORT.into());
        }
        let mut recipient = None;
        #[cfg(windows)]
        let release = self.release.clone();
        #[cfg(windows)]
        let mut access = self.id.clone().map(|id| (id, self.state.clone()));
        #[cfg(windows)]
        let mut checked = None::<Instant>;
        let peak = self.capture(&mut take, selected, monitor, |first_sample| {
            #[cfg(windows)]
            let resolve = {
                let Some(start) = anchor else { return };
                if first_sample.is_none()
                    && checked.is_some_and(|at| at.elapsed() < Duration::from_millis(100))
                {
                    return;
                }
                checked = Some(Instant::now());
                if !keep_initial && !start.matches(crate::desktop::Focus::capture()) {
                    // Once focus is lost, returning to the original window
                    // cannot authorize a write to a different chat.
                    anchor = None;
                    return;
                }
                let Some(first_sample) = first_sample else {
                    return;
                };
                let Some(&end) = release
                    .get()
                    .filter(|end| keep_initial || start.matches(end.focus))
                else {
                    return;
                };
                let Some((id, state)) = access.take() else {
                    return;
                };
                let editor = editor.take();
                move || {
                    crate::desktop::editor_at_stop(end, editor, first_sample, move || {
                        state.load(Ordering::SeqCst) != CANCEL
                            && session_id().as_ref().ok() == Some(&id)
                            && state.load(Ordering::SeqCst) != CANCEL
                    })
                }
            };
            #[cfg(unix)]
            let resolve = {
                if first_sample.is_none() || external.is_none() {
                    return;
                }
                crate::desktop::editor_at_stop
            };
            // UI Automation or AT-SPI may block. Drain audio in parallel.
            recipient = thread::Builder::new()
                .name("dictation-target".into())
                .spawn(resolve)
                .ok();
        })?;
        // Both devices are closed before any final network work or confirmation.
        self.check(true)?;
        let result = match take {
            Take::Meter => meter_result(peak),
            Take::Dictation(mut job) => {
                self.emit(Event::Processing)?;
                let result = job.finish(self)?;
                if let Some(field) = recipient {
                    // A blocked accessibility provider must not hold the text hostage.
                    let deadline = Instant::now() + Duration::from_millis(320);
                    while !field.is_finished() && Instant::now() < deadline {
                        self.check(false)?;
                        thread::sleep(TICK);
                    }
                    if field.is_finished()
                        && let Ok(Some(editor)) = field.join()
                        && let Some(session) = self.id.clone()
                    {
                        self.emit(Event::Recipient(Box::new(Insertion {
                            session,
                            editor,
                            state: self.state.clone(),
                        })))?;
                    }
                }
                Ok(result)
            }
            Take::Meeting(m) => m.review(self, &engine),
        }?;
        self.check(true)?;
        Ok(result)
    }

    fn check_model(&mut self, engine: &Arc<Engine>, request: &Value) -> Result<()> {
        let model = request["model"]
            .as_str()
            .ok_or(tr!("Wähle ein Sprachmodell."))?;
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
                    return Err(SHORT.into());
                }
                thread::sleep(TICK);
            }
            if task.join().map_err(|_| FAILED)?? != true {
                let provider = crate::preferences::provider(name);
                return Err(tr!(
                    "Hinterlege den Schlüssel für {0} oder entsperre den Schlüsselbund.",
                    provider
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
        // Poll with None. At stop, supply the time of the first microphone packet.
        mut track_target: impl FnMut(Option<Instant>),
    ) -> Result<u16> {
        let mut channels = vec![Channel::new(mic.open()?)];
        if let Take::Dictation(job) = take
            && job.openai
        {
            job.connect = Some(worker(&job.engine, "connect", json!({"id":job.id}))?);
        }
        if let Some(output) = monitor {
            channels.push(Channel::new(output.open()?));
        }
        let seconds = match take {
            Take::Meter => 12,
            Take::Dictation(_) => 8 * 60,
            Take::Meeting(_) => 60 * 60,
        };
        let start = Instant::now();
        let mut started = None;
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
                if started.is_none() {
                    return Err(SHORT.into());
                }
                track_target(started);
                for channel in &mut channels {
                    channel.stream.stop()?;
                }
                stopping = Some(Instant::now());
            } else if stopping.is_none() {
                track_target(None);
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
                        if job.engine.feed(&job.id, data) > 1 {
                            if job.connect.is_some() {
                                // Finish owns the startup error and any eligible buffered audio.
                                return Ok(channel.peak);
                            }
                            self.failure = Some(if job.live { "WL-LIVE-07" } else { "WL-MIC-02" });
                            return Err(tr!("Ton oder Live-Verbindung unterbrochen.").into());
                        }
                    }
                    Take::Meeting(m) => m.append(index, data)?,
                }
            }
            if started.is_none() && channels.iter().all(|c| c.total > 0) {
                self.failure = Some("WL-MIC-02");
                self.emit(Event::Started)?;
                started = Some(channels[0].last);
            }
            if started.is_some() && !waiting {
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
            if let Take::Dictation(job) = take {
                if job.connect.as_ref().is_some_and(JoinHandle::is_finished)
                    && !job.await_connection(self)?
                {
                    // Close the microphone now, even when the first packet hasn't arrived.
                    return Ok(channels[0].peak);
                }
                if job.live && started.is_some() && Instant::now() >= preview_time {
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
    openai: bool,
    live: bool,
    profile: Option<(Option<crate::desktop::Target>, &'static str)>,
    connect: Option<JoinHandle<Result<Value>>>,
}

impl Job {
    fn begin(
        session: &mut Session,
        engine: Arc<Engine>,
        mut request: Value,
        outside: bool,
        #[cfg(windows)] initial: Option<crate::desktop::Focus>,
    ) -> Result<Self> {
        let now = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .map_err(|_| tr!("Prüfe die Systemzeit."))?;
        let id = format!("gtk-{}-{}", std::process::id(), now.as_nanos());
        let adaptive = request["mode"] == "standard"
            && request["privateMode"] != true
            && request["test"] != true
            && request["note"] != true;
        // Resolve the caller once on this worker. An unidentifiable external
        // app cannot opt into transient recovery on the user's behalf.
        let inspect = adaptive || (outside && request["allowRecovery"] == true);
        let profile = inspect.then(|| {
            #[cfg(windows)]
            if let Some(origin) = initial {
                return origin.profile();
            }
            crate::desktop::profile()
        });
        #[cfg(windows)]
        let adaptive = adaptive && initial.is_none();
        if outside
            && request["allowRecovery"] == true
            && profile.as_ref().is_none_or(|(target, _)| target.is_none())
        {
            request["allowRecovery"] = json!(false);
        }
        request["id"] = json!(id);
        request["job"] = json!(id);
        request["profile"] = json!(profile.as_ref().map_or("standard", |(_, style)| *style));
        let live = request["live"] == true;
        let openai = request["model"]
            .as_str()
            .is_some_and(whisperless_core::openai_speech);
        // Focus lookup can block. A revoked or already released shortcut must
        // not start a late job and evict the next dictation's recovery.
        session.check(false)?;
        if session.state() == STOP {
            return Err(SHORT.into());
        }
        engine.call("begin", request)?;
        Ok(Self {
            engine,
            id,
            openai,
            live,
            profile: profile.filter(|_| adaptive),
            connect: None,
        })
    }

    // Resolve the writing style once at the end of speech, alongside the recipient.
    fn update_profile(&mut self) {
        if let Some((origin, previous)) = self.profile.take() {
            let (target, profile) = crate::desktop::profile();
            if origin != target {
                let _ = self.engine.call("targetChanged", json!({"id":self.id}));
            }
            if previous != profile {
                let _ = self
                    .engine
                    .call("targetStyle", json!({"id":self.id, "profile":profile}));
            }
        }
    }

    fn await_connection(&mut self, session: &mut Session) -> Result<bool> {
        let Some(connect) = self.connect.take() else {
            return Ok(true);
        };
        while !connect.is_finished() {
            session.check(false)?;
            thread::sleep(TICK);
        }
        if connect.join().map_err(|_| FAILED)?.is_err() {
            self.profile = None;
            return Ok(false);
        }
        Ok(true)
    }

    fn finish(&mut self, session: &mut Session) -> Result<Value> {
        self.await_connection(session)?;
        self.update_profile();
        session.check(true)?;
        session.failure = Some("WL-APP-01");
        let pending = worker(&self.engine, "finish", json!({"id": self.id}))?;
        while !pending.is_finished() {
            session.check(false)?;
            thread::sleep(TICK);
        }
        let result = pending.join().map_err(|_| FAILED)?;
        if result.is_err() {
            session.failure = None;
        }
        result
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
        1..=36 => tr!("Sehr leises Signal. Prüfe den Eingangspegel."),
        32767.. => tr!("Signal am Anschlag. Senke den Eingangspegel etwas."),
        _ => tr!("Mikrofonsignal erkannt."),
    };
    Ok(json!({"peak": f64::from(peak) / 32768.0, "message":message}))
}
