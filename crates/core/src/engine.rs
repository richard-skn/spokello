use crate::{diagnostics::Diagnostics, gestures::Gestures, layout, models, safety, vault, wording};
use serde::Deserialize;
use serde_json::{Value, from_value, json};
use spokello_credentials::sensitive_for_transfer as sensitive;
use spokello_library::Library;
use spokello_speech::{self as speech, Config};
use std::{
    path::Path,
    sync::{Arc, Mutex, MutexGuard, mpsc},
    time::{Duration, Instant},
};
use zeroize::{Zeroize, Zeroizing};

use {
    crate::vault::with_model_key as with_dictation_key,
    spokello_speech::{Cancellation, Live, Session},
};

type Reply = Result<Value, String>;
const STOPPED: &str = "Die Aufnahme wurde abgebrochen.";
const INVALID: &str = "Die Anfrage ist unvollständig.";
const LOCAL: &str = "Der lokale Speicher ist gerade nicht verfügbar. Bitte starte die App neu.";

fn lock<T>(data: &Mutex<T>) -> Result<MutexGuard<'_, T>, String> {
    data.lock().map_err(|_| LOCAL.into())
}

fn field<'a>(data: &'a Value, name: &str) -> Result<&'a str, String> {
    data[name]
        .as_str()
        .filter(|s| !s.is_empty())
        .ok_or_else(|| INVALID.into())
}

fn credential_model(data: &Value) -> Result<&str, String> {
    if data.get("model").is_some() {
        field(data, "model")
    } else {
        Ok("gpt-transcribe")
    }
}

// Only these editing styles can cross the bridge. App names and bundle identifiers stay local.
fn style(profile: &str) -> Result<&'static str, String> {
    match profile {
        "" | "standard" => Ok("standard"),
        "message" => Ok("message"),
        "structured" => Ok("structured"),
        "terminal" => Ok("terminal"),
        _ => Err(INVALID.into()),
    }
}

#[derive(Deserialize, Default)]
#[serde(default, rename_all = "camelCase")]
struct Request {
    id: String,
    job: String,
    mode: String,
    profile: String,
    model: String,
    text_model: String,
    #[serde(rename = "allowOpenAIText")]
    allow_text: bool,
    text_provider: String,
    skip_rewrite: bool,
    languages: Vec<String>,
    project_id: Option<String>,
    source_app: Option<String>,
    excerpt: String,
    use_dictionary: bool,
    learn: bool,
    private_mode: bool,
    live: bool,
    live_delay: Option<String>,
    allow_recovery: bool,
    recover_live: bool,
    note: bool,
    automatic: bool,
    test: bool,
    meeting: bool,
    retry: bool,
    original_on_warning: bool,
}

impl Request {
    fn checks_openai(&self) -> bool {
        !self.retry && !self.meeting && crate::openai_speech(&self.model)
    }

    fn parse(input: Value) -> Result<(Self, Option<&'static str>), String> {
        let mut q: Self = from_value(input).map_err(|_| INVALID)?;
        if q.id.is_empty()
            || q.job.is_empty()
            || q.job.len() > 96
            || q.id.len() > 96
            || !matches!(
                q.mode.as_str(),
                "raw" | "corrected" | "prompt" | "original" | "standard"
            )
            || q.model.is_empty()
            || (q.live && q.retry)
            || (q.recover_live
                && (!q.retry
                    || q.test
                    || q.private_mode
                    || q.meeting
                    || q.note
                    || q.mode != "raw"
                    || !q.skip_rewrite))
        {
            return Err(INVALID.into());
        }
        if q.meeting {
            if q.mode != "raw" || q.live || q.retry || q.note {
                return Err(INVALID.into());
            }
            // Meeting parts are transient even if a caller omitted the privacy flags.
            q.test = true;
            q.private_mode = true;
            q.text_model.clear();
        }
        let adaptive = (q.mode == "standard")
            .then(|| style(&q.profile))
            .transpose()?;
        let provider = if q.model.starts_with("local/") {
            models::find(&q.model)?;
            "local"
        } else {
            speech::provider_for_model(&q.model)?
        };
        if q.live != (q.model == "gpt-live-transcribe") || (q.live && provider != "openai") {
            return Err(INVALID.into());
        }
        if provider == "openai" && !q.live {
            speech::check_openai_choice(&q.model, false)?;
        }
        // Older clients can authorize OpenAI only. A different text service needs its own
        // explicit destination, even when speech and text use the same provider.
        let chat = !q.text_provider.is_empty() && q.text_provider != "openai";
        q.allow_text = match provider {
            _ if q.skip_rewrite => {
                // A dictation opt-out overrides any previous consent, including for OpenAI speech.
                q.excerpt.zeroize();
                false
            }
            "local" => false,
            _ if chat => true,
            "openai" => true,
            _ => q.allow_text,
        };
        if !q.allow_text {
            q.text_model.clear();
        } else if chat {
            let slot = speech::text_credential_model(&q.text_model)?;
            if speech::credential_provider(slot)? != q.text_provider {
                return Err(INVALID.into());
            }
        } else if !q.text_model.is_empty() {
            speech::check_openai_choice(&q.text_model, true)?;
        }
        Ok((q, adaptive))
    }
}

struct Recording {
    request: Request,
    config: Config,
    aliases: Vec<wording::Alias>,
    pcm: Zeroizing<Vec<i16>>,
    prepared: Option<mpsc::Receiver<speech::PreparedLocal>>,
    keeps_failed_audio: bool,
    connect_requested: bool,
    start_failure_logged: bool,
    signal_warning: Option<&'static str>,
    http: Option<Session>,
    stream: Option<Live>,
    recognized: Option<(Result<String, String>, Duration)>,
    live_failure: Option<String>,
    fault: Option<String>,
}

impl Recording {
    fn diagnostic(
        &self,
        job: &Cancellation,
        code: Option<&str>,
        phase: &'static str,
        ms: u128,
        audio_ms: usize,
        rewrite_ms: Option<u64>,
    ) -> Option<String> {
        let q = &self.request;
        if q.private_mode || q.meeting || (q.test && code.is_none()) {
            return None;
        }
        let route = if q.live {
            "live"
        } else if q.model.starts_with("local/") {
            "local"
        } else {
            "file"
        };
        let provider = speech::provider_for_model(&q.model).unwrap_or("local");
        let label = code
            .map(Diagnostics::local_label)
            .unwrap_or_else(|| format!("OK v{}", crate::display_version()));
        let mut detail = format!("{label} {route}/{provider} {phase}={ms}ms audio={audio_ms}ms");
        if let Some(warning) = self.signal_warning {
            detail.push_str(&format!(" warning={warning}"));
        }
        if let Some(duration) = rewrite_ms {
            let provider = speech::text_credential_model(&q.text_model)
                .and_then(speech::credential_provider)
                .unwrap_or("unknown");
            detail.push_str(&format!(" rewrite/{provider}={duration}ms"));
        }
        detail.push_str(&job.network_steps());
        Some(detail)
    }

