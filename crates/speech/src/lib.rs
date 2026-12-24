//! Speech and text requests for the Spokello background worker.
//! Destinations are fixed per provider. Streaming uses the OpenAI live adapter.
#![forbid(unsafe_code)]

mod http;
mod live;
mod local;
mod providers;

pub use http::{Session, check_key, rewrite, transcribe};
pub use live::Live;
pub use local::{PreparedLocal, local_language_codes, local_runtime_available, transcribe_local};

use providers::Provider;
use reqwest::header::HeaderValue;
use std::{
    fmt::Write,
    sync::{Arc, Mutex},
    time::{Duration, Instant},
};
use tokio::sync::watch;
use zeroize::Zeroizing;

const RATE: usize = 24_000;
const MAX_SAMPLES: usize = RATE * 60 * 8;
const MAX_RESPONSE: usize = 1024 * 1024;
// The file-mode model lookup is a single HTTP read. Live has a separate handshake.
const START_TIMEOUT: Duration = Duration::from_millis(2500);
const CONNECT_TIMEOUT: Duration = Duration::from_secs(15);
const TIMEOUT: &str = "Antwort zu spät. Prüfe deine Verbindung.";
pub const NETWORK: &str = "Keine Verbindung zum Anbieter. Prüfe dein Netz.";
const INVALID: &str = "Der Anbieter hat keine gültige Antwort geliefert.";
const MODEL: &str = "Modell nicht verfügbar. Prüfe den Zugriff.";
const WRONG_MODEL: &str = "Falsches Modell bestätigt. Prüfe deine Auswahl.";
/// Valid recognition with no words. Other failures must remain retryable for meetings.
pub const EMPTY: &str = "Keine Sprache erkannt. Prüfe dein Mikrofon.";
const TOO_LONG: &str = "Ein Diktat darf höchstens acht Minuten dauern.";
const CANCELLED: &str = "Das Diktat wurde abgebrochen.";

/// Built-in file models. This is also the complete allowlist for non-OpenAI IDs.
pub const BATCH_MODELS: &[&str] = &[
    "gpt-transcribe",
    "gpt-4o-mini-transcribe",
    "gpt-4o-transcribe",
    "whisper-1",
    "groq/whisper-large-v3-turbo",
    "groq/whisper-large-v3",
    "mistral/voxtral-mini-transcribe-3",
    "mistral/voxtral-small-transcribe-3",
    "deepgram/nova-3",
    "elevenlabs/scribe_v3",
    "elevenlabs/scribe_v2",
    "xai/grok-voice-transcribe-2.0",
];

pub const TEXT_MODELS: &[&str] = &["gpt-6-luna", "gpt-6.2-sol", "gpt-6.3-astra"];

const CLAUDE: &str = "anthropic/claude-haiku-5-5";

/// Chat IDs are separate from the speech allowlist. These can never select an audio endpoint.
pub const CHAT_MODELS: &[&str] = &[
    "groq/openai/gpt-oss-20b",
    "groq/openai/gpt-oss-120b",
    "mistral/mistral-small-2603",
    CLAUDE,
];

/// Only select a provider's existing key slot after validating the full text model ID.
pub fn text_credential_model(id: &str) -> Result<&'static str, String> {
    if id == CLAUDE {
        return Ok(CLAUDE);
    }
    if CHAT_MODELS.contains(&id) {
        let provider = id.split_once('/').ok_or(MODEL)?.0;
        return BATCH_MODELS
            .iter()
            .copied()
            .find(|model| model.split_once('/').is_some_and(|(p, _)| p == provider))
            .ok_or_else(|| MODEL.into());
    }
    check_openai_choice(id, true)?;
    Ok("gpt-transcribe")
}

