use crate::{gestures::Gestures, layout, models, safety, vault, wording};
use serde::Deserialize;
use serde_json::{Value, from_value, json};
use std::{
    path::Path,
    sync::{Mutex, MutexGuard},
    time::Instant,
};
use whisperless_credentials::sensitive;
use whisperless_library::Library;
use whisperless_speech::{self as speech, Config};
use zeroize::{Zeroize, Zeroizing};

use {
    crate::vault::with_model_key as with_dictation_key,
    whisperless_speech::{Cancellation, Live, Session},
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
    note: bool,
    automatic: bool,
    test: bool,
    meeting: bool,
    retry: bool,
    original_on_warning: bool,
}

impl Request {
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
            if speech::provider_for_model(slot)? != q.text_provider {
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
    stream: Option<Live>,
    fault: Option<String>,
}

impl Recording {
    // Only already finished acknowledgements. Length alone is never a reason to skip correction.
    fn finished_reply(&self, text: &str) -> bool {
        let q = &self.request;
        matches!(q.mode.as_str(), "corrected" | "standard")
            && !q.test
            && !q.retry
            && !q.note
            && self.config.context.is_empty()
            && self.config.keywords.is_empty()
            && self.aliases.is_empty()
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
        self.config.context.zeroize();
        self.config.keywords.zeroize();
        self.aliases.clear();
    }

    fn duration(&self) -> usize {
        self.pcm.len() * 1000 / safety::HZ
    }

    fn append(&mut self, bytes: &[u8]) -> i32 {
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
            self.fault = Some(error);
            self.stream = None;
        }
    }