    // Only already finished acknowledgements. Length alone is never a reason to skip correction.
    fn finished_reply(&self, text: &str) -> bool {
        let q = &self.request;
        matches!(q.mode.as_str(), "corrected" | "standard")
            && !q.test
            && !q.retry
            && !q.note
            && self.config.context.is_empty()
            && self.config.keywords.is_empty()
            && text.strip_suffix(['.', '!']).is_some_and(|body| {
                matches!(
                    body,
                    "Ja" | "Nein"
                        | "Okay"
                        | "Danke"
                        | "Danke schön"
                        | "Vielen Dank"
                        | "Gerne"
                        | "Alles klar"
                        | "Bis später"
                        | "Bis morgen"
                        | "Passt"
                        | "Verstanden"
                        | "Yes"
                        | "No"
                        | "Thanks"
                        | "Thank you"
                        | "Got it"
                )
            })
    }

    fn forget_target(&mut self) {
        self.request.project_id = None;
        self.request.source_app = None;
        self.request.learn = false;
        self.request.use_dictionary = false;
        self.request.excerpt.zeroize();
        self.config.context.zeroize();
        self.config.keywords.zeroize();
        self.aliases.clear();
    }

    fn duration(&self) -> usize {
        self.pcm.len() * 1000 / safety::HZ
    }

    fn append(&mut self, bytes: &[u8]) -> i32 {
        if self.recognized.is_some() || self.stream.as_ref().is_some_and(Live::is_sealed) {
            return 0;
        }
        let (pairs, remainder) = bytes.as_chunks::<2>();
        if !remainder.is_empty() {
            self.fault = Some("Das Mikrofon hat unvollständige Audiodaten geliefert.".into());
            return 2;
        }
        let from = self.pcm.len();
        self.pcm.extend(
            pairs
                .iter()
                .take(safety::MAX_SAMPLES - from)
                .map(|pair| i16::from_le_bytes(*pair)),
        );
        self.forward_live(from);
        if self.fault.is_some() {
            return 2;
        }
        i32::from(self.pcm.len() == safety::MAX_SAMPLES)
    }

    // Buffered packets and later callbacks must follow the same recovery policy.
    fn forward_live(&mut self, from: usize) {
        if let Some(stream) = &mut self.stream
            && let Err(error) = stream.push(&self.pcm[from..])
        {
            // The network worker has failed, not the microphone. Keep recording
            // until the user stops so the complete utterance is recoverable.
            self.live_failure = Some(error);
            self.stream = None;
        }
    }

    fn metadata(&self, text: &str, raw: &str, failed: bool) -> Value {
        let q = &self.request;
        json!({"id":q.id,"mode":q.mode,"model":q.model,"sourceApp":q.source_app,
          "projectId":q.project_id,"durationMs":self.duration(),"sampleRate":safety::HZ,
          "text":text,"rawText":raw,"test":q.test,"learn":q.learn,"retry":q.retry,
          "failed":failed,"note":q.note && !failed,"automatic":q.automatic,
          "recoverLive":q.recover_live})
    }

    fn save_result(&self, library: &mut Library, text: &str, raw: &str, review: bool) -> Reply {
        let q = &self.request;
        if q.test {
            return Ok(Value::Null);
        }
        if q.private_mode {
            let note =
                (q.note && !q.automatic && !review).then_some((text, q.project_id.as_deref()));
            if note.is_none() && !q.retry {
                return Ok(Value::Null);
            }
            // A private retry only needs the source ID unless a note was explicitly requested.
            let saved = library.finish_private(&q.id, q.retry, note)?;
            return Ok(saved.map_or(Value::Null, |id| json!({"noteId":id})));
        }
        // History, statistics and notes have no review step. Keep a flagged
        // rewrite only in the reply to the current, short-lived draft.
        let mut metadata = self.metadata(if review { raw } else { text }, raw, false);
        if review {
            metadata["note"] = json!(false);
        }
        library.record(metadata, &self.pcm)
    }
}

// A desktop explicitly opting in may recover one failed live turn. Only
// PCM and the local reference survive. The editor and context do not.
struct LiveRecovery {
    id: String,
    pcm: Zeroizing<Vec<i16>>,
    expires: Instant,
    // Consuming or revoking the recording wakes the sleeper immediately.
    _expiry: mpsc::Sender<()>,
}

impl LiveRecovery {
    fn arm(slot: &Arc<Mutex<Slot>>, rec: &mut Recording) -> Option<Self> {
        let expires = Instant::now() + Duration::from_secs(120);
        let (expiry, receiver) = mpsc::channel();
        let owner = Arc::downgrade(slot);
        // A dropped UI callback or a stalled event loop must not extend retention.
        // Never move the audio or the recording ID into the timer.
        std::thread::Builder::new()
            .name("recovery-expiry".into())
            .spawn(move || {
                if let Err(mpsc::RecvTimeoutError::Timeout) =
                    receiver.recv_timeout(expires.saturating_duration_since(Instant::now()))
                    && let Some(owner) = owner.upgrade()
                    && let Ok(mut slot) = owner.lock()
                {
                    // Recheck the current deadline, including after a replacement.
                    slot.pending();
                }
            })
            .ok()?;
        Some(Self {
            id: rec.request.id.clone(),
            pcm: std::mem::take(&mut rec.pcm),
            expires,
            _expiry: expiry,
        })
    }
}
const RECOVERY_EXPIRED: &str = "Die vorübergehende Aufnahme ist nicht mehr verfügbar.";

/// 'active' deliberately survives taking 'audio' to process it off the UI thread.
/// A cancel or a late network response cannot resurrect an old dictation.
#[derive(Default)]
struct Slot {
    active: Option<(String, Cancellation)>,
    audio: Option<Recording>,
    recovery: Option<LiveRecovery>,
    target_changed: bool,
    scoped_hints: bool,
    scoped_sent: bool,
    style: Option<&'static str>,
}

impl Slot {
    fn pending(&mut self) -> Option<&LiveRecovery> {
        if self
            .recovery
            .as_ref()
            .is_some_and(|r| Instant::now() >= r.expires)
        {
            self.recovery = None;
        }
        self.recovery.as_ref()
    }