/// A model list lookup alone cannot distinguish speech from text capabilities.
/// Reject known mismatches locally while allowing new dated/personal OpenAI IDs.
pub fn check_openai_choice(id: &str, text: bool) -> Result<(), String> {
    validate_model(id)?;
    // A fine-tune ID declares the base model immediately after the ft: prefix.
    let base = id
        .strip_prefix("ft:")
        .and_then(|tail| tail.split(':').next())
        .unwrap_or(id);
    if base.starts_with("claude-") {
        return Err(MODEL.into());
    }
    if base.starts_with("gpt-live-transcribe") {
        return Err("Das Live-Modell ist nur für die Live-Erkennung verfügbar.".into());
    }
    if base.starts_with("gpt-4o-transcribe-diarize") {
        return Err(
            "Dieses Modell benötigt eine gesonderte Sprecherzuordnung. Wähle gpt-transcribe."
                .into(),
        );
    }
    for &model in BATCH_MODELS {
        if let Some((_, wire)) = model.split_once('/') {
            if matches_model(base, wire) {
                return Err("Dieses Sprachmodell gehört zu einem anderen Anbieter.".into());
            }
        } else if text && matches_model(base, model) {
            return Err("Bitte ein Textmodell für die Korrektur wählen.".into());
        }
    }
    if !text
        && (TEXT_MODELS.iter().any(|name| matches_model(base, name))
            || (base.starts_with("gpt-") && !base.contains("transcribe"))
            || base.starts_with("text-embedding-"))
    {
        return Err("Bitte ein Sprachmodell für die Erkennung wählen.".into());
    }
    Ok(())
}

/// Resolve the keychain slot before loading a credential. Never fall back across providers.
pub fn credential_provider(model: &str) -> Result<&'static str, String> {
    if model == CLAUDE {
        return Ok("anthropic");
    }
    provider_for_model(model)
}

/// Audio models remain a separate allowlist even for text-only providers.
pub fn provider_for_model(model: &str) -> Result<&'static str, String> {
    if !model.contains('/') {
        validate_model(model)?;
        return Ok("openai");
    }
    BATCH_MODELS
        .iter()
        .find(|&&id| id == model)
        .and_then(|id| id.split_once('/'))
        .map(|(provider, _)| provider)
        .ok_or_else(|| "Unbekannter Anbieter oder ungültiges Sprachmodell.".into())
}

/// A one-way signal shared by one recording and all its network steps.
/// Dropping the selected future also closes any outstanding socket.
#[derive(Clone)]
pub struct Cancellation {
    signal: watch::Sender<bool>,
    started: Instant,
    steps: Arc<Mutex<String>>,
}

impl Default for Cancellation {
    fn default() -> Self {
        Self {
            signal: watch::Sender::new(false),
            started: Instant::now(),
            steps: Arc::default(),
        }
    }
}

impl Cancellation {
    pub fn cancel(&self) {
        self.signal.send_replace(true);
    }

    /// A delayed callback must belong to the same attempt, even after an ID is reused.
    pub fn same_job(&self, other: &Self) -> bool {
        self.signal.same_channel(&other.signal)
    }

    /// Local timing only. Never accept a URL, provider message, ID or user input.
    fn step(&self, name: &'static str, status: Option<u16>) {
        if let Ok(mut steps) = self.steps.lock()
            && steps.len() < 768
        {
            let _ = write!(steps, " +{}ms {name}", self.started.elapsed().as_millis());
            if let Some(status) = status {
                let _ = write!(steps, "={status}");
            }
        }
    }

    fn provider_error(&self, error: &serde_json::Value) {
        let category = match error["code"].as_str() {
            _ if language_error(error) => "language",
            Some("invalid_value") => "invalid_value",
            Some("unknown_parameter") => "unknown_parameter",
            Some("invalid_request_error") => "invalid_request",
            Some("input_audio_buffer_commit_empty") => "empty_buffer",
            Some("audio_unintelligible") => "unintelligible",
            Some("session_expired") => "session_expired",
            Some("invalid_api_key") => "invalid_api_key",
            Some("expired_secret_key" | "expired_api_key") => "expired_api_key",
            Some("missing_permissions" | "insufficient_permissions") => "insufficient_permissions",
            Some("insufficient_quota" | "billing_hard_limit_reached" | "quota_exceeded") => {
                "quota_exceeded"
            }
            Some("rate_limit_exceeded") => "rate_limit_exceeded",
            Some("model_not_found") => "model_not_found",
            Some("server_error" | "internal_server_error" | "service_unavailable") => {
                "server_error"
            }
            _ => "provider_error",
        };
        self.step(category, None);
        let param = match error["param"].as_str() {
            Some("model" | "session.audio.input.transcription.model") => "field.model",
            Some(param) if language_field(param) => "field.language",
            Some("session.audio.input.transcription.delay") => "field.delay",
            Some("session.audio.input.transcription.keywords") => "field.keywords",
            Some("session.audio.input.transcription.prompt") => "field.prompt",
            Some("session.audio.input.turn_detection") => "field.turn_detection",
            Some("session.audio.input.format" | "session.audio.input.format.rate") => {
                "field.format"
            }
            _ => return,
        };
        self.step(param, None);
    }

