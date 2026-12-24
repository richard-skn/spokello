//! An allowlist of public descriptions. Never append a server message,
//! request object, a local identifier or a log file to the report.
use reqwest::Url;
use serde_json::{Value, json};
use std::sync::Mutex;

const NEW_ISSUE: &str = "https://github.com/richard-skn/spokello/issues/new";
type Entry = (&'static str, &'static str, &'static str);
const CATALOG: &[Entry] = &[
    (
        "SP-MIC-01",
        "microphone.start",
        "Microphone could not start",
    ),
    (
        "SP-MIC-02",
        "microphone.capture",
        "Audio stream interrupted",
    ),
    (
        "SP-MIC-03",
        "microphone.permission",
        "Microphone permission unavailable",
    ),
    ("SP-MIC-04", "microphone.duration", "Recording too short"),
    (
        "SP-MIC-05",
        "microphone.signal",
        "No usable microphone signal",
    ),
    (
        "SP-LIVE-01",
        "realtime.connect",
        "Realtime connection failed",
    ),
    (
        "SP-LIVE-02",
        "realtime.stream",
        "Connection lost during audio transfer",
    ),
    (
        "SP-LIVE-03",
        "realtime.finish",
        "Connection lost during finalization",
    ),
    (
        "SP-LIVE-04",
        "realtime.confirm",
        "Live completion not confirmed in time",
    ),
    (
        "SP-LIVE-05",
        "realtime.protocol",
        "Invalid or ambiguous transcription event",
    ),
    (
        "SP-LIVE-06",
        "realtime.provider",
        "Temporary realtime service error",
    ),
    (
        "SP-LIVE-07",
        "realtime.session",
        "Realtime session unavailable",
    ),
    (
        "SP-LIVE-08",
        "realtime.recover",
        "Recovery could not complete",
    ),
    (
        "SP-LIVE-09",
        "realtime.start_timeout",
        "Live connection timed out before audio",
    ),
    (
        "SP-KEY-01",
        "provider.credentials",
        "API credentials or permission error",
    ),
    (
        "SP-KEY-02",
        "provider.keychain",
        "Keychain interaction pending",
    ),
    ("SP-KEY-03", "provider.expired", "API key expired"),
    (
        "SP-KEY-04",
        "provider.permissions",
        "Insufficient API key permissions",
    ),
    ("SP-KEY-05", "provider.busy", "Credential check in progress"),
    ("SP-API-01", "provider.limit", "Request limit reached"),
    ("SP-API-02", "provider.quota", "Provider quota exhausted"),
    (
        "SP-API-03",
        "provider.model",
        "Model unavailable or mismatch",
    ),
    ("SP-API-04", "provider.request", "Request rejected"),
    (
        "SP-API-05",
        "provider.transport",
        "Connection failed or timed out",
    ),
    ("SP-API-06", "provider.service", "Temporary provider outage"),
    (
        "SP-STT-01",
        "recognition.result",
        "Transcript has no speech",
    ),
    ("SP-STT-02", "recognition.file", "File transcription failed"),
    (
        "SP-STT-04",
        "recognition.language",
        "Invalid or unsupported language hint",
    ),
    ("SP-STT-03", "recognition.local", "Local recognition failed"),
    ("SP-TEXT-01", "text.processing", "Text processing failed"),
    ("SP-PASTE-01", "handoff.target", "Target not verified"),
    ("SP-PASTE-02", "handoff.confirm", "Insertion not confirmed"),
    (
        "SP-PASTE-03",
        "handoff.permission",
        "Insertion access missing for target app",
    ),
    ("SP-STORE-01", "library.write", "Local storage error"),
    ("SP-MEET-01", "meeting.capture", "Meeting capture failed"),
    ("SP-CAL-01", "calendar.export", "Calendar export failed"),
    (
        "SP-SHORTCUT-01",
        "shortcut.setup",
        "Unable to register shortcut",
    ),
    ("SP-APP-01", "desktop", "Desktop operation failed"),
];

// Keep one local owner so late cleanup cannot erase another job's report.
// Only the compiled entry is ever read by the report builder.
struct Last {
    entry: &'static Entry,
    job: Option<String>,
}

#[derive(Default)]
pub struct Diagnostics(Mutex<Option<Last>>);

impl Diagnostics {
    /// A historical failure has a code, never the response or error string.
    /// Give all desktops the same localizable explanation without changing the DB.
    pub fn history_message(code: &str) -> Option<&'static str> {
        use spokello_speech::{self as speech, Live};
        Some(match code {
            "SP-MIC-02" => "Das Mikrofon hat unvollständige Audiodaten geliefert.",
            "SP-LIVE-07" => "Die Live-Verbindung war nicht bereit.",
            "SP-LIVE-08" => "Die vorübergehende Aufnahme ist nicht mehr verfügbar.",
            "SP-KEY-02" => speech::KEY_WAIT,
            "SP-KEY-03" => speech::EXPIRED_KEY,
            "SP-KEY-04" => speech::KEY_PERMISSIONS,
            "SP-STT-04" => speech::LANGUAGE,
            "SP-KEY-01" => "Prüfe den API-Schlüssel und seine Zugriffsrechte.",
            "SP-API-01" => "Der Anbieter begrenzt gerade die Anfragen. Bitte kurz warten.",
            "SP-API-02" => "Das Kontingent beim Anbieter ist ausgeschöpft.",
            "SP-API-03" => "Modell nicht verfügbar. Prüfe den Zugriff.",
            "SP-API-04" => "Anfrage abgelehnt. Prüfe Modell und Sprache.",
            "SP-API-05" => speech::NETWORK,
            "SP-API-06" => "Der Dienst ist vorübergehend nicht verfügbar.",
            "SP-STT-01" => speech::EMPTY,
            "SP-STT-02" => "Die Spracherkennung der Aufnahme ist fehlgeschlagen.",
            "SP-STT-03" => {
                "Die lokale Spracherkennung ist fehlgeschlagen. Prüfe das Whisper-Modell."
            }
            _ => return Live::failure_message(code),
        })
    }

    pub fn clear(&self) {
        *self.0.lock().unwrap_or_else(|e| e.into_inner()) = None;
    }
    pub fn clear_job(&self, job: &str) {
        let mut last = self.0.lock().unwrap_or_else(|e| e.into_inner());
        if last.as_ref().and_then(|v| v.job.as_deref()) == Some(job) {
            *last = None;
        }
    }
    pub fn set(&self, code: &str) -> Result<(), String> {
        self.set_for(code, None)
    }
    fn entry(code: &str) -> Result<&'static Entry, String> {
        CATALOG
            .iter()
            .find(|entry| entry.0 == code)
            .ok_or_else(|| "Die Anfrage ist unvollständig.".to_owned())
    }
    pub fn set_for(&self, code: &str, job: Option<&str>) -> Result<(), String> {
        let entry = Self::entry(code)?;
        *self.0.lock().unwrap_or_else(|e| e.into_inner()) = Some(Last {
            entry,
            job: job.map(str::to_owned),
        });
        Ok(())
    }
    pub fn job_code(&self, job: &str) -> Option<&'static str> {
        let last = self.0.lock().unwrap_or_else(|e| e.into_inner());
        last.as_ref()
            .filter(|v| v.job.as_deref() == Some(job))
            .map(|v| v.entry.0)
    }

    pub fn local_label(code: &str) -> String {
        let &(code, stage, _) = Self::entry(code).unwrap_or(&("SP-APP-01", "desktop", ""));
        format!("{code} {stage} v{}", crate::display_version())
    }
    pub fn report(&self) -> Value {
        let entry = self
            .0
            .lock()
            .unwrap_or_else(|e| e.into_inner())
            .as_ref()
            .map(|v| v.entry);
        entry.map_or(Value::Null, |entry| Self::build(entry, false))
    }

    /// History stores the failure code only. Its preview must not replace a live job's report.
    pub fn history_report(code: &str) -> Result<Value, String> {
        Ok(Self::build(Self::entry(code)?, true))
    }

    fn build(&(code, stage, summary): &Entry, history: bool) -> Value {
        let platform = match std::env::consts::OS {
            "macos" => "macOS",
            "windows" => "Windows",
            "linux" => "Linux",
            _ => "Other",
        };
        let version = crate::display_version();
        let title = format!("[{code}] {summary}");
        let (source, origin) = if history {
            ("history ", "reporting ")
        } else {
            ("", "")
        };
        let body = format!(
            "Spokello {source}diagnostic v1\ncode = {code}\nstage = {stage}\nstatus = {summary}\n{origin}app = {version}\n{origin}platform = {platform}"
        );
        let mut url = Url::parse(NEW_ISSUE).expect("constant GitHub issue URL");
        url.query_pairs_mut()
            .append_pair("title", &title)
            .append_pair("body", &body);
        json!({"code":code,"stage":stage,"title":title,"body":body,"url":url.as_str()})
    }
}