    // Linearize each dispatch with focus changes, including while finish owns the recording.
    // No network or Keychain call is made with the slot locked.
    fn dispatch(&mut self, cancel: &Cancellation, config: &mut Config) -> Result<(), String> {
        self.current(cancel)?;
        if self.target_changed {
            config.context.zeroize();
            config.keywords.zeroize();
        } else if self.scoped_hints {
            self.scoped_sent = true;
        }
        Ok(())
    }

    fn check(&self, id: &str) -> Result<&Cancellation, String> {
        if let Some((job, cancel)) = &self.active
            && job == id
        {
            Ok(cancel)
        } else {
            Err(STOPPED.into())
        }
    }

    fn current(&self, cancel: &Cancellation) -> Result<(), String> {
        if self
            .active
            .as_ref()
            .is_some_and(|(_, token)| token.same_job(cancel))
        {
            Ok(())
        } else {
            Err(STOPPED.into())
        }
    }

    fn stop(&mut self, id: &str) -> bool {
        if let Ok(cancel) = self.check(id) {
            cancel.cancel();
            self.active = None;
            self.audio = None;
            return true;
        }
        false
    }
}

pub struct Engine {
    issues: Diagnostics,
    library: Mutex<Library>,
    models: Arc<models::Models>,
    slot: Arc<Mutex<Slot>>,
    keys: Mutex<Gestures>,
    exercise: Mutex<Gestures>,
}

impl Engine {
    pub fn open(path: &Path) -> Result<Self, String> {
        Ok(Self {
            issues: Diagnostics::default(),
            library: Mutex::new(Library::open(path)?),
            models: Arc::new(models::Models::new(path)?),
            slot: Arc::default(),
            keys: Mutex::default(),
            exercise: Mutex::default(),
        })
    }

    pub fn samples(&self, id: &str) -> Result<Vec<i16>, String> {
        lock(&self.library)?.audio(id)
    }

    /// Return 1 at the duration limit, 2 on a stream error. Ignore stale microphone packets.
    pub fn feed(&self, id: &str, bytes: &[u8]) -> i32 {
        let Ok(mut slot) = self.slot.lock() else {
            return 2;
        };
        let Slot { active, audio, .. } = &mut *slot;
        let Some((job, cancel)) = active else {
            return 0;
        };
        if job != id {
            return 0;
        }
        let Some(rec) = audio else {
            return 0;
        };
        let before = rec.pcm.len();
        let state = rec.append(bytes);
        // Check at most four short windows per second, never the whole recording.
        // Larger models would tie up too much memory while the user is speaking.
        const WINDOW: usize = safety::HZ / 4;
        let samples = rec.pcm.len();
        let longer =
            before < speech::PreparedLocal::WINDOW && samples >= speech::PreparedLocal::WINDOW;
        if state == 0
            && before / WINDOW < samples / WINDOW
            && (rec.prepared.is_none() || longer)
            && rec.request.model.starts_with("local/")
            && !rec.request.meeting
            && !rec.request.retry
            && !rec.request.test
            && let Ok(model) = models::find(&rec.request.model)
            && model.bytes <= 512 * 1024 * 1024
            && (rec.prepared.is_some() || safety::sound_check(&rec.pcm[samples - WINDOW..]).is_ok())
        {
            let cancel = cancel.clone();
            let models = self.models.clone();
            let languages = rec.request.languages.clone();
            // A rendezvous keeps the idle helper on the worker. Dropping the
            // receiver on cancellation releases it without waiting on the UI.
            let (tx, rx) = mpsc::sync_channel(0);
            let previous = rec.prepared.replace(rx);
            drop(slot);
            let _ = std::thread::Builder::new().spawn(move || {
                // A longer recording needs timestamp-aware decoding. Retire
                // the unused short-form helper before loading another model.
                if let Some(idle) = previous {
                    drop(idle.recv());
                }
                if let Ok(path) = models.checked(model)
                    && let Ok(helper) =
                        speech::PreparedLocal::start(&cancel, &path, &languages, samples)
                {
                    let _ = tx.send(helper);
                }
            });
        }
        state
    }

    fn begin(&self, input: Value) -> Reply {
        let (mut q, adaptive) = Request::parse(input)?;
        // Serialize the privacy snapshot with settings updates and record creation.
        // No keychain or network operation runs under either of these locks.
        let mut slot = lock(&self.slot)?;
        if slot.active.is_some() {
            return Err("Ein Diktat ist noch aktiv.".into());
        }
        let mut db = lock(&self.library)?;
        let settings = db.call("settings", json!({}))?;
        q.private_mode |= settings["privateMode"].as_bool().ok_or(LOCAL)?;
        let regular_live = q.live && !q.private_mode && !q.test;
        q.allow_recovery &= regular_live
            && settings["historyDays"]
                .as_i64()
                .is_some_and(|days| days != 0)
            && settings["audioMode"] == "off";
        // A retained recording can be retried without a separate in-memory copy.
        let keeps_failed_audio = regular_live
            && matches!(settings["audioMode"].as_str(), Some("failures" | "all"))
            && settings["audioDays"].as_i64().is_some_and(|days| days != 0);
        if q.private_mode || q.test || q.retry {
            q.excerpt.zeroize();
            q.use_dictionary = false;
            q.source_app = None;
            q.learn = false;
        }
        let excerpt = if q.allow_text
            && !q.note
            && matches!(q.mode.as_str(), "prompt" | "standard" | "corrected")
        {
            safety::safe_excerpt(&q.excerpt)
        } else {
            String::new()
        };
        q.excerpt.zeroize();
        q.excerpt = excerpt;
        let config = Config {
            model: q.model.clone(),
            text_model: q.text_model.clone(),
            live_delay: q.live_delay.clone(),
            languages: q.languages.clone(),
            keywords: vec![],
            // The active draft is intended for the text editor only. It must
            // never travel over a speech upload or a realtime connection.
            context: String::new(),
        };
        // Reject malformed speech hints before a session or upload can start.
        config.language_codes()?;
        // A dictionary is permission to spell words locally. Neither the list
        // nor the result of applying it is a hint for a speech or text service.
        let aliases = if q.use_dictionary
            && matches!(q.mode.as_str(), "standard" | "corrected" | "prompt")
            && adaptive != Some("terminal")
        {
            db.dictionary_rules(&json!({"projectId":q.project_id}))?
        } else {
            Vec::new()
        };
        let pcm = if q.recover_live {
            if q.private_mode
                || slot.pending().is_none_or(|r| r.id != q.id)
                || db.call("recoveryPending", json!({"id":q.id}))? != true
            {
                return Err(RECOVERY_EXPIRED.into());
            }
            slot.recovery.take().ok_or(RECOVERY_EXPIRED)?.pcm
        } else {
            let data = if q.retry {
                db.audio(&q.id)?
            } else {
                Vec::with_capacity(safety::HZ * 4)
            };
            // Meeting chunks share the engine, but are not a new dictation.
            if !q.meeting {
                slot.recovery = None;
            }
            Zeroizing::new(data)
        };
        slot.active = Some((q.job.clone(), Cancellation::default()));
        slot.target_changed = false;
        slot.style = adaptive;
        slot.scoped_sent = false;
        slot.scoped_hints = false;
        slot.audio = Some(Recording {
            request: q,
            config,
            aliases,
            pcm,
            prepared: None,
            keeps_failed_audio,
            connect_requested: false,
            start_failure_logged: false,
            signal_warning: None,
            http: None,
            stream: None,
            recognized: None,
            live_failure: None,
            fault: None,
        });
        Ok(json!(true))
    }

