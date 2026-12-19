use super::*;
use preferences::{LIVE, model_title, provider};
use whisperless_core::{BATCH_MODELS, TEXT_MODELS};
use zeroize::Zeroizing;

fn providers() -> Vec<&'static str> {
    let mut names = Vec::new();
    for id in BATCH_MODELS {
        let name = provider(id);
        if !names.contains(&name) {
            names.push(name)
        }
    }
    names
}
fn models(name: &str) -> Vec<&'static str> {
    BATCH_MODELS
        .iter()
        .copied()
        .chain([LIVE])
        .filter(|id| provider(id) == name)
        .collect()
}

impl App {
    fn choose_model(&self, id: &str) {
        if self.prefs().local() && !id.starts_with("local/") {
            let app = self.clone();
            let id = id.to_owned();
            confirm(
                &self.window(),
                "Zur API wechseln?",
                &format!(
                    "Künftige Aufnahmen werden zur Erkennung an {} gesendet.",
                    provider(&id)
                ),
                "API verwenden",
                move || app.activate_model(&id),
            );
            return;
        }
        self.activate_model(id)
    }
    fn activate_model(&self, id: &str) {
        if self.save(|p| p.set_model(id)) {
            self.0.browse_local.set(None);
            self.0.key_info.take();
            self.refresh()
        }
    }
    pub(super) fn account(&self, setup: bool) -> gtk::Box {
        let mut p = self.prefs();
        let page = column(15);
        if !setup {
            page.append(&title("Anbieter"))
        }
        let app = self.clone();
        let local = self.0.browse_local.get().unwrap_or(p.local());
        let tabs = segmented(
            "Verarbeitung",
            &["API", "Lokal"],
            usize::from(local),
            move |i| {
                app.0.browse_local.set(Some(i == 1));
                app.refresh()
            },
        );
        tabs.set_halign(gtk::Align::Start);
        tabs.set_sensitive(!self.busy());
        page.append(&tabs);
        if local {
            self.local_models(&page);
            return page;
        }
        if p.local() {
            let info = panel();
            let app = self.clone();
            item(
                &info,
                "changes-prevent-symbolic",
                "Lokale Erkennung aktiv",
                "Wähle ein API-Modell aus oder aktiviere den Standard.",
                &button("OpenAI verwenden", move || {
                    app.choose_model(BATCH_MODELS[0])
                }),
            );
            page.append(&info);
            p.set_model(BATCH_MODELS[0])
        }
        let list = panel();
        let names = providers();
        let selected = provider(&p.model);
        let idx = names
            .iter()
            .position(|n| *n == selected)
            .unwrap_or_default();
        let app = self.clone();
        let picker = select("Anbieter", &names, idx, move |i| {
            app.choose_model(models(providers()[i])[0])
        });
        item(&list, "network-server-symbolic", "Anbieter", "", &picker);
        let options = models(selected);
        let idx = options
            .iter()
            .position(|id| *id == p.model)
            .unwrap_or_default();
        let labels: Vec<_> = options
            .iter()
            .map(|id| {
                if *id == LIVE {
                    "Live · gpt-live-transcribe"
                } else {
                    model_title(id)
                }
            })
            .collect();
        let app = self.clone();
        let picker = select("Sprachmodell", &labels, idx, move |i| {
            app.choose_model(models(selected)[i])
        });
        item(
            &list,
            "audio-input-microphone-symbolic",
            "Sprachmodell",
            if p.model == LIVE {
                "Audio wird beim Sprechen übertragen."
            } else {
                "Übertragung nach dem Loslassen."
            },
            &picker,
        );
        if p.model == LIVE {
            let app = self.clone();
            let delays = ["low", "medium", "high"];
            item(
                &list,
                "",
                "Live-Tempo",
                "Ein längerer Vorlauf gibt der Vorschau mehr Kontext.",
                &select(
                    "Live-Tempo",
                    &["Schnell", "Ausgewogen", "Genau"],
                    delays.iter().position(|d| *d == p.live_delay).unwrap_or(1),
                    move |i| {
                        app.save(|p| p.live_delay = delays[i].into());
                    },
                ),
            );
        }
        list.set_sensitive(!self.busy());
        page.append(&list);
        page.append(&self.credential(&p.model, selected));
        if !setup {
            let list = panel();
            let app = self.clone();
            if !p.openai() {
                item(
                    &list,
                    "",
                    "Text mit OpenAI bearbeiten",
                    "Nur das Transkript geht zusätzlich an OpenAI.",
                    &switch("Text an OpenAI", p.share_text, move |v| {
                        if app.save(|p| p.share_text = v) {
                            app.refresh()
                        }
                    }),
                );
            }
            if p.openai() || p.share_text {
                let app = self.clone();
                item(
                    &list,
                    "",
                    "Textkorrektur",
                    "Gliedert Absätze und erhält Inhalt, Namen und Zahlen.",
                    &switch("Textkorrektur", p.correction, move |v| {
                        if app.save(|p| p.correction = v) {
                            app.refresh()
                        }
                    }),
                );
                if p.correction {
                    let app = self.clone();
                    item(
                        &list,
                        "",
                        "Textmodell",
                        "",
                        &select(
                            "Textmodell",
                            TEXT_MODELS,
                            TEXT_MODELS
                                .iter()
                                .position(|id| *id == p.text_model)
                                .unwrap_or_default(),
                            move |i| {
                                app.save(|p| p.text_model = TEXT_MODELS[i].into());
                            },
                        ),
                    );
                }
            }
            list.set_sensitive(!self.busy());
            page.append(&list);
            if p.share_text && !p.openai() {
                page.append(&self.credential(BATCH_MODELS[0], "OpenAI"))
            }
        }
        page
    }

