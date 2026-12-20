//! Common GTK shortcut and app identifiers. Platform adapters never forward raw commands.
use super::target;
use crate::Result;
use std::{cell::RefCell, time::Instant};

// A registered shortcut can wait in GTK's queue. Keep its original time
// and, on Windows, a cheap, non-textual focus snapshot from the key thread.
#[derive(Clone, Copy)]
pub(crate) struct KeyEdge {
    pub(crate) at: Instant,
    #[cfg(windows)]
    pub(crate) focus: super::Focus,
}
impl KeyEdge {
    pub(crate) fn capture() -> Self {
        Self {
            at: Instant::now(),
            #[cfg(windows)]
            focus: super::Focus::capture(),
        }
    }
}

type Action = Box<dyn Fn(&str, &str, KeyEdge)>;
thread_local! {
    static CALLBACK: RefCell<Option<Action>> = const {RefCell::new(None)};
}

pub fn on_shortcut(handler: impl Fn(&str, &str, KeyEdge) + 'static) {
    CALLBACK.with(|value| value.replace(Some(Box::new(handler))));
}

pub(super) fn dispatch(action: &str, mode: &str, edge: KeyEdge) {
    CALLBACK.with(|cb| {
        if let Some(f) = cb.borrow().as_ref() {
            f(action, mode, edge)
        }
    });
}
#[derive(Debug, Clone, Eq, PartialEq)]
pub struct Target {
    pub name: String,
    pub icon: String,
    pub(crate) pid: u32,
    window: String,
}

impl Target {
    pub(super) fn new(pid: u32, window: String, app_id: &str) -> Option<Self> {
        if pid <= 1
            || pid == std::process::id()
            || window.is_empty()
            || app_id.is_empty()
            || app_id.len() > 128
            || !app_id.as_bytes()[0].is_ascii_alphanumeric()
            || !app_id
                .bytes()
                .all(|b| b.is_ascii_alphanumeric() || b"._-".contains(&b))
        {
            return None;
        }
        let name = app_id
            .strip_suffix(".desktop")
            .unwrap_or(app_id)
            .rsplit('.')
            .next()?
            .trim();
        let lower = app_id.to_ascii_lowercase();
        if name.is_empty() || lower.contains("whisperless") || lower.contains("spokello") {
            return None;
        }
        Some(Self {
            name: name.to_string(),
            icon: app_id.to_string(),
            pid,
            window,
        })
    }

    pub(crate) fn assistant(&self) -> Option<&'static str> {
        match self.icon.to_ascii_lowercase().as_str() {
            "chatgpt" | "com.openai.chat" => Some("ChatGPT"),
            "codex" | "com.openai.codex" => Some("Codex"),
            "claude" | "com.anthropic.claudefordesktop" => Some("Claude"),
            _ => None,
        }
    }

    pub(super) fn profile(&self) -> &'static str {
        let id = self.icon.to_ascii_lowercase();
        let name = self.name.to_ascii_lowercase();
        if matches!(
            name.as_str(),
            "kitty"
                | "foot"
                | "footclient"
                | "alacritty"
                | "wezterm"
                | "wezterm-gui"
                | "konsole"
                | "terminal"
                | "xterm"
                | "ghostty"
                | "terminator"
                | "kgx"
                | "console"
                | "ptyxis"
                | "tilix"
                | "cmd"
                | "powershell"
                | "pwsh"
                | "conhost"
                | "mintty"
        ) || id.contains("terminal")
        {
            "terminal"
        } else if [
            "telegram",
            "signal",
            "whatsapp",
            "slack",
            "discord",
            "mattermost",
            "messenger",
        ]
        .iter()
        .any(|word| id.contains(word))
        {
            "message"
        } else if ["chatgpt", "claude", "codex", "cursor", "vscode", "zed"]
            .iter()
            .any(|word| id.contains(word))
            || name == "code"
        {
            "structured"
        } else {
            "standard"
        }
    }
}

pub const UNCERTAIN: &str = "Einfügen nicht bestätigt. Prüfe das Feld vor dem Kopieren.";

