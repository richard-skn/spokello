use super::*;
use gtk::gdk::{Key, ModifierType};

fn clean(mods: ModifierType) -> ModifierType {
    mods & (ModifierType::SHIFT_MASK
        | ModifierType::CONTROL_MASK
        | ModifierType::ALT_MASK
        | ModifierType::SUPER_MASK)
}

impl App {
    pub(super) fn register_bindings(&self) {
        if self.0.terminating.get() || self.0.registering.replace(true) {
            return;
        }
        let requested = self.prefs().bindings();
        let before = requested.clone();
        let app = self.clone();
        work(
            move || desktop::apply_shortcuts(&requested),
            move |result| {
                app.0.registering.set(false);
                if app.0.terminating.get() {
                    return;
                }
                if before != app.prefs().bindings() {
                    app.register_bindings();
                    return;
                }
                app.0.key_active.set(result.is_ok() && !before.is_empty());
                app.0.key_error.replace(result.err().unwrap_or_default());
                if matches!(
                    app.0.page.get(),
                    Page::Shortcuts | Page::Permissions | Page::Home
                ) && !app.busy()
                {
                    app.refresh()
                }
                app.refresh_status()
            },
        )
    }
    pub(super) fn change_keys(&self, edit: impl FnOnce(&mut Prefs)) {
        let mut p = self.prefs();
        edit(&mut p);
        let mut active = p.clone();
        active.shortcuts = true;
        if let Err(e) = desktop::validate(&active.bindings()) {
            self.notice(&e);
            return;
        }
        if self.save(|old| *old = p) {
            if !self.prefs().setup {
                self.register_bindings()
            }
            self.refresh()
        }
    }
    pub(super) fn key_press(&self, key: Key, mods: ModifierType) -> glib::Propagation {
        use glib::Propagation::*;
        if self.locked() {
            return Stop;
        }
        if key == Key::Escape {
            if self.0.bind_editor.take().is_some() {
                self.refresh();
                return Stop;
            }
            if self.0.audio.active() && !self.meeting_active() {
                self.cancel_capture();
                return Stop;
            }
        }
        let modifiers = clean(mods);
        if let Some(index) = self.0.bind_editor.get() {
            if matches!(
                key,
                Key::Shift_L
                    | Key::Shift_R
                    | Key::Control_L
                    | Key::Control_R
                    | Key::Alt_L
                    | Key::Alt_R
                    | Key::Super_L
                    | Key::Super_R
                    | Key::Meta_L
                    | Key::Meta_R
            ) {
                return Stop;
            }
            let accel = gtk::accelerator_name(key.to_lower(), modifiers).to_string();
            self.change_keys(|p| p.keys[index] = accel);
            return Stop;
        }
        if self.0.key_active.get() && !self.prefs().setup {
            return Proceed;
        }
        let p = self.prefs();
        for i in p.visible_keys() {
            if let Some((k, m)) = gtk::accelerator_parse(&p.keys[i])
                && k.to_lower() == key.to_lower()
                && modifiers == m
            {
                self.shortcut("--press", MODES[i].0);
                return Stop;
            }
        }
        Proceed
    }
    pub(super) fn key_release(&self, key: Key) {
        if self.0.key_active.get() && !self.prefs().setup {
            return;
        }
        let p = self.prefs();
        for i in p.visible_keys() {
            if let Some((k, _)) = gtk::accelerator_parse(&p.keys[i])
                && k.to_lower() == key.to_lower()
            {
                self.shortcut("--release", MODES[i].0)
            }
        }
    }
    fn gesture(&self, practice: bool, id: usize, event: &str, style: &str) -> String {
        self.call(
            if practice { "practice" } else { "gesture" },
            json!({"id":id,"event":event,"style":style,
            "ms":self.0.starting.elapsed().as_millis() as u64}),
        )
        .ok()
        .and_then(|v| v.as_str().map(String::from))
        .unwrap_or_default()
    }
    pub(super) fn reset_keys(&self) {
        self.gesture(false, 0, "reset", "hold");
        self.gesture(true, 0, "reset", "hold");
    }
    pub(super) fn shortcut(&self, action: &str, mode: &str) {
        if self.locked() || self.0.terminating.get() {
            return;
        }
        if action == "--cancel" {
            self.cancel_capture();
            return;
        }
        let Some(i) = MODES.iter().position(|(m, _)| *m == mode) else {
            return;
        };
        let p = self.prefs();
        let page = self.0.page.get();
        let practice = page == Page::Setup(0);
        let probe = page == Page::Setup(3);
        if matches!(page, Page::Setup(_)) && (!self.window().is_active() || (!practice && !probe)) {
            return;
        }
        if !p.visible_keys().contains(&i) || self.0.bind_editor.get().is_some() {
            return;
        }
        let style = if action == "--toggle" {
            "toggle"
        } else {
            &p.style
        };
        let event = match action {
            "--press" | "--toggle" => "down",
            "--release" => "up",
            "timeout" => "timeout",
            _ => return,
        };
        let command = self.gesture(practice, i, event, style);
        if action == "--toggle" {
            self.gesture(practice, i, "up", style);
        }
        match command.as_str() {
            "wait" => {
                let app = self.clone();
                let page = self.0.epoch.get();
                glib::timeout_add_local_once(Duration::from_millis(320), move || {
                    if !practice || app.0.epoch.get() == page {
                        app.shortcut("timeout", MODES[i].0)
                    }
                });
            }
            "start" | "finish" | "latched" if practice => {
                if let Some(status) = self.0.practice.borrow().as_ref() {
                    let done = command == "finish";
                    status.set_text(if done {
                        "Das Kürzel funktioniert."
                    } else {
                        "Erkannt. Das Mikrofon bleibt aus."
                    });
                    if let Some(group) = status.parent() {
                        if done {
                            group.remove_css_class("active")
                        } else {
                            group.add_css_class("active")
                        }
                    }
                }
            }
            "start" => self.begin_dictation(mode, probe, true),
            "finish" => self.finish_dictation(),
            _ => (),
        }
    }
}