    fn credential(&self, model: &str, name: &str) -> gtk::Box {
        let section = panel();
        let inner = column(9);
        pad(&inner, 16, 14);
        section.append(&inner);
        inner.append(&heading(&format!("{name} · API-Schlüssel")));
        let password = gtk::PasswordEntry::builder()
            .placeholder_text("Schlüssel einfügen")
            .hexpand(true)
            .build();
        password.update_property(&[gtk::accessible::Property::Label(&format!(
            "{name} API-Schlüssel"
        ))]);
        let field = row(10);
        field.append(&password);
        let app = self.clone();
        let model = model.to_owned();
        let id = model.clone();
        let action = primary("Prüfen & speichern", move || {
            let token = Zeroizing::new(password.text().to_string());
            password.set_text("");
            if token.trim().is_empty() {
                app.notice("Füge zuerst deinen Schlüssel ein.");
                return;
            }
            let check = id.clone();
            app.key_action(&id, move |_| {
                whisperless_core::validate_and_save_key(token.trim(), &check)?;
                Ok("Zugang geprüft und im Schlüsselbund gespeichert.".into())
            })
        });
        field.append(&action);
        inner.append(&field);
        let actions = row(7);
        let info = hint(
            "Nur im Schlüsselbund dieses Benutzerkontos. Beim Prüfen können Kosten entstehen.",
        );
        info.set_hexpand(true);
        if self.0.checking_key.get() {
            info.set_text("Zugang wird geprüft …")
        } else if self.0.key_info.borrow().0 == model {
            info.set_text(&self.0.key_info.borrow().1)
        } else {
            let engine = self.engine();
            let id = model.clone();
            let status = info.downgrade();
            work(
                move || engine.call("hasKey", json!({"model":id})),
                move |result| {
                    if let Some(l) = status.upgrade() {
                        match result{
                    Ok(v) if v==true=>l.set_text("Im Schlüsselbund gespeichert. Der Modelltest kann Kosten verursachen."),
                    Err(e)=>l.set_text(&e),_=>()
                }
                    }
                },
            )
        }
        actions.append(&info);
        let app = self.clone();
        let id = model.clone();
        actions.append(&button("Testen", move || {
            let check = id.clone();
            app.key_action(&id, move |engine| {
                let result = engine.call("checkKey", json!({"model":check}))?;
                Ok(format!(
                    "{} ist erreichbar · {} ms",
                    model_title(&check),
                    result["latencyMs"]
                ))
            })
        }));
        let app = self.clone();
        let question = format!("Schlüssel für {name} entfernen?");
        actions.append(&icon_button(
            "user-trash-symbolic",
            "Schlüssel entfernen",
            move || {
                let app = app.clone();
                let id = model.clone();
                confirm(
                    &app.window(),
                    &question,
                    "Die Diktate bleiben erhalten.",
                    "Entfernen",
                    move || {
                        let check = id.clone();
                        app.key_action(&id, move |engine| {
                            engine.call("removeKey", json!({"model":check}))?;
                            Ok("Schlüssel entfernt.".into())
                        })
                    },
                )
            },
        ));
        inner.append(&actions);
        section.set_sensitive(!self.busy());
        section
    }
    fn key_action(
        &self,
        id: &str,
        action: impl FnOnce(Arc<Engine>) -> Result<String> + Send + 'static,
    ) {
        if self.busy() {
            return;
        }
        self.0.checking_key.set(true);
        let engine = self.engine();
        let app = self.clone();
        let id = id.to_string();
        self.refresh();
        work(
            move || action(engine),
            move |result| {
                app.0.checking_key.set(false);
                let message = result.unwrap_or_else(|e| e);
                app.0.key_info.replace((id, message.clone()));
                if matches!(app.0.page.get(), Page::Account | Page::Setup(2)) {
                    app.refresh()
                }
                app.notice(&message)
            },
        )
    }

