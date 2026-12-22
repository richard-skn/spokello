//! Schedule outside the UI thread. A GUI receipt never authorizes unverified installation.
use super::*;

#[derive(Default)]
pub(super) struct Updater {
    running: Cell<bool>,
    status: RefCell<UpdateStatus>,
    ready: RefCell<Option<Value>>,
    installed: Cell<bool>,
    sidebar: glib::WeakRef<gtk::Box>,
    release: RefCell<Value>,
    #[cfg(target_os = "linux")]
    pub(super) restart: Cell<bool>,
}

// Keep update results usable when the interface language changes. Re-rendering
// a status must not trigger a network request, installation or second check.
#[derive(Default)]
enum UpdateStatus {
    #[default]
    Idle,
    Current,
    Invalid,
    Failed(String),
    Ready(String, Option<String>),
    #[cfg(target_os = "linux")]
    Installed(String),
}

impl UpdateStatus {
    fn text(&self) -> String {
        match self {
            Self::Idle => String::new(),
            Self::Current => tr!("Du bist auf dem neuesten Stand.").into(),
            Self::Invalid => tr!("Die Update-Antwort ist ungültig.").into(),
            Self::Failed(error) => i18n::error(error.clone()),
            Self::Ready(version, Some(issue)) => tr!(
                "{0} Gespeicherte Version {1} ist geprüft und bereit.",
                i18n::error(issue.clone()),
                version
            ),
            Self::Ready(version, None) => tr!("Version {0} ist geprüft und bereit.", version),
            #[cfg(target_os = "linux")]
            Self::Installed(version) => tr!("Spokello {0} ist bereit zum Neustart.", version),
        }
    }
}