    fn connect(&self, id: &str) -> Reply {
        let start = Instant::now();
        let (mut config, live, prepare_text, cancel) = {
            let mut s = lock(&self.slot)?;
            let cancel = s.check(id)?.clone();
            let rec = s.audio.as_mut().ok_or(STOPPED)?;
            if rec.request.retry
                || rec.request.meeting
                || rec.request.model.starts_with("local/")
                || rec.connect_requested
            {
                return Err(INVALID.into());
            }
            if let Some(reason) = &rec.fault {
                return Err(reason.clone());
            }
            // Reserve one check per recording before leaving the lock for the keychain.
            rec.connect_requested = true;
            let prepare_text = rec.request.allow_text
                && matches!(
                    rec.request.mode.as_str(),
                    "standard" | "corrected" | "prompt"
                );
            (rec.config.clone(), rec.request.live, prepare_text, cancel)
        };
        // Keep DNS, authentication and the session acknowledgement off the audio lock.
        let session = cancel.session();
        let connection = if live {
            with_dictation_key("gpt-live-transcribe", |key| {
                lock(&self.slot)?.dispatch(&cancel, &mut config)?;
                Live::start_with_cancel(key, &config, &cancel)
            })
            .and_then(|stream| {
                if prepare_text {
                    session.prepare();
                }
                stream.wait_ready()
            })
            .map(Some)
        } else {
            with_dictation_key(&config.model, |key| {
                session.check_dictation(key, &config.model)
            })
            .map(|()| None)
        };
        let mut s = lock(&self.slot)?;
        s.current(&cancel)?;
        let rec = s.audio.as_mut().ok_or(STOPPED)?;
        if let Some(reason) = &rec.fault {
            return Err(reason.clone());
        }
        rec.stream = match connection {
            Ok(stream) => stream,
            Err(error) => {
                // An in-flight key prompt can time out mid-utterance. If local
                // recovery is allowed, keep accepting the remaining speech until
                // release, just like a dropped socket. Never initiate a late send.
                if live
                    && error == speech::KEY_WAIT
                    && (rec.request.allow_recovery || rec.keeps_failed_audio)
                    && !rec.pcm.is_empty()
                {
                    rec.live_failure = Some(error);
                    return Ok(json!(false));
                }
                rec.fault = Some(error.clone());
                if !rec.request.private_mode {
                    let code = speech::failure_code(&error).unwrap_or(if live {
                        "SP-LIVE-07"
                    } else {
                        "SP-STT-02"
                    });
                    let _ = self.issues.set_for(code, Some(id));
                    // This may fail before the microphone has delivered its first packet.
                    // In that case the native client cancels instead of calling finish.
                    rec.start_failure_logged = true;
                    let detail = rec.diagnostic(
                        &cancel,
                        Some(code),
                        "start",
                        start.elapsed().as_millis(),
                        rec.duration(),
                        None,
                    );
                    drop(s);
                    if let Some(detail) = detail
                        && let Ok(db) = self.library.lock()
                    {
                        db.log_diagnostic(&detail, false);
                    }
                }
                return Err(error);
            }
        };
        rec.http = Some(session);
        if live && !rec.pcm.is_empty() {
            rec.forward_live(0);
        }
        Ok(json!(true))
    }

    // Called on the same serial worker as finish, after the last microphone packet.
    // Only the sound may be processed before the editor confirms its identity.
    fn recognize_buffered(&self, id: &str) -> Reply {
        let (mut rec, cancel) = {
            let mut slot = lock(&self.slot)?;
            let cancel = slot.check(id)?.clone();
            let rec = slot.audio.as_ref().ok_or(STOPPED)?;
            if rec.request.live
                || rec.request.retry
                || rec.request.meeting
                || rec.recognized.is_some()
                || rec.fault.is_some()
                || !rec.config.context.is_empty()
                || !rec.config.keywords.is_empty()
                || safety::sound_check(&rec.pcm).is_err()
            {
                return Ok(json!(false));
            }
            (slot.audio.take().ok_or(STOPPED)?, cancel)
        };
        let start = Instant::now();
        let result = self.recognize(&mut rec, &cancel);
        let mut slot = lock(&self.slot)?;
        slot.current(&cancel)?;
        if slot.target_changed {
            rec.forget_target();
        }
        rec.recognized = Some((result, start.elapsed()));
        slot.audio = Some(rec);
        Ok(json!(true))
    }

    fn finish(&self, id: &str) -> Reply {
        let (mut rec, cancel) = {
            let mut slot = lock(&self.slot)?;
            let cancel = slot.check(id)?.clone();
            (slot.audio.take().ok_or(STOPPED)?, cancel)
        };
        // A recoverable failure moves the PCM into the temporary retry slot.
        let audio_ms = rec.duration();
        let early = rec.recognized.as_ref().map(|(_, elapsed)| *elapsed);
        let start = Instant::now();
        let result = self.process(&mut rec, &cancel);
        if !rec.start_failure_logged && !rec.request.private_mode {
            let code = match &result {
                Ok(reply) => reply["failureCode"].as_str(),
                Err(_) => self.issues.job_code(id),
            };
            if result.is_ok() || code.is_some() {
                let reply = result.as_ref().ok();
                let ms = reply
                    .and_then(|r| r["transcriptionMs"].as_u64())
                    .map(u128::from)
                    .unwrap_or_else(|| early.unwrap_or_else(|| start.elapsed()).as_millis());
                if let Some(detail) = rec.diagnostic(
                    &cancel,
                    code,
                    "recognize",
                    ms,
                    audio_ms,
                    reply.and_then(|r| r["rewriteMs"].as_u64()),
                ) && let Ok(db) = self.library.lock()
                {
                    db.log_diagnostic(&detail, code.is_none());
                }
            }
        }
        result
    }

