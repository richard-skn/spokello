//! Desktop integration only. No user bindings are edited, no key events are synthesized.
mod autostart;
mod editable;
mod hypr;
mod portal;

use crate::Result;
use std::{env, sync::Mutex};

pub use autostart::{autostart_enabled, set_autostart};
pub use editable::{Editor, editor_at_stop, insert};
mod shared;
pub(crate) use shared::KeyEdge;
use shared::{Binding, parse_bindings};
pub use shared::{Shortcut, Target, UNCERTAIN, on_shortcut, profile};
pub fn validate(shortcuts: &[Shortcut]) -> crate::Result<()> {
    shared::parse_bindings(shortcuts).map(|_| ())
}

pub fn hyprland() -> bool {
    env::var_os("HYPRLAND_INSTANCE_SIGNATURE").is_some()
        || ["XDG_CURRENT_DESKTOP", "XDG_SESSION_DESKTOP"]
            .iter()
            .filter_map(|k| env::var(k).ok())
            .any(|value| value.split(':').any(|s| s.eq_ignore_ascii_case("Hyprland")))
}

/// Read an app identifier only, never a title, conversation or text from the editor.
pub fn target() -> Option<Target> {
    if hyprland() {
        hypr::focus()
    } else {
        editable::active_app()
    }
}

/// Run on a worker. A non-Hyprland desktop may ask the user to approve a shortcut.
pub fn apply_shortcuts(shortcuts: &[Shortcut]) -> Result<()> {
    static BUSY: Mutex<()> = Mutex::new(());
    let _guard = BUSY
        .try_lock()
        .map_err(|_| "Tastenkürzel werden gerade eingerichtet.")?;
    let keys = parse_bindings(shortcuts)?;
    if hyprland() {
        hypr::install(&keys)
    } else {
        portal::install(&keys)
    }
}

/// Finish Hyprland cleanup before replying to a remote --quit.
pub fn shutdown() {
    if hyprland() {
        hypr::shutdown();
    }
}
