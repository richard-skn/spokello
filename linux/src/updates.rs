//! Schedule outside the UI thread. A GUI receipt never authorizes unverified installation.
use super::*;

#[derive(Default)]
pub(super) struct Updater {
    running: Cell<bool>,
    message: RefCell<String>,
    ready: RefCell<Option<Value>>,
    installed: Cell<bool>,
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
        let app = self.clone();
        glib::timeout_add_local_once(Duration::from_secs(4), move || app.check_updates(false));
        let app = self.clone();
        glib::timeout_add_local(Duration::from_secs(6 * 3600), move || {
            if app.0.terminating.get() {
                return glib::ControlFlow::Break;
            }
            app.check_updates(false);
            glib::ControlFlow::Continue
        });
    }
    fn check_updates(&self, manual: bool) {
        let p = self.prefs();
        let u = &self.0.update;
        if (!manual && (!p.updates || self.locked()))
            || self.0.terminating.get()
            || u.installed.get()
            || u.running.replace(true)
        {
            return;
        }
        let engine = self.engine();
        let app = self.clone();
        if self.0.page.get() == Page::General && !self.locked() {
            self.refresh()
        }
        work(
            move || {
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
                        let name = receipt["version"].as_str().unwrap_or_default();
                        let status = match error {
                            Some(issue) => format!(
                                "{issue} Gespeicherte Version {name} ist geprüft und bereit."
                            ),
                            None => format!("Version {name} ist geprüft und bereit."),
                        };
                        u.ready.replace(Some(receipt));
                        status
                    }
                    Ok((v, _)) if v["status"] == "current" => {
                        "Du bist auf dem neuesten Stand.".into()
                    }
                    Ok(_) => "Die Update-Antwort ist ungültig.".into(),
                    Err(e) => e,
                };
                u.message.replace(status);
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
                "Softwareaktualisierung",
                "Installiere neuere Pakete über die Paketverwaltung deiner Distribution.",
                &hint(""),
            );
            return list;
        }
        let app = self.clone();
        let details = if cfg!(windows) {
            "Beim Start und alle sechs Stunden. Installation beim Beenden."
        } else {
            "Beim Start und alle sechs Stunden. Die Installation bestätigst du im Systemdialog."
        };
        item(
            &list,
            "software-update-available-symbolic",
            "Updates automatisch laden",
            details,
            &switch("Updates automatisch laden", p.updates, move |v| {
                if app.save(|p| p.updates = v) && v {
                    app.check_updates(false)
                }
            }),
        );
        let app = self.clone();
        item(
            &list,
            "",
            "Privates GitHub-Repository",
            "Für private Updates einmal mit „gh auth login“ anmelden. Dein Konto braucht Lesezugriff.",
            &switch("GitHub CLI verwenden", p.private_github, move |on| {
                if app.save(|p| p.private_github = on) {
                    app.0.update.message.take();
                    app.check_updates(false);
                    app.refresh()
                }
            }),
        );
        let app = self.clone();
        let actions = row(7);
        if u.ready.borrow().is_some() {
            actions.append(&primary("Installieren", move || app.apply_update()));
        }
        let app = self.clone();
        let refresh = button("Prüfen", move || app.check_updates(true));
        refresh.set_sensitive(!u.installed.get());
        actions.append(&refresh);
        let text = u.message.borrow();
        item(
            &list,
            "",
            "GitHub Releases",
            if u.running.get() {
                "Update wird geprüft …"
            } else if text.is_empty() {
                "Nur signierte Pakete werden akzeptiert."
            } else {
                &text
            },
            &actions,
        );
        list.set_sensitive(!u.running.get());
        list
    }
    #[cfg(target_os = "linux")]
    fn apply_update(&self) {
        if self.busy() || self.meeting_draft() || !self.0.downloaded.borrow().is_empty() {
            self.notice("Bitte schließe die laufende Arbeit zuerst ab.");
            return;
        }
        let u = &self.0.update;
        let Some(expected) = u.ready.borrow().clone() else {
            return;
        };
        if u.running.replace(true) {
            return;
        }
        let app = self.clone();
        self.refresh();
        work(
            move || whisperless_core::install_linux_update(&expected),
            move |result| {
                let u = &app.0.update;
                u.running.set(false);
                u.message.replace(match result {
                    Ok(()) => {
                        u.ready.take();
                        u.installed.set(true);
                        "Installiert. Beende Whisperless und öffne es erneut.".into()
                    }
                    Err(e) => e,
                });
                if app.0.page.get() == Page::General {
                    app.refresh()
                }
            },
        )
    }
    #[cfg(windows)]
    fn apply_update(&self) {
        if self.busy() || self.meeting_draft() || !self.0.downloaded.borrow().is_empty() {
            self.notice("Bitte schließe die laufende Arbeit zuerst ab.");
            return;
        }
        if let Err(error) = self.start_installer() {
            self.notice(&error);
            return;
        }
        self.quit()
    }
    #[cfg(windows)]
    pub(super) fn start_installer(&self) -> Result<()> {
        use std::{fs::OpenOptions, os::windows::fs::OpenOptionsExt, process::Command};
        let u = &self.0.update;
        let Some(receipt) = u.ready.borrow().clone() else {
            return Ok(());
        };
        if u.installed.get() || u.running.get() {
            return Ok(());
        }
        let error = "Das Update konnte nicht sicher gestartet werden.";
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
        if self.call("cachedUpdate", Value::Null)? != receipt {
            return Err(error.into());
        }
        Command::new(&path)
            .args(["/S", "/UPDATE"])
            .current_dir(installed.parent().ok_or(error)?)
            .spawn()
            .map_err(|_| error)?;
        u.installed.set(true);
        Ok(())
    }
}
