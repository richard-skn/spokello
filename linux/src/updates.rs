//! Schedule outside the UI thread. A GUI receipt never authorizes unverified installation.
use super::*;

#[derive(Default)]
pub(super) struct Updater {
    running: Cell<bool>,
    status: RefCell<UpdateStatus>,
    ready: RefCell<Option<Value>>,
    installed: Cell<bool>,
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
    Installed,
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
            Self::Installed => tr!("Installiert. Beende Spokello und öffne es erneut.").into(),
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
        work_raw(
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
                        let version = receipt["version"].as_str().unwrap_or_default().to_owned();
                        u.ready.replace(Some(receipt));
                        UpdateStatus::Ready(version, error)
                    }
                    Ok((v, _)) if v["status"] == "current" => UpdateStatus::Current,
                    Ok(_) => UpdateStatus::Invalid,
                    Err(e) => UpdateStatus::Failed(e),
                };
                u.status.replace(status);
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
        if u.ready.borrow().is_some() {
            actions.append(&primary(tr!("Installieren"), move || app.apply_update()));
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
        list.set_sensitive(!u.running.get());
        list
    }
    #[cfg(target_os = "linux")]
    fn apply_update(&self) {
        if self.busy() || self.meeting_draft() || !self.0.downloaded.borrow().is_empty() {
            self.notice(tr!("Bitte schließe die laufende Arbeit zuerst ab."));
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
        work_raw(
            move || whisperless_core::install_linux_update(&expected),
            move |result| {
                let u = &app.0.update;
                u.running.set(false);
                u.status.replace(match result {
                    Ok(()) => {
                        u.ready.take();
                        u.installed.set(true);
                        UpdateStatus::Installed
                    }
                    Err(e) => UpdateStatus::Failed(e),
                });
                if app.0.page.get() == Page::General {
                    app.refresh()
                }
            },
        )
    }
    #[cfg(windows)]
    fn apply_update(&self) {
        if let Err(error) = self.start_installer() {
            self.notice(&error);
            return;
        }
        self.quit()
    }
    #[cfg(windows)]
    pub(super) fn start_installer(&self) -> Result<()> {
        use std::{fs::OpenOptions, os::windows::fs::OpenOptionsExt, process::Command};
        // Both explicit installation and a silent update on quit use this gate.
        if self.busy()
            || self.meeting_active()
            || self.meeting_draft()
            || !self.0.downloaded.borrow().is_empty()
        {
            return Err(tr!("Bitte schließe die laufende Arbeit zuerst ab.").into());
        }
        if self.locked() || self.0.observed_session.borrow().is_none() {
            return Err(
                tr!("Die Windows-Sitzung ist gesperrt, getrennt oder nicht erkennbar.").into(),
            );
        }
        let u = &self.0.update;
        let Some(receipt) = u.ready.borrow().clone() else {
            return Ok(());
        };
        if u.installed.get() || u.running.get() {
            return Ok(());
        }
        let error = tr!("Das Update konnte nicht sicher gestartet werden.");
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
        Command::new(&path)
            .args(["/S", "/UPDATE"])
            .current_dir(installed.parent().ok_or(error)?)
            .spawn()
            .map_err(|_| error)?;
        u.installed.set(true);
        Ok(())
    }
}
