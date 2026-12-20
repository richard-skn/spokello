use super::*;
use preferences::{LIVE, model_title, provider};
use whisperless_core::{BATCH_MODELS, CHAT_MODELS};
mod local;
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

fn logo(name: &str) -> gtk::Widget {
    macro_rules! svg {
        ($file:literal) => {
            include_str!(concat!("../../macOS/Resources/Providers/", $file, ".svg"))
        };
    }
    let image = match name {
        "OpenAI" => svg!("openai"),
        "Groq" => svg!("groq"),
        "Mistral" => svg!("mistral"),
        "Deepgram" => svg!("deepgram"),
        "ElevenLabs" => svg!("elevenlabs"),
        "xAI" => svg!("xai"),
        "Hugging Face" => svg!("huggingface"),
        _ => "",
    };
    // Only embedded, reviewed vectors. Some minimal desktops lack an SVG loader.
    let source = image
        .replace("1em\"", "48\"")
        .replace("currentColor", "#272332");
    let bytes = glib::Bytes::from_owned(source.into_bytes());
    #[cfg(windows)]
    let icon = {
        let icon = gtk::Image::from_paintable(Some(&gtk::Svg::from_bytes(&bytes)));
        icon.set_pixel_size(23);
        icon.upcast::<gtk::Widget>()
    };
    #[cfg(target_os = "linux")]
    let icon = {
        let stream = gio::MemoryInputStream::from_bytes(&bytes);
        if let Ok(pixels) = gtk::gdk_pixbuf::Pixbuf::from_stream_at_scale(
            &stream,
            48,
            48,
            true,
            gio::Cancellable::NONE,
        ) {
            let icon = gtk::Image::from_paintable(Some(&gtk::gdk::Texture::for_pixbuf(&pixels)));
            icon.set_pixel_size(23);
            icon.upcast::<gtk::Widget>()
        } else {
            let l = heading(&name.chars().next().unwrap_or(' ').to_string());
            l.set_xalign(0.5);
            l.upcast()
        }
    };
    icon.set_size_request(27, 27);
    icon.set_valign(gtk::Align::Center);
    icon.add_css_class("brand");
    icon
}

impl App {
    pub(super) fn account(&self, setup: bool) -> gtk::Box {
        let p = self.prefs();
        let page = column(14);
        let app = self.clone();
        let task = if setup {
            Task::Dictation
        } else {
            self.0.task.get()
        };
        let current = p.speech_for(task);
        let local = self
            .0
            .browse_local
            .get()
            .unwrap_or(current.starts_with("local/"));
        let bar = row(8);
        let tabs = segmented(
            tr!("Verarbeitung"),
            &["API", tr!("Lokal & Open Source")],
            usize::from(local),
            move |i| {
                app.0.browse_local.set(Some(i == 1));
                app.refresh()
            },
        );
        tabs.set_halign(gtk::Align::Start);
        bar.append(&tabs);
        bar.set_sensitive(!self.busy());
        page.append(&bar);
        if !setup {
            page.append(&self.task_picker());
        }
        if local {
            self.local_models(&page, task);
            return page;
        }
        let names = providers();
        let selected = self.0.browse_provider.get().unwrap_or_else(|| {
            if current.starts_with("local/") {
                names[0]
            } else {
                provider(current)
            }
        });
        let grid = gtk::Grid::builder()
            .column_homogeneous(true)
            .column_spacing(9)
            .row_spacing(9)
            .build();
        let mut statuses = vec![];
        for (idx, &name) in names.iter().enumerate() {
            let app = self.clone();
            let card = button("", move || {
                app.0.browse_provider.set(Some(name));
                app.refresh()
            });
            card.add_css_class("provider");
            if selected == name {
                card.add_css_class("selected")
            }
            let inner = row(9);
            inner.append(&logo(name));
            let labels = column(3);
            let title = label(name);
            title.add_css_class("label-strong");
            labels.append(&title);
            let status = hint(tr!("Prüfen …"));
            statuses.push(status.downgrade());
            labels.append(&status);
            inner.append(&labels);
            card.set_child(Some(&inner));
            card.set_hexpand(true);
            card.update_property(&[gtk::accessible::Property::Label(name)]);
            card.update_state(&[gtk::accessible::State::Selected(Some(selected == name))]);
            grid.attach(&card, idx as i32 % 3, idx as i32 / 3, 1, 1);
        }
        grid.set_sensitive(!self.busy());
        page.append(&grid);
        if !self.0.checking_key.get() {
            let engine = self.engine();
            work(
                move || {
                    Ok(names
                        .into_iter()
                        .map(|name| {
                            let id = models(name)[0];
                            engine
                                .call("hasKey", json!({"model":id}))
                                .ok()
                                .and_then(|v| v.as_bool())
                        })
                        .collect::<Vec<_>>())
                },
                move |values| {
                    let values = values.unwrap_or_else(|_| vec![None; statuses.len()]);
                    for (status, value) in statuses.into_iter().zip(values) {
                        if let Some(status) = status.upgrade() {
                            status.set_text(match value {
                                Some(true) => tr!("Verbunden"),
                                Some(false) => tr!("Nicht verbunden"),
                                None => tr!("Nicht verfügbar"),
                            });
                            if value == Some(true) {
                                status.add_css_class("accent")
                            }
                        }
                    }
                },
            );
        }
        let mut options = models(selected);
        if task == Task::Meeting {
            options.retain(|id| *id != LIVE);
        }
        let active = options.iter().position(|v| *v == current);
        let shown = active.unwrap_or_default();
        let key_model = options[shown];
        page.append(&self.credential(key_model, selected));
        let list = panel();
        let actions = row(7);
        let titles = options
            .iter()
            .map(|id| {
                if *id == LIVE {
                    tr!("Live-Vorschau")
                } else {
                    model_title(id)
                }
            })
            .collect::<Vec<_>>();
        let choice = Rc::new(Cell::new(key_model));
        let value = choice.clone();
        let picker = select(tr!("Sprachmodell"), &titles, shown, move |idx| {
            value.set(options[idx])
        });
        actions.append(&picker);
        let app = self.clone();
        actions.append(&button(tr!("Verwenden"), move || {
            app.choose_speech(task, Some(choice.get()))
        }));
        item(
            &list,
            "",
            match task {
                Task::Dictation => tr!("Diktate"),
                Task::Note => tr!("Notizen"),
                Task::Meeting => tr!("Meetings"),
            },
            &tr!("Aktiv · {0}", model_title(current)),
            &actions,
        );
        if !setup {
            let app = self.clone();
            item(
                &list,
                "",
                tr!("Sprache & Nachbearbeitung"),
                "",
                &button(tr!("Einstellen"), move || app.go(Page::Audio)),
            );
        }
        list.set_sensitive(!self.busy());
        page.append(&list);
        if !setup && let Some(id) = CHAT_MODELS.iter().find(|id| provider(id) == "Anthropic") {
            page.append(&hint(tr!("Nur Text · Korrektur, Notizen und Meetings")));
            page.append(&self.credential(id, provider(id)));
        }
        page
    }