    fn local_models(&self, page: &gtk::Box) {
        let catalog = match self.call("localModels", Value::Null) {
            Ok(c) => c,
            Err(e) => {
                page.append(&label(&e));
                return;
            }
        };
        page.append(&hint("Die Aufnahme bleibt auf diesem Gerät. Whisperless prüft die Modelldatei vor der ersten Verwendung."));
        if catalog["runtime"] != true {
            let message = if cfg!(windows) {
                "whisper-cli.exe fehlt im Programmordner."
            } else {
                "Installiere das Paket whisper-cpp für die lokale Erkennung."
            };
            let l = label(message);
            l.add_css_class("callout");
            page.append(&l)
        }
        let list = panel();
        for m in catalog["models"].as_array().into_iter().flatten() {
            let Some(id) = m["id"].as_str() else { continue };
            let size = m["bytes"].as_u64().unwrap_or(0) / 1_000_000;
            let installed = m["installed"] == true;
            let selected = self.prefs().model == id;
            let caption = if selected {
                "Ausgewählt"
            } else if m["verified"] == true {
                "Geprüft"
            } else if installed {
                "Heruntergeladen"
            } else {
                "Download"
            };
            let actions = row(6);
            let app = self.clone();
            let model = id.to_string();
            if installed {
                let enable = button(if selected { "Prüfen" } else { "Verwenden" }, move || {
                    let app = app.clone();
                    let engine = app.engine();
                    let id = model.clone();
                    let to_verify = id.clone();
                    work(
                        move || engine.call("localReady", json!({"model":to_verify})),
                        move |result| match result {
                            Ok(_) => {
                                app.choose_model(&id);
                                app.notice("Modell ist einsatzbereit.")
                            }
                            Err(e) => app.notice(&e),
                        },
                    )
                });
                actions.append(&enable);
                let app = self.clone();
                let model = id.to_string();
                actions.append(&icon_button(
                    "user-trash-symbolic",
                    "Modell entfernen",
                    move || {
                        let app = app.clone();
                        let id = model.clone();
                        confirm(
                            &app.window(),
                            "Lokales Modell entfernen?",
                            "Ein erneuter Download ist jederzeit möglich.",
                            "Entfernen",
                            move || match app.call("removeLocalModel", json!({"model":id})) {
                                Ok(_) => app.refresh(),
                                Err(e) => app.notice(&e),
                            },
                        )
                    },
                ))
            } else if self.0.downloaded.borrow().as_str() == id {
                let progress = hint("Lädt …");
                actions.append(&progress);
                let model_id = model.clone();
                let weak = progress.downgrade();
                let state = Rc::downgrade(&self.0);
                glib::timeout_add_local(Duration::from_millis(500), move || {
                    let (Some(state), Some(label)) = (state.upgrade(), weak.upgrade()) else {
                        return glib::ControlFlow::Break;
                    };
                    if let Ok(c) = state.engine.call("localModels", Value::Null)
                        && let Some(file) = c["models"]
                            .as_array()
                            .into_iter()
                            .flatten()
                            .find(|x| x["id"] == model_id)
                    {
                        label.set_text(&format!(
                            "{} MB",
                            file["received"].as_u64().unwrap_or(0) / 1_000_000
                        ));
                    }
                    glib::ControlFlow::Continue
                });
                actions.append(&button("Abbrechen", move || {
                    let _ = app.call("cancelDownload", json!({"model":model}));
                }))
            } else {
                let download = button("Laden", move || app.download(&model));
                download.set_sensitive(self.0.downloaded.borrow().is_empty());
                actions.append(&download)
            }
            actions.set_sensitive(!self.busy());
            item(
                &list,
                "",
                model_title(id),
                &format!("{size} MB · {caption}"),
                &actions,
            )
        }
        page.append(&list)
    }
    fn download(&self, id: &str) {
        if !self.0.downloaded.borrow().is_empty() || self.busy() {
            return;
        }
        self.0.downloaded.replace(id.to_owned());
        self.refresh();
        let engine = self.engine();
        let model = id.to_owned();
        let app = self.clone();
        work(
            move || engine.call("localDownload", json!({"model":model})),
            move |result| {
                app.0.downloaded.take();
                if matches!(app.0.page.get(), Page::Account | Page::Setup(2)) {
                    app.refresh()
                }
                match result {
                    Ok(_) => app.notice("Modell geladen und geprüft."),
                    Err(e) => app.notice(&e),
                }
            },
        )
    }
}