    fn metadata(&self, text: &str, raw: &str, failed: bool) -> Value {
        let q = &self.request;
        json!({"id":q.id,"mode":q.mode,"model":q.model,"sourceApp":q.source_app,
          "projectId":q.project_id,"durationMs":self.duration(),"sampleRate":safety::HZ,
          "text":text,"rawText":raw,"test":q.test,"learn":q.learn,"retry":q.retry,
          "failed":failed,"note":q.note && !failed,"automatic":q.automatic})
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

/// 'active' deliberately survives taking 'audio' to process it off the UI thread.
/// A cancel or a late network response cannot resurrect an old dictation.
#[derive(Default)]
struct Slot {
    active: Option<(String, Cancellation)>,
    audio: Option<Recording>,
    target_changed: bool,
    scoped_hints: bool,
    scoped_sent: bool,
    style: Option<&'static str>,
}

impl Slot {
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
    library: Mutex<Library>,
    models: models::Models,
    slot: Mutex<Slot>,
    keys: Mutex<Gestures>,
    exercise: Mutex<Gestures>,
}

impl Engine {
    pub fn open(path: &Path) -> Result<Self, String> {
        Ok(Self {
            library: Mutex::new(Library::open(path)?),
            models: models::Models::new(path)?,
            slot: Mutex::default(),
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
        if slot.check(id).is_err() {
            return 0;
        }
        slot.audio.as_mut().map_or(0, |r| r.append(bytes))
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
        if q.private_mode || q.test || q.retry {
            q.excerpt.zeroize();
            q.use_dictionary = false;
            q.source_app = None;
            q.learn = false;
        }
        let excerpt = safety::safe_excerpt(&q.excerpt);
        q.excerpt.zeroize();
        let mut config = Config {
            model: q.model.clone(),
            text_model: q.text_model.clone(),
            live_delay: q.live_delay.clone(),
            languages: q.languages.clone(),
            keywords: vec![],
            context: excerpt.clone(),
        };
        let mut aliases = Vec::new();
        if q.use_dictionary {
            let mut hints = db.call(
                "context",
                json!({"projectId":q.project_id,"text":excerpt,"limit":24,"learn":q.learn}),
            )?;
            config.keywords = from_value(hints["keywords"].take()).unwrap_or_default();
            aliases = from_value(hints["aliases"].take()).unwrap_or_default();
            if let Some(prompt) = hints["prompt"].as_str().filter(|s| !s.is_empty()) {
                config.context = format!("{}\n{}", prompt, excerpt);
            }
        }
        let pcm = if q.retry {
            db.audio(&q.id)?
        } else {
            Vec::with_capacity(safety::HZ * 4)
        };
        slot.active = Some((q.job.clone(), Cancellation::default()));
        slot.target_changed = false;
        slot.style = adaptive;
        slot.scoped_sent = false;
        slot.scoped_hints = !excerpt.is_empty()
            || (q.project_id.is_some()
                && (!config.context.is_empty()
                    || !config.keywords.is_empty()
                    || !aliases.is_empty()));
        slot.audio = Some(Recording {
            request: q,
            config,
            aliases,
            pcm: Zeroizing::new(pcm),
            stream: None,
            fault: None,
        });
        Ok(json!(true))
    }

    fn connect(&self, id: &str) -> Reply {
        let (mut config, cancel) = {
            let s = lock(&self.slot)?;
            let cancel = s.check(id)?.clone();
            let rec = s.audio.as_ref().ok_or(STOPPED)?;
            if !rec.request.live || rec.stream.is_some() {
                return Err(INVALID.into());
            }
            if let Some(reason) = &rec.fault {
                return Err(reason.clone());
            }
            (rec.config.clone(), cancel)
        };
        let stream = with_dictation_key("gpt-live-transcribe", |key| {
            lock(&self.slot)?.dispatch(&cancel, &mut config)?;
            Live::start_with_cancel(key, &config, &cancel)
        });
        let mut s = lock(&self.slot)?;
        s.current(&cancel)?;
        let rec = s.audio.as_mut().ok_or(STOPPED)?;
        // Finish drains the last microphone packet and applies the normal recovery policy.
        rec.stream = Some(stream.inspect_err(|error| rec.fault = Some(error.clone()))?);
        if !rec.pcm.is_empty() {
            rec.forward_live(0);
        }
        Ok(json!(true))
    }

    fn finish(&self, id: &str) -> Reply {
        let (mut rec, cancel) = {
            let mut slot = lock(&self.slot)?;
            let cancel = slot.check(id)?.clone();
            (slot.audio.take().ok_or(STOPPED)?, cancel)
        };
        self.process(&mut rec, &cancel)
    }

    fn recognize(
        &self,
        rec: &mut Recording,
        cancel: &Cancellation,
        session: &Session<'_>,
    ) -> Result<String, String> {
        let q = &rec.request;
        if let Some(reason) = rec.fault.take() {
            Err(reason)
        } else if q.model.starts_with("local/") {
            // A missing, corrupt or cancelled local model must never fall back to any cloud.
            let signal = cancel;
            models::find(&q.model)
                .and_then(|m| self.models.checked(m))
                .and_then(|path| {
                    lock(&self.slot)?.current(cancel)?;
                    speech::transcribe_local(signal, &path, &q.languages, &rec.pcm)
                })
        } else if q.live {
            rec.stream
                .take()
                .ok_or_else(|| "Die Live-Verbindung war nicht bereit.".to_string())
                .and_then(Live::finish)
        } else {
            with_dictation_key(&q.model, |key| {
                lock(&self.slot)?.dispatch(cancel, &mut rec.config)?;
                session.transcribe(key, &rec.config, &rec.pcm)
            })
        }
    }

    // A settled slot keeps cancellation and any recovery write indivisible.
    fn recognition_failure(&self, rec: &mut Recording, slot: &Slot, reason: String) -> Reply {
        let q = &rec.request;
        if q.meeting && reason == speech::EMPTY {
            // Background noise can exceed the local volume floor without containing words.
            return Ok(json!({"id": q.id, "text": "", "noSpeech": true}));
        }
        if q.test || q.retry || q.private_mode {
            return Err(reason);
        }
        if slot.target_changed {
            rec.forget_target();
        }
        let info = lock(&self.library)?.record(rec.metadata("", "", true), &rec.pcm);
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
            // Keep the actual failure, but never commit or archive unusable audio.
            return Err(rec
                .fault
                .take()
                .or_else(|| rec.stream.as_ref().and_then(Live::failure))
                .unwrap_or(sound));
        }
        lock(&self.slot)?.current(cancel)?;
        let session = cancel.session();
        let raw = match self.recognize(rec, cancel, &session) {
            Ok(text) => text,
            Err(reason) => {
                let slot = settle()?;
                return self.recognition_failure(rec, &slot, reason);
            }
        };
        let transcription_ms = timer.elapsed().as_millis();
        let q = &rec.request;
        let mut dictated = wording::replace(&raw, &rec.aliases);
        let finished = rec.finished_reply(&dictated);
        let polish = !finished && matches!(q.mode.as_str(), "prompt" | "corrected" | "standard");
        let mut profile = lock(&self.slot)?.style;
        let mut rewrite_ms = None;
        let mut warning = None;
        let mut rewrite = None;
        let private_content = sensitive(&raw) || (dictated != raw && sensitive(&dictated));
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
                    slot.dispatch(cancel, &mut rec.config)?;
                    if slot.target_changed {
                        dictated = raw.as_str().into();
                        rec.aliases.clear();
                    }
                }
                session
                    .rewrite(key, &rec.config, profile.unwrap_or(&q.mode), &dictated)
                    .map(Some)
            }) {
                Ok(None) => (),
                Ok(Some(processed)) => {
                    let mut terms = rec.config.keywords.clone();
                    if dictated != raw {
                        terms.extend(
                            rec.aliases
                                .iter()
                                .filter(|(_, term)| dictated.contains(term))
                                .map(|(_, term)| term.clone()),
                        );
                    }
                    warning = safety::review_reason(
                        &dictated,
                        &processed,
                        profile.unwrap_or(&q.mode),
                        &terms,
                    )
                    .map(str::to_owned);
                    if !processed.trim().is_empty() {
                        rewrite = Some(processed);
                    }
                }
                Err(e) => warning = Some(format!("Nur die Transkription liegt vor. {e}")),
            }
            rewrite_ms = Some(started.elapsed().as_millis());
        }
        let slot = settle()?;
        // If the app changed during the model call, reflow locally for the new destination.
        // In particular never carry prose rewritten for a chat into a shell.
        let profile_changed = profile != slot.style;
        if profile_changed {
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
        let drop_scoped =
            slot.target_changed && (dictated != raw || (slot.scoped_sent && rewrite.is_some()));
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
                let failure = format!("Das Diktat konnte nicht lokal gespeichert werden. {e}");
                warning = Some(match warning {
                    Some(review) => format!("{review} {failure}"),
                    None => failure,
                });
                Value::Null
            }
        };
        Ok(json!({
            "id": q.id,
            "rawText": raw,
            "text": text,
            "model": q.model,
            "textModel": if rewrite_ms.is_some() { q.text_model.as_str() } else { "" },
            "mode": q.mode,
            "durationMs": rec.duration(),
            "latencyMs": timer.elapsed().as_millis() as u64,
            "transcriptionMs": transcription_ms,
            "rewriteMs": rewrite_ms,
            "finishedReply": finished,
            "locallyFormatted": styled != original && text == styled.as_ref(),
            "dictionaryApplied": dictated != raw && !slot.target_changed && slot.style != Some("terminal"),
            "liveDelay": q.live.then(|| q.live_delay.as_deref().unwrap_or("medium")),
            "warning": warning,
            "needsReview": needs_review,
            "sensitive": private_content || (text != dictated && sensitive(text)),
            "usedOriginal": used_original,
            "rewriteWarning": rewrite_warning,
            "saved": saved,
            "projectId": q.project_id,
        }))
    }

    pub fn call(&self, op: &str, data: Value) -> Reply {
        match op {
            "checkUpdate" => crate::update::check(&data).map_err(Into::into),
            "cachedUpdate" => crate::update::cached().map_err(Into::into),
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
            "finish" => self.finish(field(&data, "id")?),
            "cancel" => Ok(json!(lock(&self.slot)?.stop(field(&data, "id")?))),
            "setSettings" | "deleteProject" => {
                let slot = lock(&self.slot)?;
                if slot.active.is_some() {
                    let message = if op == "deleteProject" {
                        "Beende das Diktat vor dem Löschen eines Projekts."
                    } else {
                        "Beende das Diktat vor dem Ändern der Speichereinstellungen."
                    };
                    return Err(message.into());
                }
                lock(&self.library)?.call(op, data)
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
            "localLanguages" => Ok(json!(speech::local_language_codes().collect::<Vec<_>>())),
            "batchModels" => Ok(json!(speech::BATCH_MODELS)),
            "textModels" => Ok(json!(speech::TEXT_MODELS)),
            "chatModels" => Ok(json!(speech::CHAT_MODELS)),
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