    fn credential(&self, model: &str, name: &str) -> gtk::Box {
        let section = panel();
        let inner = column(9);
        pad(&inner, 16, 14);
        section.append(&inner);
        inner.append(&heading(&tr!("{0} · API-Schlüssel", name)));
        let password = gtk::PasswordEntry::builder()
            .placeholder_text(tr!("Schlüssel einfügen"))
            .hexpand(true)
            .build();
        password.update_property(&[gtk::accessible::Property::Label(&tr!(
            "{0} API-Schlüssel",
            name
        ))]);
        let field = row(10);
        field.append(&password);
        let app = self.clone();
        let model = model.to_owned();
        let id = model.clone();
        let action = primary(tr!("Prüfen & speichern"), move || {
            let token = Zeroizing::new(password.text().to_string());
            password.set_text("");
            if token.trim().is_empty() {
                app.notice(tr!("Füge zuerst deinen Schlüssel ein."));
                return;
            }
            let check = id.clone();
            app.key_action(&id, move |_| {
                whisperless_core::validate_and_save_key(token.trim(), &check)?;
                Ok(tr!("Zugang geprüft und gespeichert.").into())
            })
        });
        field.append(&action);
        inner.append(&field);
        let actions = row(7);
        let info = hint(tr!("Beim Prüfen können Kosten entstehen."));
        info.set_hexpand(true);
        if self.0.checking_key.get() {
            info.set_text(tr!("Zugang wird geprüft …"))
        } else if self.0.key_info.borrow().0 == model {
            info.set_text(&self.0.key_info.borrow().1)
        }
        actions.append(&info);
        let app = self.clone();
        let id = model.clone();
        actions.append(&button(tr!("Testen"), move || {
            let check = id.clone();
            app.key_action(&id, move |engine| {
                let result = engine.call("checkKey", json!({"model":check}))?;
                Ok(tr!(
                    "{0} ist erreichbar · {1} ms",
                    model_title(&check),
                    result["latencyMs"]
                ))
            })
        }));
        let app = self.clone();
        let question = tr!("Schlüssel für {0} entfernen?", name);
        actions.append(&icon_button(
            "user-trash-symbolic",
            tr!("Schlüssel entfernen"),
            move || {
                let app = app.clone();
                let id = model.clone();
                confirm(
                    &app.window(),
                    &question,
                    tr!("Die Diktate bleiben erhalten."),
                    tr!("Entfernen"),
                    move || {
                        let check = id.clone();
                        app.key_action(&id, move |engine| {
                            engine.call("removeKey", json!({"model":check}))?;
                            Ok(tr!("Schlüssel entfernt.").into())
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
                app.disarm();
                if !app.locked() {
                    app.capture_redraw();
                    app.notice(&message)
                }
            },
        )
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
                if app.locked() || app.0.terminating.get() {
                    return;
                }
                if matches!(
                    app.0.page.get(),
                    Page::Account | Page::Setup(2) | Page::Home
                ) {
                    app.refresh()
                }
                match result {
                    Ok(_) => app.notice(tr!("Modell geladen und geprüft.")),
                    Err(e) => app.notice(&e),
                }
            },
        )
    }
}