pub fn profile() -> (Option<Target>, &'static str) {
    let target = target();
    let style = target.as_ref().map_or("standard", Target::profile);
    (target, style)
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Shortcut {
    pub mode: String,
    pub accelerator: String,
    pub toggle: bool,
}

#[derive(Clone, Debug, Eq, PartialEq)]
pub(super) struct Binding {
    pub(super) mode: String,
    pub(super) toggle: bool,
    pub(super) key: String,
    pub(super) mask: u32,
}

const INVALID: &str =
    "Bitte wähle eine Funktionstaste oder eine Tastenkombination mit Strg, Alt oder Super.";

impl Binding {
    fn parse(shortcut: &Shortcut) -> Result<Self> {
        if !matches!(
            shortcut.mode.as_str(),
            "standard" | "raw" | "corrected" | "prompt" | "note" | "cancel"
        ) {
            return Err("Unbekannter Diktiermodus.".into());
        }
        let mut mask = 0;
        let mut key = shortcut.accelerator.as_str();
        while let Some(rest) = key.strip_prefix('<') {
            let (modifier, suffix) = rest.split_once('>').ok_or(INVALID)?;
            let flag = match modifier.to_ascii_lowercase().as_str() {
                "shift" => 1,
                "control" | "ctrl" | "primary" => 4,
                "alt" => 8,
                "super" | "meta" => 64,
                _ => return Err(INVALID.into()),
            };
            if mask & flag != 0 {
                return Err(INVALID.into());
            }
            mask |= flag;
            key = suffix;
        }
        // Never interpolate user-supplied command syntax into the compositor's Lua code.
        let function = key
            .strip_prefix('F')
            .and_then(|n| n.parse::<u8>().ok())
            .is_some_and(|n| (1..=24).contains(&n) && key == format!("F{n}"));
        let simple = key.len() == 1 && key.as_bytes()[0].is_ascii_alphanumeric();
        let named = matches!(
            key,
            "space"
                | "Return"
                | "Tab"
                | "Escape"
                | "BackSpace"
                | "Insert"
                | "Delete"
                | "Home"
                | "End"
                | "Page_Up"
                | "Page_Down"
                | "Up"
                | "Down"
                | "Left"
                | "Right"
                | "comma"
                | "period"
                | "minus"
                | "plus"
                | "slash"
                | "grave"
                | "semicolon"
                | "apostrophe"
                | "equal"
                | "bracketleft"
                | "bracketright"
                | "backslash"
                | "Pause"
                | "Menu"
        );
        if !function && (!(simple || named) || mask & (4 | 8 | 64) == 0) {
            return Err(INVALID.into());
        }
        Ok(Self {
            mode: shortcut.mode.clone(),
            toggle: shortcut.toggle || shortcut.mode == "cancel",
            key: if simple {
                key.to_ascii_lowercase()
            } else {
                key.to_string()
            },
            mask,
        })
    }

    pub(super) fn trigger(&self) -> String {
        let mut out = String::new();
        for (mod_mask, name) in [(4, "CTRL+"), (8, "ALT+"), (1, "SHIFT+"), (64, "LOGO+")] {
            if self.mask & mod_mask != 0 {
                out.push_str(name)
            }
        }
        out.push_str(&self.key);
        out
    }

    pub(super) fn action(&self, pressed: bool) -> Option<&'static str> {
        match (pressed, self.toggle, self.mode.as_str()) {
            (true, _, "cancel") => Some("--cancel"),
            (true, true, _) => Some("--toggle"),
            (true, false, _) => Some("--press"),
            (false, false, _) => Some("--release"),
            (false, true, _) => None,
        }
    }
}

pub(super) fn parse_bindings(shortcuts: &[Shortcut]) -> Result<Vec<Binding>> {
    let mut bindings = Vec::new();
    for shortcut in shortcuts {
        let key = Binding::parse(shortcut)?;
        if bindings
            .iter()
            .any(|b: &Binding| b.mode == key.mode || (b.mask == key.mask && b.key == key.key))
        {
            return Err("Ein Modus oder Kürzel wurde doppelt belegt.".into());
        }
        bindings.push(key);
    }
    Ok(bindings)
}
