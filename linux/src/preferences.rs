use crate::{Engine, Result, desktop::Shortcut};
use serde::{Deserialize, Serialize};
use std::{
    fs,
    io::{Read, Write},
    path::{Path, PathBuf},
};
use whisperless_core::{BATCH_MODELS, CHAT_MODELS, LOCAL_MODELS, TEXT_MODELS};
pub const LIVE: &str = "gpt-live-transcribe";
pub const MODES: [(&str, &str); 5] = [
    ("standard", "Diktieren"),
    ("raw", "Originalgetreu"),
    ("corrected", "Intelligent korrigiert"),
    ("prompt", "KI-Prompt"),
    ("note", "Schnelle Notiz"),
];
// Before the language picker, the desktop always spoke German. Only an actual
// saved profile without this key inherits German. New profiles follow the OS.
fn legacy_language() -> String {
    "de".into()
}
fn is_legacy_language(code: &str) -> bool {
    code == "de"
}
#[derive(Serialize, Deserialize, Clone, Debug)]
#[serde(default, deny_unknown_fields)]
pub struct Prefs {
    pub setup: bool,
    pub model: String,
    pub text_model: String,
    pub correction: bool,
    pub share_text: bool,
    pub live_delay: String,
    #[serde(skip_serializing_if = "std::ops::Not::not")]
    pub disable_live_recovery: bool,
    pub input: String,
    pub languages: Vec<String>,
    #[serde(
        default = "legacy_language",
        skip_serializing_if = "is_legacy_language"
    )]
    pub ui_language: String,
    pub theme: String,
    pub style: String,
    pub advanced: bool,
    pub note: bool,
    pub keys: [String; 5],
    pub shortcuts: bool,
    pub background: bool,
    pub insert: bool,
    #[cfg(windows)]
    #[serde(skip_serializing_if = "std::ops::Not::not")]
    pub disable_initial_field: bool,
    pub overlay: bool,
    pub updates: bool,
    pub private_github: bool,
    pub detect_meetings: bool,
    #[serde(skip_serializing_if = "std::ops::Not::not")]
    pub identify_meeting_site: bool,
    pub copy_dictations: bool,
    pub note_settings: TaskSettings,
    pub meeting_settings: TaskSettings,
    pub analyze_meetings: bool,
    pub file_model: Option<String>,
}
impl Default for Prefs {
    fn default() -> Self {
        Self {
            setup: true,
            model: BATCH_MODELS[0].into(),
            text_model: TEXT_MODELS[0].into(),
            correction: true,
            share_text: false,
            input: String::new(),
            live_delay: "medium".into(),
            disable_live_recovery: false,
            languages: vec!["de".into(), "en".into()],
            ui_language: "system".into(),
            theme: "system".into(),
            style: "hold".into(),
            advanced: false,
            note: false,
            keys: [2, 1, 2, 3, 4].map(|k| format!("<Control><Alt>{k}")),
            shortcuts: true,
            background: true,
            insert: true,
            #[cfg(windows)]
            disable_initial_field: false,
            overlay: true,
            updates: true,
            private_github: false,
            detect_meetings: false,
            identify_meeting_site: false,
            copy_dictations: false,
            note_settings: TaskSettings::default(),
            meeting_settings: TaskSettings::default(),
            analyze_meetings: false,
            file_model: None,
        }
    }
}
#[derive(Default, Serialize, Deserialize, Clone, Debug, PartialEq, Eq)]
#[serde(default, deny_unknown_fields)]
pub struct TaskSettings {
    pub speech: Option<String>,
    pub text: Option<String>,
    pub languages: Option<Vec<String>>,
    pub delay: Option<String>,
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum Task {
    #[default]
    Dictation,
    Note,
    Meeting,
}

fn valid_speech(id: &str) -> bool {
    BATCH_MODELS.contains(&id) || LOCAL_MODELS.iter().any(|m| m.id == id)
}

fn valid_text(id: &str) -> bool {
    TEXT_MODELS.contains(&id) || CHAT_MODELS.contains(&id)
}

fn valid_languages(codes: &[String]) -> bool {
    codes.len() <= 8
        && codes.iter().all(|l| {
            !l.is_empty() && l.len() <= 8 && l.bytes().all(|b| b.is_ascii_lowercase() || b == b'-')
        })
}

impl TaskSettings {
    fn valid(&self, live: bool) -> bool {
        self.speech
            .as_deref()
            .is_none_or(|id| valid_speech(id) || (live && id == LIVE))
            && self
                .text
                .as_deref()
                .is_none_or(|id| id.is_empty() || valid_text(id))
            && self.languages.as_deref().is_none_or(valid_languages)
            && self
                .delay
                .as_deref()
                .is_none_or(|s| live && matches!(s, "low" | "medium" | "high"))
    }
}

pub fn provider(id: &str) -> &'static str {
    match id.split_once('/').map(|(p, _)| p) {
        Some("local") => "Lokal",
        Some("elevenlabs") => "ElevenLabs",
        Some("groq") => "Groq",
        Some("mistral") => "Mistral",
        Some("anthropic") => "Anthropic",
        Some("deepgram") => "Deepgram",
        Some("xai") => "xAI",
        _ => "OpenAI",
    }
}
pub fn model_title(name: &str) -> &str {
    LOCAL_MODELS
        .iter()
        .find(|x| x.id == name)
        .map(|x| x.name)
        .unwrap_or_else(|| name.split_once('/').map_or(name, |(_, m)| m))
}
impl Prefs {
    pub fn local(&self) -> bool {
        self.model.starts_with("local/")
    }
    pub fn openai(&self) -> bool {
        provider(&self.model) == "OpenAI"
    }
    pub fn multiple_languages(&self) -> bool {
        matches!(
            self.model.as_str(),
            LIVE | "gpt-transcribe" | "elevenlabs/scribe_v3" | "deepgram/nova-3"
        )
    }
    pub fn recognition_languages(&self) -> &[String] {
        if self.languages.len() > 1 && !self.multiple_languages() {
            &[]
        } else {
            &self.languages
        }
    }
    pub fn file_model(&self) -> &str {
        if self.model == LIVE {
            self.file_model.as_deref().unwrap_or(BATCH_MODELS[0])
        } else {
            &self.model
        }
    }
    pub fn set_model(&mut self, id: &str) {
        if self.model == id {
            return;
        }
        if provider(&self.model) != provider(id) {
            self.share_text = false;
            self.correction = false;
            self.text_model = TEXT_MODELS[0].into();
            if self.meeting_settings.speech.is_none() {
                self.analyze_meetings = false;
            }
        }
        if id == LIVE {
            self.file_model = (self.openai() && self.model != LIVE).then(|| self.model.clone());
        }
        self.model = id.into();
    }
    pub fn options(&self, task: Task) -> Option<&TaskSettings> {
        match task {
            Task::Dictation => None,
            Task::Note => Some(&self.note_settings),
            Task::Meeting => Some(&self.meeting_settings),
        }
    }
    fn options_mut(&mut self, task: Task) -> Option<&mut TaskSettings> {
        match task {
            Task::Dictation => None,
            Task::Note => Some(&mut self.note_settings),
            Task::Meeting => Some(&mut self.meeting_settings),
        }
    }
    pub fn assign_speech(&mut self, task: Task, id: Option<&str>) {
        if let Some(route) = self.options_mut(task) {
            if route.speech.as_deref() == id {
                return;
            }
            route.speech = id.map(String::from);
            route.delay = None;
            route.text = None;
            if task == Task::Meeting {
                self.analyze_meetings = false;
            }
        } else if let Some(id) = id {
            self.set_model(id)
        }
    }
    pub fn assign_text(&mut self, task: Task, id: &str) {
        if self.text_for(task) == id {
            return;
        }
        if let Some(route) = self.options_mut(task) {
            route.text = Some(id.into());
            if task == Task::Meeting {
                self.analyze_meetings = false;
            }
        } else {
            self.correction = !id.is_empty();
            self.share_text = !id.is_empty() && !self.openai();
            if !id.is_empty() {
                self.text_model = id.into();
            }
        }
    }
    pub fn assign_languages(&mut self, task: Task, languages: Option<Vec<String>>) {
        if let Some(route) = self.options_mut(task) {
            route.languages = languages
        } else {
            self.languages = languages.unwrap_or_default()
        }
    }
    pub fn assign_delay(&mut self, task: Task, delay: &str) {
        if let Some(route) = self.options_mut(task) {
            route.delay = Some(delay.into())
        } else {
            self.live_delay = delay.into()
        }
    }
    pub fn speech_for(&self, task: Task) -> &str {
        self.options(task)
            .and_then(|v| v.speech.as_deref())
            .unwrap_or_else(|| {
                if task == Task::Meeting {
                    self.file_model()
                } else {
                    &self.model
                }
            })
    }
    pub fn text_for(&self, task: Task) -> &str {
        if let Some(settings) = self.options(task) {
            if let Some(id) = &settings.text {
                return id;
            }
            return "";
        }
        if self.local() || !self.correction || (!self.openai() && !self.share_text) {
            ""
        } else {
            &self.text_model
        }
    }
    /// Snapshot at capture start. A manual summary never authorizes automatic correction.
    pub fn for_task(&self, task: Task) -> Self {
        let mut p = self.clone();
        if let Some(route) = self.options(task) {
            p.model = self.speech_for(task).into();
            if let Some(codes) = &route.languages {
                p.languages.clone_from(codes);
            }
            if let Some(delay) = &route.delay {
                p.live_delay.clone_from(delay);
            }
            p.correction = false;
            p.share_text = false;
        }
        p
    }
    pub fn visible_keys(&self) -> Vec<usize> {
        let mut indices = if self.advanced {
            vec![1, 2, 3]
        } else {
            vec![0]
        };
        if self.note {
            indices.push(4)
        }
        indices
    }
    pub fn bindings(&self) -> Vec<Shortcut> {
        if !self.shortcuts {
            return vec![];
        }
        self.visible_keys()
            .into_iter()
            .map(|i| Shortcut {
                mode: MODES[i].0.into(),
                accelerator: self.keys[i].clone(),
                toggle: self.style == "toggle",
            })
            .collect()
    }
    fn valid(&self) -> bool {
        (valid_speech(&self.model) || self.model == LIVE)
            && valid_text(&self.text_model)
            && self.note_settings.valid(true)
            && self.meeting_settings.valid(false)
            && (!self.analyze_meetings || !self.text_for(Task::Meeting).is_empty())
            && self
                .file_model
                .as_deref()
                .is_none_or(|id| BATCH_MODELS.contains(&id) && provider(id) == "OpenAI")
            && matches!(self.theme.as_str(), "system" | "dark" | "light")
            && crate::i18n::supported(&self.ui_language)
            && matches!(self.style.as_str(), "hold" | "toggle" | "hybrid")
            && matches!(self.live_delay.as_str(), "low" | "medium" | "high")
            && self
                .keys
                .iter()
                .all(|k| !k.is_empty() && k.len() < 100 && !k.chars().any(char::is_control))
            && valid_languages(&self.languages)
            && self.input.len() < 1024
            && !self.input.chars().any(char::is_control)
    }
    fn load(dir: &Path) -> Result<Self> {
        let path = dir.join("desktop.json");
        let unsafe_file = tr!(
            "Die Einstellungen lassen sich nicht sicher öffnen. Die Datei desktop.json bleibt erhalten."
        );
        let mut file = fs::OpenOptions::new();
        file.read(true);
        #[cfg(unix)]
        {
            use std::os::unix::fs::OpenOptionsExt;
            file.custom_flags(libc::O_NOFOLLOW | libc::O_NONBLOCK | libc::O_CLOEXEC);
        }
        #[cfg(windows)]
        {
            use std::os::windows::fs::OpenOptionsExt;
            file.custom_flags(0x0020_0000); // FILE_FLAG_OPEN_REPARSE_POINT
        }
        let file = match file.open(&path) {
            Ok(file) => file,
            Err(e) if e.kind() == std::io::ErrorKind::NotFound => return Ok(Self::default()),
            Err(_) => return Err(unsafe_file.into()),
        };
        let meta = file.metadata().map_err(|_| unsafe_file)?;
        if !meta.is_file() || meta.len() > 32768 {
            return Err(unsafe_file.into());
        }
        #[cfg(unix)]
        {
            use std::os::unix::fs::MetadataExt;
            if meta.nlink() != 1
                || meta.uid() != unsafe { libc::geteuid() }
                || meta.mode() & 0o022 != 0
            {
                return Err(unsafe_file.into());
            }
        }
        #[cfg(windows)]
        {
            use std::os::windows::fs::MetadataExt;
            if meta.file_attributes() & 0x0400 != 0 {
                return Err(unsafe_file.into());
            }
        }
        let mut data = Vec::new();
        file.take(32769)
            .read_to_end(&mut data)
            .map_err(|_| unsafe_file)?;
        if data.len() > 32768 {
            return Err(unsafe_file.into());
        }
        serde_json::from_slice::<Self>(&data)
            .ok()
            .filter(Self::valid)
            .ok_or_else(|| unsafe_file.into())
    }
    pub fn save(&self, dir: &Path) -> Result<()> {
        let error = tr!("Die Einstellungen konnten nicht gespeichert werden.");
        if !self.valid() {
            return Err(tr!("Prüfe Modell, Sprache und Tastenkürzel.").into());
        }
        let bytes = serde_json::to_vec(self).map_err(|_| error)?;
        let temp = dir.join(format!(".settings-{}.tmp", gtk::glib::uuid_string_random()));
        let mut file = fs::OpenOptions::new();
        file.create_new(true).write(true);
        #[cfg(unix)]
        {
            use std::os::unix::fs::OpenOptionsExt;
            file.mode(0o600);
        }
        let mut file = file.open(&temp).map_err(|_| error)?;
        let result = file
            .write_all(&bytes)
            .and_then(|_| file.sync_all())
            .and_then(|_| {
                drop(file);
                fs::rename(&temp, dir.join("desktop.json"))
            });
        if result.is_err() {
            let _ = fs::remove_file(temp);
        }
        result.map_err(|_| error.into())
    }
}

pub fn open() -> Result<(Engine, PathBuf, Prefs)> {
    #[cfg(target_os = "linux")]
    let dir = gtk::glib::user_data_dir().join("whisperless");
    #[cfg(windows)]
    let dir = PathBuf::from(
        std::env::var_os("LOCALAPPDATA").ok_or(tr!("Das lokale Benutzerverzeichnis fehlt."))?,
    )
    .join("Whisperless");
    if !dir.is_absolute() || dir.is_symlink() {
        return Err(tr!("Das Datenverzeichnis ist nicht sicher.").into());
    }
    let path = dir.join("library.sqlite3");
    #[cfg(target_os = "linux")]
    let engine = crate::storage::open_library(&path, false)?;
    #[cfg(windows)]
    let engine = Engine::open(&path)?;
    let prefs = Prefs::load(&dir)?;
    Ok((engine, dir, prefs))
}