    fn recognize(&self, rec: &mut Recording, cancel: &Cancellation) -> Result<String, String> {
        let q = &rec.request;
        if let Some(reason) = rec.fault.take().or_else(|| rec.live_failure.take()) {
            Err(reason)
        } else if q.model.starts_with("local/") {
            // A missing, corrupt or cancelled local model must never fall back to any cloud.
            // Revalidate on release, even if the helper has already loaded the
            // model. A cold start is only safe before writing the first byte.
            let helper = rec.prepared.take().and_then(|rx| rx.recv().ok());
            models::find(&q.model)
                .and_then(|m| self.models.checked(m))
                .and_then(|path| {
                    lock(&self.slot)?.current(cancel)?;
                    if let Some(mut helper) = helper
                        && helper.waiting()
                    {
                        return helper.transcribe(cancel, &rec.pcm);
                    }
                    speech::transcribe_local(cancel, &path, &q.languages, &rec.pcm)
                })
        } else if q.live {
            rec.stream
                .take()
                .ok_or_else(|| "Die Live-Verbindung war nicht bereit.".to_string())
                .and_then(Live::finish)
        } else if (q.checks_openai() || rec.connect_requested) && rec.http.is_none() {
            // An early release must never bypass the model check.
            Err(speech::NETWORK.into())
        } else {
            with_dictation_key(&q.model, |key| {
                lock(&self.slot)?.dispatch(cancel, &mut rec.config)?;
                rec.http.get_or_insert_with(|| cancel.session()).transcribe(
                    key,
                    &rec.config,
                    &rec.pcm,
                )
            })
        }
    }

    // A settled slot keeps cancellation and any recovery write indivisible.
    fn recognition_failure(&self, rec: &mut Recording, slot: &mut Slot, reason: String) -> Reply {
        let q = &rec.request;
        if q.meeting && reason == speech::EMPTY {
            // Background noise can exceed the local volume floor without containing words.
            return Ok(json!({"id": q.id, "text": "", "noSpeech": true}));
        }
        let code = speech::failure_code(&reason).unwrap_or(if q.live {
            "SP-LIVE-07"
        } else if q.model.starts_with("local/") {
            "SP-STT-03"
        } else if q.recover_live {
            "SP-LIVE-08"
        } else {
            "SP-STT-02"
        });
        if !q.private_mode {
            let _ = self.issues.set_for(code, Some(&q.job));
        }
        if q.test || q.retry || q.private_mode {
            return Err(reason);
        }
        if slot.target_changed {
            rec.forget_target();
        }
        let mut failure = rec.metadata("", "", true);
        failure["failureCode"] = json!(code);
        let mut db = lock(&self.library)?;
        let info = db.record(failure, &rec.pcm);
        // Existing audio retention already provides a retry. Otherwise hold a
        // single failed recording only while its normal history slot exists.
        if rec.request.live
            && rec.request.allow_recovery
            && info.is_ok()
            && db
                .call("recoveryPending", json!({"id":rec.request.id}))
                .is_ok_and(|v| v == true)
        {
            slot.recovery = LiveRecovery::arm(&self.slot, rec);
        }
        let tail = match info {
            Ok(v) if v["hasAudio"] == true => {
                " Du kannst die Aufnahme im Verlauf erneut verarbeiten."
            }
            Err(_) => " Die Aufnahme konnte nicht gesichert werden.",
            _ => "",
        };
        Err(format!("{reason}{tail}"))
    }

