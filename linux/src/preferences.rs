use crate::{Engine, Result, desktop::Shortcut};
use serde::{Deserialize, Serialize};
use std::{
    fs,
    io::{Read, Write},
    path::{Path, PathBuf},
};
use whisperless_core::{BATCH_MODELS, LOCAL_MODELS, TEXT_MODELS};
pub const LIVE: &str = "gpt-live-transcribe";
pub const MODES: [(&str, &str); 5] = [
    ("standard", "Diktieren"),
    ("raw", "Originalgetreu"),
    ("corrected", "Intelligent korrigiert"),
    ("prompt", "KI-Prompt"),
    ("note", "Schnelle Notiz"),
];
#[derive(Serialize, Deserialize, Clone, Debug)]
#[serde(default, deny_unknown_fields)]
pub struct Prefs {
    pub setup: bool,
    pub model: String,
    pub text_model: String,
    pub correction: bool,
    pub share_text: bool,
    pub live_delay: String,
    pub input: String,
    pub languages: Vec<String>,
    pub theme: String,
    pub style: String,
    pub advanced: bool,
    pub note: bool,
    pub keys: [String; 5],
    pub shortcuts: bool,
    pub background: bool,
    pub insert: bool,
    pub overlay: bool,
    pub updates: bool,
    pub private_github: bool,
    pub detect_meetings: bool,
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
            languages: vec!["de".into(), "en".into()],
            theme: "system".into(),
            style: "hold".into(),
            advanced: false,
            note: false,
            keys: [2, 1, 2, 3, 4].map(|k| format!("<Control><Alt>{k}")),
            shortcuts: true,
            background: true,
            insert: true,
            overlay: true,
            updates: true,
            private_github: false,
            detect_meetings: false,
        }
    }
}
pub fn provider(id: &str) -> &'static str {
    match id.split_once('/').map(|(p, _)| p) {
        Some("local") => "Lokal",
        Some("elevenlabs") => "ElevenLabs",
        Some("groq") => "Groq",
        Some("mistral") => "Mistral",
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
    pub fn set_model(&mut self, model: &str) {
        if provider(&self.model) != provider(model) {
            self.share_text = false
        }
        self.model = model.into();
    }
    pub fn text(&self) -> String {
        if self.local() || !self.correction || (!self.openai() && !self.share_text) {
            String::new()
        } else {
            self.text_model.clone()
        }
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
        (BATCH_MODELS.contains(&self.model.as_str())
            || self.model == LIVE
            || LOCAL_MODELS.iter().any(|m| m.id == self.model))
            && TEXT_MODELS.contains(&self.text_model.as_str())
            && matches!(self.theme.as_str(), "system" | "dark" | "light")
            && matches!(self.style.as_str(), "hold" | "toggle" | "hybrid")
            && matches!(self.live_delay.as_str(), "low" | "medium" | "high")
            && self
                .keys
                .iter()
                .all(|k| !k.is_empty() && k.len() < 100 && !k.chars().any(char::is_control))
            && self.languages.len() <= 8
            && self
                .languages
                .iter()
                .all(|l| l.len() <= 8 && l.bytes().all(|b| b.is_ascii_lowercase() || b == b'-'))
            && self.input.len() < 1024
            && !self.input.chars().any(char::is_control)
    }
    fn load(dir: &Path) -> Result<Self> {
        let path = dir.join("desktop.json");
        let unsafe_file = "Die Einstellungen lassen sich nicht sicher öffnen. Die Datei desktop.json bleibt erhalten.";
        let meta = match path.symlink_metadata() {
            Ok(m) => m,
            Err(e) if e.kind() == std::io::ErrorKind::NotFound => return Ok(Self::default()),
            Err(_) => return Err(unsafe_file.into()),
        };
        if !meta.is_file() || meta.len() > 32768 {
            return Err(unsafe_file.into());
        }
        let mut data = Vec::new();
        fs::File::open(path)
            .and_then(|f| f.take(32769).read_to_end(&mut data))
            .map_err(|_| unsafe_file)?;
        serde_json::from_slice::<Self>(&data)
            .ok()
            .filter(Self::valid)
            .ok_or_else(|| unsafe_file.into())
    }
    pub fn save(&self, dir: &Path) -> Result<()> {
        let error = "Die Einstellungen konnten nicht gespeichert werden.";
        if !self.valid() {
            return Err("Prüfe Modell, Sprache und Tastenkürzel.".into());
        }
        let bytes = serde_json::to_vec(self).map_err(|_| error)?;
        let temp = dir.join(format!(".settings-{}.tmp", gtk::glib::uuid_string_random()));
        let mut file = fs::File::create_new(&temp).map_err(|_| error)?;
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
        std::env::var_os("LOCALAPPDATA").ok_or("Das lokale Benutzerverzeichnis fehlt.")?,
    )
    .join("Whisperless");
    if !dir.is_absolute() || dir.is_symlink() {
        return Err("Das Datenverzeichnis ist nicht sicher.".into());
    }
    let path = dir.join("library.sqlite3");
    #[cfg(target_os = "linux")]
    let engine = crate::storage::open_library(&path, false)?;
    #[cfg(windows)]
    let engine = Engine::open(&path)?;
    let prefs = Prefs::load(&dir)?;
    Ok((engine, dir, prefs))
}