    pub fn network_steps(&self) -> String {
        self.steps.lock().map(|s| s.clone()).unwrap_or_default()
    }

    fn check(&self) -> Result<(), String> {
        if *self.signal.borrow() {
            Err(CANCELLED.into())
        } else {
            Ok(())
        }
    }

    async fn run<T>(&self, work: impl Future<Output = Result<T, String>>) -> Result<T, String> {
        let mut signal = self.signal.subscribe();
        self.check()?;
        tokio::select! {
            biased;
            _ = signal.changed() => Err(CANCELLED.into()),
            result = work => result,
        }
    }
}

/// The caller selects the relevant, permitted context for this one request.
#[derive(Clone)]
pub struct Config {
    pub model: String,
    pub text_model: String,
    pub live_delay: Option<String>,
    pub languages: Vec<String>,
    pub keywords: Vec<String>,
    pub context: String,
}

struct Hints {
    languages: Vec<String>,
    keywords: Vec<String>,
    context: String,
}

impl Config {
    pub fn language_codes(&self) -> Result<Vec<String>, String> {
        Self::normalize_languages(&self.languages)
    }

    pub fn normalize_languages(hints: &[String]) -> Result<Vec<String>, String> {
        let mut languages = Vec::new();
        for value in hints {
            let code = value.trim().to_ascii_lowercase();
            if code.is_empty() || code == "auto" {
                continue;
            }
            if !matches!(code.as_str(), "zh-cn" | "zh-hk" | "zh-tw")
                && !((2..=3).contains(&code.len()) && code.bytes().all(|b| b.is_ascii_lowercase()))
            {
                return Err(LANGUAGE.into());
            }
            if !languages.contains(&code) {
                if languages.len() == 64 {
                    return Err("Bitte höchstens 64 Sprachkürzel wählen.".into());
                }
                languages.push(code);
            }
        }
        Ok(languages)
    }

    fn hints(&self) -> Result<Hints, String> {
        let languages = self.language_codes()?;
        let mut keywords: Vec<String> = Vec::new();
        for word in self.keywords.iter().map(|s| s.trim()) {
            if !word.is_empty()
                && word.chars().count() <= 80
                && !word.contains(['<', '>'])
                && !word.chars().any(char::is_control)
                && !keywords.iter().any(|k| k == word)
            {
                keywords.push(word.to_owned());
                if keywords.len() == 64 {
                    break;
                }
            }
        }
        Ok(Hints {
            languages,
            keywords,
            context: self.context.trim().chars().take(1200).collect(),
        })
    }
}

fn auth(key: &str) -> Result<HeaderValue, String> {
    Provider::OpenAI.auth(key)
}

fn validate_model(id: &str) -> Result<(), String> {
    if id.len() > 200
        // A model ID becomes part of the GET path and may also appear in history.
        || id.split([':', '.']).any(|part| spokello_credentials::classify(part).is_some())
        || !id.as_bytes().first().is_some_and(u8::is_ascii_alphanumeric)
        || !id
            .bytes()
            .all(|b| b.is_ascii_alphanumeric() || b"_.-:".contains(&b))
    {
        return Err("Bitte eine gültige OpenAI-Modell-ID wählen.".into());
    }
    Ok(())
}

fn matches_model(actual: &str, requested: &str) -> bool {
    // A model alias can resolve to a dated snapshot.
    actual == requested
        || actual.strip_prefix(requested).is_some_and(|suffix| {
            suffix.len() == 11
                && suffix.bytes().enumerate().all(|(i, b)| {
                    if matches!(i, 0 | 5 | 8) {
                        b == b'-'
                    } else {
                        b.is_ascii_digit()
                    }
                })
        })
}

pub const EXPIRED_KEY: &str = "API-Schlüssel abgelaufen. Unter „Anbieter“ ersetzen.";
pub const KEY_PERMISSIONS: &str = "Zugriff verweigert. Prüfe die Rechte des API-Schlüssels.";
pub const LANGUAGE: &str = "Ungültige Sprache. Wähle „Automatisch“.";