    fn process(&self, rec: &mut Recording, cancel: &Cancellation) -> Reply {
        let timer = Instant::now();
        let job = rec.request.job.clone();
        // Release this job under the same lock that protects the write. An Esc
        // arriving after the write must never report a successful cancellation.
        let settle = || -> Result<MutexGuard<'_, Slot>, String> {
            let mut slot = lock(&self.slot)?;
            slot.current(cancel)?;
            slot.stop(&job);
            Ok(slot)
        };
        if let Err(sound) = safety::sound_check(&rec.pcm) {
            let _slot = settle()?;
            let failure = rec
                .fault
                .take()
                .or_else(|| rec.live_failure.take())
                .or_else(|| rec.stream.as_ref().and_then(Live::failure));
            if !rec.request.private_mode {
                let code = failure.as_deref().and_then(speech::failure_code).unwrap_or(
                    if rec.pcm.len() < safety::HZ / 6 {
                        "SP-MIC-04"
                    } else {
                        "SP-MIC-05"
                    },
                );
                let _ = self.issues.set_for(code, Some(&job));
            }
            return Err(failure.unwrap_or(sound));
        }
        lock(&self.slot)?.current(cancel)?;
        let (result, elapsed, prior) = match rec.recognized.take() {
            Some((result, elapsed)) => (result, elapsed, elapsed),
            None => (self.recognize(rec, cancel), timer.elapsed(), Duration::ZERO),
        };
        let raw = match result {
            Ok(text) => text,
            Err(reason) => {
                let mut slot = settle()?;
                return self.recognition_failure(rec, &mut slot, reason);
            }
        };
        let transcription_ms = elapsed.as_millis();
        let q = &rec.request;
        let raw_sensitive = sensitive(&raw);
        if raw_sensitive {
            rec.aliases.clear();
        }
        let mut dictated = wording::replace(&raw, &rec.aliases);
        let finished = dictated == raw && rec.finished_reply(&dictated);
        let polish = !finished && matches!(q.mode.as_str(), "prompt" | "corrected" | "standard");
        let mut profile = lock(&self.slot)?.style;
        let mut rewrite_ms = None;
        let mut failure_code = None;
        let mut warning = None;
        let mut rewrite = None;
        let mut rewrite_spelled = false;
        let private_content = raw_sensitive || (dictated != raw && sensitive(&dictated));
        if polish && q.allow_text && profile != Some("terminal") && !private_content {
            let started = Instant::now();
            lock(&self.slot)?.current(cancel)?;
            let credential = if q.text_model.is_empty() {
                "gpt-transcribe"
            } else {
                speech::text_credential_model(&q.text_model)?
            };
            match with_dictation_key(credential, |key| {
                {
                    let mut slot = lock(&self.slot)?;
                    slot.current(cancel)?;
                    profile = slot.style;
                    if profile == Some("terminal") {
                        return Ok(None);
                    }
                    if !slot.target_changed && !q.excerpt.is_empty() {
                        slot.scoped_hints = true;
                        if !rec.config.context.is_empty() {
                            rec.config.context.push('\n');
                        }
                        rec.config.context.push_str(&q.excerpt);
                    }
                    slot.dispatch(cancel, &mut rec.config)?;
                    if slot.target_changed {
                        dictated = raw.as_str().into();
                        rec.aliases.clear();
                    }
                }
                rec.http
                    .get_or_insert_with(|| cancel.session())
                    .rewrite(key, &rec.config, profile.unwrap_or(&q.mode), &raw)
                    .map(Some)
            }) {
                Ok(None) => (),
                Ok(Some(processed)) => {
                    // Compare both alternatives with the very same local spellings.
                    // The model saw only the raw recognition, never a replacement.
                    let repeats = safety::repeats_context(&raw, &processed, &q.excerpt);
                    let replacement = wording::replace(&processed, &rec.aliases);
                    rewrite_spelled = replacement != processed;
                    let terms = rec
                        .aliases
                        .iter()
                        .filter(|(_, term)| dictated.contains(term))
                        .map(|(_, term)| term.clone())
                        .collect::<Vec<_>>();
                    warning = safety::review_reason(
                        &dictated,
                        &replacement,
                        profile.unwrap_or(&q.mode),
                        &terms,
                    )
                    .map(str::to_owned);
                    if repeats || safety::repeats_context(&dictated, &replacement, &q.excerpt) {
                        warning = Some("Die Überarbeitung könnte den Inhalt verändern.".into());
                    } else if !replacement.trim().is_empty() {
                        rewrite = Some(match replacement {
                            std::borrow::Cow::Borrowed(_) => processed,
                            std::borrow::Cow::Owned(text) => text,
                        });
                    }
                }
                Err(e) => {
                    failure_code = Some(speech::failure_code(&e).unwrap_or("SP-TEXT-01"));
                    warning = Some(format!("Nur die Transkription liegt vor. {e}"));
                }
            }
            rewrite_ms = Some(started.elapsed().as_millis());
        }
        let slot = settle()?;
        // If the app changed during the model call, reflow locally for the new destination.
        // In particular never carry prose rewritten for a chat into a shell.
        let profile_changed = profile != slot.style;
        if profile_changed {
            failure_code = None;
            warning = None;
            rewrite = None;
        }
        let mut used_original = q.original_on_warning
            && ((!q.test && !q.retry) || q.mode == "standard")
            && warning.is_some();
        let mut rewrite_warning = if used_original {
            warning = None;
            // Never forward the suggestion or an upstream error in the fallback notice.
            Some(if rewrite.take().is_some() {
                "Die Überarbeitung könnte den Inhalt verändern.".to_owned()
            } else {
                "Die Textbearbeitung ist fehlgeschlagen.".to_owned()
            })
        } else {
            None
        };
        let original = if slot.style == Some("terminal") {
            raw.as_str()
        } else {
            rewrite.as_deref().unwrap_or(&dictated)
        };
        let styled = if polish && warning.is_none() {
            layout::format(
                original,
                slot.style.unwrap_or(&q.mode),
                rewrite.is_some().then_some(dictated.as_ref()),
            )
        } else {
            original.into()
        };
        // A project-specific rewrite can finish after focus has moved. Do not archive its
        // spellings or recipient-specific wording as a global result.
        let dictionary_applied = if rewrite.is_some() {
            rewrite_spelled
        } else {
            dictated != raw
        };
        let drop_scoped = slot.target_changed
            && (dictated != raw || dictionary_applied || (slot.scoped_sent && rewrite.is_some()));
        let text = if drop_scoped {
            warning = None;
            if polish {
                used_original = true;
                rewrite_warning = Some("Das vorherige Feld hatte eigenen Kontext.".to_string());
            }
            raw.as_str()
        } else {
            styled.as_ref()
        };
        if slot.target_changed {
            rec.forget_target();
        }
        let q = &rec.request;
        // Older clients rely on warning for both storage failures and unsafe rewrites.
        let needs_review = warning.is_some();
        let skip_save =
            q.test || (q.private_mode && !q.retry && (!q.note || q.automatic || needs_review));
        let saved = if skip_save {
            Ok(Value::Null)
        } else {
            rec.save_result(&mut *lock(&self.library)?, text, &raw, needs_review)
        };
        let saved = match saved {
            Ok(info) => info,
            Err(e) => {
                failure_code = Some("SP-STORE-01");
                let failure = format!("Das Diktat konnte nicht lokal gespeichert werden. {e}");
                warning = Some(match warning {
                    Some(review) => format!("{review} {failure}"),
                    None => failure,
                });
                Value::Null
            }
        };
        if let Some(code) = failure_code
            && !q.private_mode
        {
            let _ = self.issues.set_for(code, Some(&job));
        }
        Ok(json!({
            "id": q.id,
            "rawText": raw,
            "text": text,
            "model": q.model,
            "textModel": if rewrite_ms.is_some() { q.text_model.as_str() } else { "" },
            "mode": q.mode,
            "durationMs": rec.duration(),
            "latencyMs": (prior + timer.elapsed()).as_millis() as u64,
            "transcriptionMs": transcription_ms,
            "rewriteMs": rewrite_ms,
            "finishedReply": finished,
            "locallyFormatted": styled != original && text == styled.as_ref(),
            "dictionaryApplied": dictionary_applied && !slot.target_changed && slot.style != Some("terminal"),
            "liveDelay": q.live.then(|| q.live_delay.as_deref().unwrap_or("medium")),
            "warning": warning,
            "needsReview": needs_review,
            "sensitive": private_content || (text != dictated && sensitive(text)),
            "usedOriginal": used_original,
            "failureCode": failure_code,
            "rewriteWarning": rewrite_warning,
            "saved": saved,
            "projectId": q.project_id,
        }))
    }

    pub fn call(&self, op: &str, data: Value) -> Reply {
        match op {
            "correctionChanges" => {
                let original = field(&data, "original")?;
                let text = field(&data, "text")?;
                if original.len().max(text.len()) > 512 * 1024 {
                    return Err(INVALID.into());
                }
                Ok(spokello_library::correction_changes(original, text))
            }
            "dictionaryTest" => {
                let text = field(&data, "text")?;
                if text.len() > 8192 || sensitive(text) || text.contains('\0') {
                    return Err(
                        "Verwende einen kurzen Beispielsatz ohne vertrauliche Daten.".into(),
                    );
                }
                let db = lock(&self.library)?;
                if db.private_mode()? {
                    return Err(INVALID.into());
                }
                let rules = db.dictionary_rules(&data)?;
                drop(db);
                Ok(json!({"text":wording::replace(text,&rules)}))
            }
            "dictionaryConfig" => {
                if lock(&self.library)?.private_mode()? {
                    return Err(INVALID.into());
                }
                let file = data.get("path").map(|_| field(&data, "path")).transpose()?;
                let exe = std::env::current_exe().map_err(|_| INVALID)?;
                let folder = exe.parent().ok_or(INVALID)?;
                #[cfg(target_os = "macos")]
                let helper = folder.parent().ok_or(INVALID)?.join("Helpers/spokello-mcp");
                #[cfg(not(target_os = "macos"))]
                let helper = folder.join(format!("spokello-mcp{}", std::env::consts::EXE_SUFFIX));
                if !helper.symlink_metadata().is_ok_and(|meta| meta.is_file()) {
                    return Err("Der lokale MCP-Server fehlt neben der App.".into());
                }
                let command = helper.to_str().ok_or(INVALID)?;
                if command.chars().any(char::is_control) {
                    return Err(INVALID.into());
                }
                let args = if let Some(path) = file {
                    let path = Path::new(path);
                    if !path
                        .extension()
                        .is_some_and(|s| s.eq_ignore_ascii_case("json"))
                        || path.to_string_lossy().chars().any(char::is_control)
                        || spokello_library::wordlist::read_file(path)
                            .and_then(|s| spokello_library::wordlist::read_dictionary(&s))
                            .is_none()
                    {
                        return Err("Bitte wähle eine exportierte Spokello-Wortliste.".into());
                    }
                    json!(["--dictionary", path])
                } else {
                    json!(["--empty-dictionary"])
                };
                // The JSON representation of a plain string or string array
                // is also valid TOML here. Never emit a shell command.
                Ok(json!(format!(
                    "[mcp_servers.spokello_dictionary]\ncommand = {}\nargs = {args}\n",
                    json!(command)
                )))
            }
            "dictionaryFile" => {
                let path = Path::new(field(&data, "path")?);
                if lock(&self.library)?.private_mode()?
                    || !path.extension().and_then(|s| s.to_str()).is_some_and(|s| {
                        matches!(s.to_ascii_lowercase().as_str(), "json" | "txt" | "tsv")
                    })
                {
                    return Err(INVALID.into());
                }
                let source = spokello_library::wordlist::read_file(path).ok_or(
                    "Wähle eine UTF-8-Wortliste mit 1 bis 500 Einträgen und höchstens 256 KiB.",
                )?;
                let mut db = lock(&self.library)?;
                let mut request = data;
                request["source"] = json!(source);
                db.call("dictionaryPreview", request)
            }
            "setDictionaryEnabled"
            | "setDictionaryWord"
            | "saveDictionaryWord"
            | "dictionaryApply"
            | "deleteKnowledge"
            | "saveKnowledge"
            | "blockKnowledge"
            | "clearKnowledge" => {
                let slot = lock(&self.slot)?;
                if slot.active.is_some() {
                    return Err("Beende zuerst dein Diktat.".into());
                }
                let mut db = lock(&self.library)?;
                if db.private_mode()? {
                    return Err(INVALID.into());
                }
                db.call(op, data)
            }
            "containsSensitiveText" => Ok(json!(sensitive(field(&data, "text")?))),
            "history" => {
                let mut result = lock(&self.library)?.call(op, data)?;
                if let Some(rows) = result.as_array_mut() {
                    for row in rows {
                        if let Some(message) = row
                            .get("failureCode")
                            .and_then(Value::as_str)
                            .and_then(Diagnostics::history_message)
                        {
                            row["failureReason"] = json!(message);
                        }
                    }
                }
                Ok(result)
            }
            "liveRecovery" => {
                let mut slot = lock(&self.slot)?;
                Ok(json!(slot.pending().map(|r| &r.id)))
            }
            "discardLiveRecovery" => {
                let mut slot = lock(&self.slot)?;
                if data.get("id").is_none() || slot.pending().is_some_and(|r| data["id"] == r.id) {
                    slot.recovery = None;
                }
                Ok(json!(true))
            }
            "issueReport" | "historyIssue" | "recordIssue" => {
                // Serialize the privacy check and the operation with settings changes.
                let library = lock(&self.library)?;
                if library.private_mode()? {
                    self.issues.clear();
                    return if op == "recordIssue" {
                        Err(INVALID.into())
                    } else {
                        Ok(Value::Null)
                    };
                }
                if op == "issueReport" {
                    return Ok(self.issues.report());
                }
                let fields = data.as_object().ok_or(INVALID)?;
                let code = field(&data, "code")?;
                let mut detail = Diagnostics::local_label(code);
                if fields.len() != 1 {
                    if op != "recordIssue"
                        || !matches!(code, "SP-PASTE-01" | "SP-PASTE-02" | "SP-PASTE-03")
                    {
                        return Err(INVALID.into());
                    }
                    // Only these fixed labels may enter the local log. The public
                    // single-issue report continues to be derived from the code alone.
                    let clipboard = field(&data, "clipboard")?;
                    if !matches!(clipboard, "copied" | "changed" | "skipped" | "failed") {
                        return Err(INVALID.into());
                    }
                    if fields.len() == 3 {
                        let check = field(&data, "check")?;
                        if !matches!(
                            (code, check),
                            (
                                "SP-PASTE-01",
                                "field_missing"
                                    | "field_lost"
                                    | "confirmation_required"
                                    | "write_blocked"
                                    | "window_unverified"
                                    | "input_changed"
                            ) | (
                                "SP-PASTE-02",
                                "no_reply"
                                    | "input_changed"
                                    | "target_unverified"
                                    | "unreadable"
                                    | "text_unchanged"
                                    | "menu_unchanged"
                                    | "text_mismatch"
                                    | "cursor_unverified"
                            )
                        ) {
                            return Err(INVALID.into());
                        }
                        detail.push_str(&format!(" check={check}"));
                    } else if fields.len() != 2 {
                        return Err(INVALID.into());
                    }
                    detail.push_str(&format!(" clipboard={clipboard}"));
                }
                if op == "historyIssue" {
                    return Diagnostics::history_report(code);
                }
                self.issues.set(code)?;
                library.log_diagnostic(&detail, false);
                Ok(json!(true))
            }
            "clearIssue" => {
                if data.get("job").is_some() {
                    self.issues.clear_job(field(&data, "job")?);
                } else {
                    self.issues.clear();
                }
                Ok(json!(true))
            }
            "checkUpdate" => crate::update::check(&data).map_err(Into::into),
            "cachedUpdate" => crate::update::cached().map_err(Into::into),
            "desktopRelease" => {
                let (build, mut notes) = crate::update::release_notes()?;
                // Earlier versions have no marker. Only an already configured profile can
                // have been upgraded. Onboarding also establishes a baseline for next time.
                let configured = data["configured"].as_bool().ok_or(INVALID)?;
                if data["build"] != build || data["version"] != notes["version"] {
                    return Err(INVALID.into());
                }
                let first = lock(&self.library)?.first_desktop_launch(build)?;
                notes["updated"] = json!(first && configured);
                Ok(notes)
            }
            "gesture" | "practice" => {
                let mut machine = lock(if op == "gesture" {
                    &self.keys
                } else {
                    &self.exercise
                })?;
                Ok(json!(
                    machine.change(from_value(data).map_err(|_| INVALID)?)
                ))
            }
            "begin" => self.begin(data),
            "targetStyle" => {
                let mut slot = lock(&self.slot)?;
                slot.check(field(&data, "id")?)?;
                if slot.style.is_some() {
                    slot.style = Some(style(field(&data, "profile")?)?);
                }
                Ok(json!(true))
            }
            "targetChanged" => {
                let mut slot = lock(&self.slot)?;
                slot.check(field(&data, "id")?)?;
                slot.target_changed = true;
                if let Some(rec) = &mut slot.audio {
                    rec.forget_target();
                }
                Ok(json!(!slot.scoped_sent))
            }
            "connect" => self.connect(field(&data, "id")?),
            "signalWarning" => {
                let mut slot = lock(&self.slot)?;
                slot.check(field(&data, "id")?)?;
                let rec = slot.audio.as_mut().ok_or(STOPPED)?;
                rec.signal_warning = Some(match field(&data, "code")? {
                    "SP-MIC-05" => "SP-MIC-05",
                    "SP-STT-01" => "SP-STT-01",
                    _ => return Err(INVALID.into()),
                });
                Ok(json!(true))
            }
            "recognizeBuffered" => self.recognize_buffered(field(&data, "id")?),
            "sealLive" => {
                let mut slot = lock(&self.slot)?;
                slot.check(field(&data, "id")?)?;
                let rec = slot.audio.as_mut().ok_or(STOPPED)?;
                // No lookups or text corrections here. The target can still be
                // invalidated before finish() stores or discloses any context.
                let ready = rec.request.live
                    && rec.fault.is_none()
                    && rec.live_failure.is_none()
                    && safety::sound_check(&rec.pcm).is_ok()
                    && rec.stream.as_mut().is_some_and(|live| live.seal().is_ok());
                Ok(json!(ready))
            }
            "finish" => self.finish(field(&data, "id")?),
            "cancel" => Ok(json!(lock(&self.slot)?.stop(field(&data, "id")?))),
            "clearHistory" | "clearAudio" | "clearText" | "deleteHistory" => {
                let mut slot = lock(&self.slot)?;
                if op != "deleteHistory" || slot.pending().is_some_and(|r| data["id"] == r.id) {
                    slot.recovery = None;
                }
                lock(&self.library)?.call(op, data)
            }
            "setSettings" | "deleteProject" => {
                let mut slot = lock(&self.slot)?;
                if slot.active.is_some() {
                    let message = if op == "deleteProject" {
                        "Beende das Diktat vor dem Löschen eines Projekts."
                    } else {
                        "Beende das Diktat vor dem Ändern der Speichereinstellungen."
                    };
                    return Err(message.into());
                }
                let result = lock(&self.library)?.call(op, data)?;
                if op == "setSettings" {
                    slot.recovery = None;
                    if result["privateMode"] == true {
                        self.issues.clear();
                    }
                }
                Ok(result)
            }
            "partial" => {
                let slot = lock(&self.slot)?;
                slot.check(field(&data, "id")?)?;
                Ok(json!(
                    slot.audio
                        .as_ref()
                        .and_then(|r| r.stream.as_ref())
                        .map(Live::partial)
                        .unwrap_or_default()
                ))
            }
            "meetingPlatform" => Ok(json!(crate::meeting_platform(field(&data, "address")?))),
            "localLanguages" => Ok(json!(speech::local_language_codes().collect::<Vec<_>>())),
            "batchModels" => Ok(json!(speech::BATCH_MODELS)),
            "textModels" => Ok(json!(speech::TEXT_MODELS)),
            "chatModels" => Ok(json!(speech::CHAT_MODELS)),
            "checkSpeechLanguages" => {
                let hints: Vec<String> =
                    from_value(data["languages"].clone()).map_err(|_| INVALID)?;
                Config::normalize_languages(&hints)?;
                Ok(json!(true))
            }
            "checkModelChoice" => {
                speech::check_openai_choice(
                    field(&data, "model")?,
                    data["text"].as_bool().ok_or(INVALID)?,
                )?;
                Ok(json!(true))
            }
            "localModels" => self.models.catalog(),
            "searchHub" => models::search(field(&data, "query")?),
            "localReady" => {
                self.models.ready(field(&data, "model")?)?;
                Ok(json!(true))
            }
            "localDownload" => {
                self.models.download(field(&data, "model")?)?;
                Ok(json!(true))
            }
            "cancelDownload" => Ok(json!(self.models.cancel(field(&data, "model")?)?)),
            "removeLocalModel" => {
                let slot = lock(&self.slot)?;
                if slot.active.is_some() {
                    return Err("Beende zuerst das aktive Diktat.".into());
                }
                self.models.remove(field(&data, "model")?)?;
                Ok(json!(true))
            }
            "hasKey" => Ok(json!(vault::exists_for(credential_model(&data)?)?)),
            "removeKey" => {
                vault::remove_for(credential_model(&data)?)?;
                Ok(json!(true))
            }
            "checkKey" => {
                let model = field(&data, "model")?;
                let start = Instant::now();
                crate::check_saved_key(model)?;
                Ok(json!({"model":model,"latencyMs":start.elapsed().as_millis() as u64}))
            }
            "transform" => {
                let config = Config {
                    model: String::new(),
                    text_model: field(&data, "textModel")?.into(),
                    live_delay: None,
                    languages: vec![],
                    keywords: vec![],
                    context: String::new(),
                };
                let action = field(&data, "action")?;
                let text = field(&data, "text")?;
                if !matches!(action, "summary" | "prompt" | "corrected" | "meeting") {
                    return Err(INVALID.into());
                }
                if sensitive(text) {
                    return Err(
                        "Mögliche Zugangsdaten erkannt. Der Text bleibt auf diesem Gerät.".into(),
                    );
                }
                let credential = speech::text_credential_model(&config.text_model)?;
                Ok(json!(vault::with_model_key(credential, |k| {
                    speech::rewrite(k, &config, action, text)
                })?))
            }
            other => lock(&self.library)?.call(other, data),
        }
    }
}
