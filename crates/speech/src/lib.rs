//! Speech and text requests for the Whisperless background worker.
//! The only production destinations are OpenAI HTTPS and WSS endpoints.
#![forbid(unsafe_code)]

mod http;
mod live;

pub use http::{Session, check_key, rewrite, transcribe};
pub use live::Live;

use reqwest::header::HeaderValue;
use std::time::Duration;
use tokio::sync::watch;
use zeroize::Zeroizing;

const RATE: usize = 24_000;
const MAX_SAMPLES: usize = RATE * 60 * 8;
const MAX_RESPONSE: usize = 1024 * 1024;
const CONNECT_TIMEOUT: Duration = Duration::from_secs(15);
const TIMEOUT: &str = "OpenAI hat nicht rechtzeitig geantwortet. Bitte die Verbindung prüfen.";
const NETWORK: &str = "Die Verbindung zu OpenAI ist fehlgeschlagen. Bitte das Netzwerk prüfen.";
const INVALID: &str = "OpenAI hat keine gültige Antwort geliefert.";
const MODEL: &str = "Das ausgewählte Modell ist nicht verfügbar oder für dieses Projekt gesperrt.";
const WRONG_MODEL: &str =
    "OpenAI hat ein anderes Modell bestätigt. Bitte die Modellauswahl prüfen.";
const EMPTY: &str = "Keine Sprache erkannt. Bitte das Mikrofon prüfen und erneut diktieren.";
const TOO_LONG: &str = "Ein Diktat darf höchstens acht Minuten dauern.";
const CANCELLED: &str = "Das Diktat wurde abgebrochen.";

/// A one-way signal shared by one recording and all its network steps.
/// Dropping the selected future also closes any outstanding socket.
#[derive(Clone)]
pub struct Cancellation(watch::Sender<bool>);

impl Default for Cancellation {
    fn default() -> Self {
        Self(watch::Sender::new(false))
    }
}

impl Cancellation {
    pub fn cancel(&self) {
        self.0.send_replace(true);
    }

    /// A delayed callback must belong to the same attempt, even after an ID is reused.
    pub fn same_job(&self, other: &Self) -> bool {
        self.0.same_channel(&other.0)
    }

    fn check(&self) -> Result<(), String> {
        if *self.0.borrow() {
            Err(CANCELLED.into())
        } else {
            Ok(())
        }
    }

    async fn run<T>(&self, work: impl Future<Output = Result<T, String>>) -> Result<T, String> {
        let mut signal = self.0.subscribe();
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
    fn hints(&self) -> Result<Hints, String> {
        let mut languages = Vec::new();
        for value in &self.languages {
            let code = value.trim().to_ascii_lowercase();
            if code.is_empty() || code == "auto" {
                continue;
            }
            if !matches!(code.as_str(), "zh-cn" | "zh-hk" | "zh-tw")
                && !((2..=3).contains(&code.len()) && code.bytes().all(|b| b.is_ascii_lowercase()))
            {
                return Err("Bitte Sprachkürzel wie de oder en wählen.".into());
            }
            if !languages.contains(&code) {
                languages.push(code);
            }
        }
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
    let key = key.trim();
    if key.is_empty() || key.len() > 1024 || !key.bytes().all(|b| b.is_ascii_graphic()) {
        return Err("Bitte einen gültigen OpenAI-API-Schlüssel eingeben.".into());
    }
    let bearer = Zeroizing::new(format!("Bearer {key}"));
    let mut value = HeaderValue::from_str(&bearer).map_err(|_| INVALID)?;
    value.set_sensitive(true);
    Ok(value)
}

fn validate_model(id: &str) -> Result<(), String> {
    if id.len() > 200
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

fn api_error(status: u16, code: Option<&str>) -> String {
    match (status, code) {
        (401, _) | (_, Some("invalid_api_key")) => "OpenAI hat den API-Schlüssel abgelehnt.",
        (403, _) => "Keine Berechtigung für diesen OpenAI-Zugriff. Bitte die Projekt- und Schlüsselrechte prüfen.",
        (404, _) | (_, Some("model_not_found")) => MODEL,
        (408 | 504, _) => TIMEOUT,
        (413, _) => "Die Aufnahme ist für das gewählte Modell zu groß.",
        (_, Some("insufficient_quota" | "billing_hard_limit_reached")) => "Das OpenAI-Kontingent ist ausgeschöpft. Bitte die Abrechnung prüfen.",
        (429, _) | (_, Some("rate_limit_exceeded")) => "OpenAI begrenzt gerade die Anfragen. Bitte kurz warten.",
        (500..=599, _) => "OpenAI ist vorübergehend nicht verfügbar.",
        (400 | 422, _) => "OpenAI hat die Anfrage abgelehnt. Bitte Modell, Sprachen und Fachbegriffe prüfen.",
        _ => INVALID,
    }.to_owned()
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