fn language_error(error: &serde_json::Value) -> bool {
    matches!(
        error["code"].as_str(),
        Some("invalid_language" | "unsupported_language")
    ) || error["param"].as_str().is_some_and(language_field)
}

fn language_field(param: &str) -> bool {
    let field = param.rsplit('.').next().unwrap_or_default();
    matches!(field, "language" | "languages") || field.starts_with("languages[")
}

fn api_error(provider: Provider, status: u16, code: Option<&str>) -> String {
    let name = provider.label();
    match (status, code) {
        (_, Some("expired_secret_key" | "expired_api_key")) => EXPIRED_KEY.into(),
        (402, _)
        | (_, Some("insufficient_quota" | "billing_hard_limit_reached" | "quota_exceeded")) => {
            format!("Das Kontingent bei {name} ist ausgeschöpft. Bitte die Abrechnung prüfen.")
        }
        (_, Some("missing_permissions" | "insufficient_permissions")) => KEY_PERMISSIONS.into(),
        (_, Some("workspace_not_found")) => {
            format!("Prüfe den Arbeitsbereich und den Schlüssel bei {name}.")
        }
        (401, _) | (_, Some("invalid_api_key")) => {
            format!("{name} hat den API-Schlüssel abgelehnt.")
        }
        (403, _) => format!("Keine Berechtigung bei {name}. Prüfe die Zugriffsrechte."),
        (404, _) | (_, Some("model_not_found")) => MODEL.into(),
        (408 | 504, _) => TIMEOUT.into(),
        (413, _) => "Die Aufnahme ist für das gewählte Modell zu groß.".into(),
        (429, _) | (_, Some("rate_limit_exceeded")) => {
            format!("{name} begrenzt gerade die Anfragen. Bitte kurz warten.")
        }
        (500..=599, _) => format!("{name} ist vorübergehend nicht verfügbar."),
        (400 | 422, _) => "Anfrage abgelehnt. Prüfe Modell und Sprache.".into(),
        _ => INVALID.into(),
    }
}

pub const KEY_WAIT: &str = "Der Schlüsselbund wartet. Prüfe die Freigabe.";

/// Only map messages created here. Unknown inputs never become part of a report.
pub fn failure_code(reason: &str) -> Option<&'static str> {
    if let Some(code) = Live::failure_code(reason) {
        return Some(code);
    }
    match reason {
        "Das Mikrofon hat unvollständige Audiodaten geliefert." => Some("SP-MIC-02"),
        EMPTY => Some("SP-STT-01"),
        KEY_WAIT => Some("SP-KEY-02"),
        EXPIRED_KEY => Some("SP-KEY-03"),
        KEY_PERMISSIONS => Some("SP-KEY-04"),
        LANGUAGE | "Bitte höchstens 64 Sprachkürzel wählen." => Some("SP-STT-04"),
        NETWORK | TIMEOUT => Some("SP-API-05"),
        WRONG_MODEL | MODEL => Some("SP-API-03"),
        _ if reason.ends_with("begrenzt gerade die Anfragen. Bitte kurz warten.") => {
            Some("SP-API-01")
        }
        _ if reason.starts_with("Das Kontingent bei ") => Some("SP-API-02"),
        "Anfrage abgelehnt. Prüfe Modell und Sprache." => Some("SP-API-04"),
        _ if reason.ends_with("ist vorübergehend nicht verfügbar.") => Some("SP-API-06"),
        _ if reason.contains("Schlüssel") || reason.starts_with("Keine Berechtigung") => {
            Some("SP-KEY-01")
        }
        _ => None,
    }
}

fn runtime() -> Result<tokio::runtime::Runtime, String> {
    tokio::runtime::Builder::new_current_thread()
        .enable_all()
        .build()
        .map_err(|_| NETWORK.into())
}

fn block_on<T>(future: impl Future<Output = Result<T, String>>) -> Result<T, String> {
    let runtime = runtime()?;
    let result = runtime.block_on(future);
    // Do not wait on a system DNS lookup if a timeout or cancellation won.
    runtime.shutdown_background();
    result
}

fn transcript(text: &str) -> Result<String, String> {
    let text = text.trim();
    if text.is_empty() {
        return Err(EMPTY.into());
    }
    if text.contains('\0') {
        return Err(INVALID.into());
    }
    Ok(text.to_owned())
}