fn prepared(receipt: &Value) -> bool {
    receipt["status"] == "ready"
        && receipt["build"]
            .as_u64()
            .is_some_and(|v| v > u64::from(BUILD))
        && receipt["path"]
            .as_str()
            .is_some_and(|s| std::path::Path::new(s).is_absolute())
        && receipt["version"].is_string()
        && receipt["sha256"].as_str().is_some_and(|v| v.len() == 64)
}
fn supported() -> bool {
    cfg!(windows) || std::path::Path::new("/usr/share/whisperless/package-format").is_file()
}
impl App {
    pub(super) fn schedule_updates(&self) {
        if !supported() {
            return;
        }
        // A login/background launch must not consume the one-time message.
        let app = self.clone();
        self.window().connect_map(move |_| app.opened_release());
        let app = self.clone();
        glib::timeout_add_local_once(Duration::from_secs(4), move || app.check_updates(false));
        let app = self.clone();
        glib::timeout_add_local(Duration::from_secs(6 * 3600), move || {
            if app.0.terminating.get() {
                return glib::ControlFlow::Break;
            }
            if app.prefs().updates {
                app.check_updates(false);
            }
            glib::ControlFlow::Continue
        });
    }
    pub(super) fn opened_release(&self) {
        let release = &self.0.update.release;
        if self.locked()
            || !self.window().is_mapped()
            || !release.borrow().is_null()
            || !supported()
        {
            return;
        }
        if let Ok(info) = self.call("desktopRelease", json!({
            "build": BUILD, "version": whisperless_core::display_version(), "configured": !self.prefs().setup
        })) {
            release.replace(info);
            if matches!(self.0.page.get(), Page::Home | Page::General) {
                self.refresh()
            }
        }
    }
    pub(super) fn release_details(&self, page: &gtk::Box, initial: bool) {
        let release = self.0.update.release.borrow();
        if initial && release["updated"] != true {
            return;
        }
        let (Some(version), Some(lines)) =
            (release["version"].as_str(), release["changes"].as_array())
        else {
            return;
        };
        let details = column(5);
        for change in lines {
            if let Some(text) = change[i18n::code()]
                .as_str()
                .or_else(|| change["en"].as_str())
            {
                let entry = row(7);
                let dot = hint("•");
                dot.set_valign(gtk::Align::Start);
                dot.set_accessible_role(gtk::AccessibleRole::Presentation);
                entry.append(&dot);
                let body = hint(text);
                body.set_hexpand(true);
                entry.append(&body);
                details.append(&entry);
            }
        }
        if initial {
            let group = panel();
            let content = column(6);
            pad(&content, 16, 11);
            let header = row(8);
            let check = label("✓");
            check.add_css_class("accent");
            header.append(&check);
            let title = label(&tr!("Spokello {0} ist installiert", version));
            title.add_css_class("label-strong");
            title.set_accessible_role(gtk::AccessibleRole::Heading);
            title.set_hexpand(true);
            header.append(&title);
            let app = self.clone();
            let close = icon_button("window-close-symbolic", tr!("Schließen"), move || {
                app.0.update.release.borrow_mut()["updated"] = json!(false);
                app.refresh()
            });
            header.append(&close);
            content.append(&header);
            content.append(&details);
            group.append(&content);
            page.append(&group);
        } else {
            line(page);
            let more = gtk::Expander::new(Some(&tr!("Neu in Spokello {0}", version)));
            pad(&more, 16, 12);
            details.set_margin_top(8);
            more.set_child(Some(&details));
            page.append(&more);
        }
    }
    pub(super) fn update_sidebar(&self, side: &gtk::Box) {
        let area = column(6);
        self.0.update.sidebar.set(Some(&area));
        side.append(&area);
        self.refresh_update_action();
    }
    // Only change the footer. A background check must not rebuild a live note editor.
    fn refresh_update_action(&self) {
        let u = &self.0.update;
        let Some(area) = u.sidebar.upgrade() else {
            return;
        };
        clear(&area);
        area.set_visible(false);
        if u.running.get() {
            return;
        }
        let status = u.status.borrow();
        let (version, action) = match &*status {
            UpdateStatus::Ready(version, _) if u.ready.borrow().is_some() => (
                version,
                if cfg!(windows) {
                    tr!("Jetzt neu starten")
                } else {
                    tr!("Installieren")
                },
            ),
            #[cfg(target_os = "linux")]
            UpdateStatus::Installed(version) => (version, tr!("Jetzt neu starten")),
            _ => return,
        };
        pad(&area, 16, 4);
        let state = hint(&tr!("Update {0} bereit", version));
        state.set_max_width_chars(17);
        area.append(&state);
        let app = self.clone();
        let start = primary(action, move || app.apply_update());
        area.append(&start);
        area.set_visible(true);
    }
    fn check_updates(&self, manual: bool) {
        let p = self.prefs();
        let u = &self.0.update;
        if (!manual && self.locked())
            || self.0.terminating.get()
            || u.installed.get()
            || u.running.replace(true)
        {
            return;
        }
        let cache_only = !manual && !p.updates;
        let engine = self.engine();
        self.refresh_update_action();
        let app = self.clone();
        if self.0.page.get() == Page::General && !self.locked() {
            self.refresh()
        }
        work_raw(
            move || {
                if cache_only {
                    // A manual download may still be pending. No network request here.
                    return Ok((
                        engine.call("cachedUpdate", Value::Null).unwrap_or_default(),
                        None,
                    ));
                }
                let check = engine.call("checkUpdate", json!({"privateGitHub":p.private_github}));
                match check {
                    Ok(receipt) => Ok((receipt, None)),
                    Err(error) => match engine.call("cachedUpdate", Value::Null) {
                        Ok(cached) if prepared(&cached) => Ok((cached, Some(error))),
                        _ => Err(error),
                    },
                }
            },
            move |result| {
                let u = &app.0.update;
                u.running.set(false);
                u.ready.take();
                let status = match result {
                    Ok((receipt, error)) if prepared(&receipt) => {
                        let version = receipt["version"].as_str().unwrap_or_default().to_owned();
                        u.ready.replace(Some(receipt));
                        UpdateStatus::Ready(version, error)
                    }
                    Ok(_) if cache_only => UpdateStatus::Idle,
                    Ok((v, _)) if v["status"] == "current" => UpdateStatus::Current,
                    Ok(_) => UpdateStatus::Invalid,
                    Err(e) => UpdateStatus::Failed(e),
                };
                u.status.replace(status);
                app.refresh_update_action();
                if app.0.page.get() == Page::General && !app.locked() {
                    app.refresh()
                }
            },
        )
    }
    pub(super) fn update_panel(&self) -> gtk::Box {
        let list = panel();
        let p = self.prefs();
        let u = &self.0.update;
        if !supported() {
            item(
                &list,
                "software-update-available-symbolic",
                tr!("Softwareaktualisierung"),
                tr!("Installiere neuere Pakete über die Paketverwaltung deiner Distribution."),
                &hint(""),
            );
            return list;
        }
        let app = self.clone();
        let details = if cfg!(windows) {
            tr!("Beim Start und alle sechs Stunden. Installation beim Beenden.")
        } else {
            tr!(
                "Beim Start und alle sechs Stunden. Die Installation bestätigst du im Systemdialog."
            )
        };
        item(
            &list,
            "software-update-available-symbolic",
            tr!("Updates automatisch laden"),
            details,
            &switch(tr!("Updates automatisch laden"), p.updates, move |v| {
                if app.save(|p| p.updates = v) && v {
                    app.check_updates(false)
                }
            }),
        );
        let app = self.clone();
        item(
            &list,
            "changes-prevent-symbolic",
            tr!("Privater GitHub-Zugriff"),
            tr!("Benötigt „gh auth login“ mit Leserechten."),
            &switch(tr!("GitHub CLI verwenden"), p.private_github, move |on| {
                if app.save(|p| p.private_github = on) {
                    app.0.update.status.take();
                    app.check_updates(false);
                    app.refresh()
                }
            }),
        );
        let app = self.clone();
        let actions = row(7);
        if u.ready.borrow().is_some() || u.installed.get() {
            let caption = if cfg!(windows) || u.installed.get() {
                tr!("Jetzt neu starten")
            } else {
                tr!("Installieren")
            };
            actions.append(&primary(caption, move || app.apply_update()));
        }
        let app = self.clone();
        let refresh = button(tr!("Prüfen"), move || app.check_updates(true));
        refresh.set_sensitive(!u.installed.get());
        actions.append(&refresh);
        let text = u.status.borrow().text();
        item(
            &list,
            "folder-download-symbolic",
            "GitHub Releases",
            if u.running.get() {
                tr!("Update wird geprüft …")
            } else {
                &text
            },
            &actions,
        );
        self.release_details(&list, false);
        list.set_sensitive(!u.running.get());
        list
    }
    pub(super) fn ready_to_restart(&self) -> bool {
        !self.busy()
            && !self.locked()
            && !self.meeting_active()
            && !self.meeting_draft()
            && self.0.downloaded.borrow().is_empty()
            && self.0.audio.newest_draft().is_none()
            && self.0.audio.live_recovery.borrow().is_none()
            && !self.0.update.running.get()
    }
    #[cfg(target_os = "linux")]
    fn apply_update(&self) {
        if !self.ready_to_restart() {
            self.notice(tr!("Bitte schließe die laufende Arbeit zuerst ab."));
            return;
        }
        let u = &self.0.update;
        if u.installed.get() {
            self.quit_for_update(true);
            return;
        }
        if !self.can_leave() {
            return;
        }
        let Some(expected) = u.ready.borrow().clone() else {
            return;
        };
        let version = expected["version"].as_str().unwrap_or_default().to_owned();
        if u.running.replace(true) {
            return;
        }
        let app = self.clone();
        self.refresh_update_action();
        if self.0.page.get() == Page::General {
            self.refresh();
        }
        let engine = self.engine();
        work_raw(
            move || match whisperless_core::install_linux_update(&expected) {
                Ok(()) => Ok(None),
                // Keep the retry button after a cancelled permission prompt, but
                // never advertise a missing or damaged package as ready.
                Err(error)
                    if engine.call("cachedUpdate", Value::Null).ok().as_ref()
                        == Some(&expected) =>
                {
                    Ok(Some(error))
                }
                Err(error) => Err(error),
            },
            move |result| {
                let u = &app.0.update;
                u.running.set(false);
                u.status.replace(match result {
                    Ok(None) => {
                        u.ready.take();
                        u.installed.set(true);
                        app.notice(&tr!("Spokello {0} ist bereit zum Neustart.", version));
                        UpdateStatus::Installed(version)
                    }
                    Ok(Some(e)) => {
                        app.notice(&i18n::error(e.clone()));
                        UpdateStatus::Ready(version, Some(e))
                    }
                    Err(e) => {
                        u.ready.take();
                        app.notice(&i18n::error(e.clone()));
                        UpdateStatus::Failed(e)
                    }
                });
                app.refresh_update_action();
                if app.0.page.get() == Page::General {
                    app.refresh()
                }
            },
        )
    }
    #[cfg(windows)]
    fn apply_update(&self) {
        self.quit_for_update(true)
    }
    #[cfg(windows)]
    pub(super) fn start_installer(&self, restart: bool) -> Result<()> {
        use std::{fs::OpenOptions, os::windows::fs::OpenOptionsExt, process::Command};
        // Both explicit installation and a silent update on quit use this gate.
        if !self.ready_to_restart() {
            return Err(tr!("Bitte schließe die laufende Arbeit zuerst ab.").into());
        }
        if self.locked() || self.0.observed_session.borrow().is_none() {
            return Err(
                tr!("Die Windows-Sitzung ist gesperrt, getrennt oder nicht erkennbar.").into(),
            );
        }
        let u = &self.0.update;
        let error = tr!("Das Update konnte nicht sicher gestartet werden.");
        let receipt = u.ready.borrow().clone().ok_or(error)?;
        if u.installed.get() || !prepared(&receipt) {
            return Err(error.into());
        }
        let path = PathBuf::from(receipt["path"].as_str().ok_or(error)?);
        let installed = PathBuf::from(std::env::var_os("LOCALAPPDATA").ok_or(error)?)
            .join("Programs")
            .join("Whisperless")
            .join("whisperless-gtk.exe");
        if std::env::current_exe().map_err(|_| error)? != installed {
            return Err(error.into());
        }
        // Deny writes and replacement across the offline verification and CreateProcess.
        let _guard = OpenOptions::new()
            .read(true)
            .share_mode(1)
            .open(&path)
            .map_err(|_| error)?;
        if self.call("cachedUpdate", Value::Null)? != receipt || self.locked() {
            return Err(error.into());
        }
        let mut installer = Command::new(&path);
        installer.args(["/S", "/UPDATE"]);
        if restart {
            installer.arg("/RESTART");
        }
        installer
            .current_dir(installed.parent().ok_or(error)?)
            .spawn()
            .map_err(|_| error)?;
        u.installed.set(true);
        Ok(())
    }
}
