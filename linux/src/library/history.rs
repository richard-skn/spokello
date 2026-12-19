use super::*;
use std::sync::{
    Arc,
    atomic::{AtomicBool, Ordering},
};
use zeroize::Zeroizing;

const PAGE_SIZE: usize = 32;

struct History {
    app: App,
    items: gtk::Box,
    query: RefCell<String>,
    revision: Cell<usize>,
    player: RefCell<Option<(gtk::MediaFile, glib::WeakRef<gtk::Button>)>>,
    play_serial: Cell<usize>,
    retry: RefCell<Option<(String, Arc<AtomicBool>)>>,
}

pub fn history(app: &App) -> gtk::Box {
    styles();
    let page = column(18);
    let header = row(18);
    let input = search("Diktate durchsuchen");
    input.set_width_request(230);
    header.append(&title("Verlauf"));
    header.append(&input);
    page.append(&header);
    let recording_disabled = app.settings()["historyDays"] == 0;
    if app.private() || recording_disabled {
        let notice = if app.private() {
            "Im Privatmodus landen keine neuen Diktate im Verlauf."
        } else {
            "Dein Textverlauf ist deaktiviert. Für Tonaufnahmen gelten eigene Einstellungen."
        };
        page.append(&hint(notice));
    }
    let list = Rc::new(History {
        app: app.clone(),
        items: column(12),
        query: RefCell::new(String::new()),
        revision: Cell::new(0),
        player: RefCell::new(None),
        play_serial: Cell::new(0),
        retry: RefCell::new(None),
    });
    page.append(&list.items);
    input.connect_search_changed(glib::clone!(
        #[weak]
        list,
        move |search| {
            list.query.replace(search.text().to_string());
            list.reload();
        }
    ));
    let keys = gtk::EventControllerKey::new();
    keys.connect_key_pressed(move |_, key, _, state| {
        if state.contains(gdk::ModifierType::CONTROL_MASK) && key == gdk::Key::f {
            input.grab_focus();
            glib::Propagation::Stop
        } else {
            glib::Propagation::Proceed
        }
    });
    page.add_controller(keys);
    page.connect_unmap(glib::clone!(
        #[weak]
        list,
        move |_| list.stop()
    ));
    list.reload();
    app.before_leave(move || {
        list.stop();
        list.cancel_retry();
        true
    });
    page
}

impl History {
    fn reload(self: &Rc<Self>) {
        self.stop();
        self.revision.set(self.revision.get() + 1);
        clear(&self.items);
        self.load(0, String::new());
    }

    fn load(self: &Rc<Self>, offset: usize, mut previous: String) {
        let query = self.query.borrow().clone();
        let token = self.revision.get();
        let weak = Rc::downgrade(self);
        let engine = self.app.engine();
        let args = json!({"query":query,"offset":offset,"limit":PAGE_SIZE+1});
        background(
            move || engine.call("history", args),
            move |answer| {
                let Some(list) = weak.upgrade() else { return };
                if list.app.locked() || list.revision.get() != token {
                    return;
                }
                let response = match answer {
                    Ok(rows) => rows,
                    Err(message) => {
                        list.items.append(&hint(&message));
                        list.items.append(&button(
                            "Erneut laden",
                            glib::clone!(
                                #[weak]
                                list,
                                move || list.reload()
                            ),
                        ));
                        return;
                    }
                };
                let Some(rows) = response.as_array() else {
                    return;
                };
                if offset == 0 && rows.is_empty() {
                    let empty = column(10);
                    empty.set_halign(gtk::Align::Center);
                    empty.set_valign(gtk::Align::Center);
                    empty.set_margin_top(110);
                    let (icon, caption, note) = if query.is_empty() {
                        (
                            "document-open-recent-symbolic",
                            "Hier findest du deine Diktate",
                            "Gespeicherten Text kannst du kopieren oder als Notiz sichern.",
                        )
                    } else {
                        (
                            "system-search-symbolic",
                            "Keine Treffer",
                            "Probiere einen kürzeren Suchbegriff.",
                        )
                    };
                    let image = gtk::Image::from_icon_name(icon);
                    image.set_pixel_size(32);
                    image.add_css_class("dim-label");
                    empty.append(&image);
                    let head = heading(caption);
                    head.set_halign(gtk::Align::Center);
                    empty.append(&head);
                    let detail = hint(note);
                    detail.set_justify(gtk::Justification::Center);
                    detail.set_halign(gtk::Align::Center);
                    empty.append(&detail);
                    list.items.append(&empty);
                    return;
                }
                let projects = projects::all(&list.app).unwrap_or_default();
                for item in rows.iter().take(PAGE_SIZE) {
                    let (day, time) = date(&item["createdAt"]);
                    if previous != day {
                        let caption = heading(&day);
                        if !previous.is_empty() {
                            caption.set_margin_top(9);
                        }
                        list.items.append(&caption);
                        previous = day;
                    }
                    list.items.append(&list.card(item, &time, &projects));
                }
                if rows.len() > PAGE_SIZE {
                    let more = gtk::Button::with_label("Weitere Diktate laden");
                    more.set_halign(gtk::Align::Center);
                    more.connect_clicked(glib::clone!(
                        #[weak]
                        list,
                        move |b| {
                            list.items.remove(b);
                            list.load(offset + PAGE_SIZE, previous.clone());
                        }
                    ));
                    list.items.append(&more);
                }
            },
        );
    }

    fn card(self: &Rc<Self>, item: &Value, time: &str, projects: &[Value]) -> gtk::Box {
        let list = self;
        let card = panel();
        card.add_css_class("wl-history-card");
        let content = column(10);
        pad(&content, 15, 15);
        let top = row(8);
        let mode = match field(item, "mode") {
            "raw" | "original" => "Originalgetreu",
            "corrected" => "Intelligent korrigiert",
            "prompt" => "KI-Prompt",
            _ => "Diktat",
        };
        let glyph = gtk::Image::from_icon_name("audio-input-microphone-symbolic");
        glyph.add_css_class("wl-accent");
        top.append(&glyph);
        top.append(&label(mode));
        let source = hint(field(item, "sourceApp"));
        truncate(&source);
        top.append(&source);
        if item["failed"] == true {
            top.append(&hint("Fehlgeschlagen"));
        }
        top.append(&hint(time));
        let id = field(item, "id").to_owned();
        top.append(&icon_button(
            "user-trash-symbolic",
            "Diktat löschen",
            glib::clone!(
                #[weak]
                list,
                move || list.confirm_delete(&id)
            ),
        ));
        content.append(&top);

        let text = field(item, "text");
        let raw = field(item, "rawText");
        let active = item["matchedOriginal"] == true;
        let full = Rc::new(
            if text.is_empty() {
                if item["failed"] == true {
                    "Kein fertiges Transkript vorhanden."
                } else {
                    "Kein Text gespeichert."
                }
            } else {
                text
            }
            .to_owned(),
        );
        let transcript = label("");
        transcript.add_css_class("wl-history-body");
        transcript.set_wrap(true);
        transcript.set_wrap_mode(pango::WrapMode::WordChar);
        transcript.set_selectable(!text.is_empty());
        transcript.set_xalign(0.);
        transcript.set_hexpand(true);
        transcript.set_max_width_chars(75);
        content.append(&transcript);
        let details = column(7);
        if !raw.is_empty() && raw != text {
            let original = column(4);
            original.add_css_class("wl-history-original");
            original.append(&hint(if active {
                "Treffer im Original"
            } else {
                "Original"
            }));
            let body = label(raw);
            body.set_wrap(true);
            body.set_wrap_mode(pango::WrapMode::WordChar);
            body.set_selectable(true);
            body.set_max_width_chars(75);
            original.append(&body);
            details.append(&original);
        }
        let seconds = item["durationMs"].as_u64().unwrap_or(0).div_ceil(1000);
        let duration = format!("{}:{:02} Min.", seconds / 60, seconds % 60);
        let meta = [
            field(item, "model"),
            projects::name(projects, &item["projectId"]),
            &duration,
        ]
        .into_iter()
        .filter(|s| !s.is_empty())
        .collect::<Vec<_>>()
        .join(" · ");
        details.append(&hint(&meta));
        content.append(&details);

        let actions = row(7);
        let toggle = gtk::ToggleButton::new();
        toggle.add_css_class("flat");
        let display = full.clone();
        let show = move |b: &gtk::ToggleButton| {
            let visible = b.is_active();
            details.set_visible(visible);
            b.set_label(if visible { "Weniger" } else { "Details" });
            transcript.set_lines(if visible { -1 } else { 4 });
            transcript.set_ellipsize(if visible {
                pango::EllipsizeMode::None
            } else {
                pango::EllipsizeMode::End
            });
            transcript.set_text(&display);
        };
        toggle.set_active(active);
        show(&toggle);
        toggle.connect_toggled(show);
        actions.append(&toggle);
        actions.append(&filler());
        let item = Rc::new(item.clone());
        if item["hasAudio"] == true {
            let play = gtk::Button::with_label("Anhören");
            play.add_css_class("flat");
            let id = field(&item, "id").to_string();
            let hz = item["sampleRate"].as_u64().unwrap_or(24000) as u32;
            play.connect_clicked(glib::clone!(
                #[weak]
                list,
                move |b| list.play(b, &id, hz)
            ));
            actions.append(&play);
            actions.append(&icon_button(
                "view-refresh-symbolic",
                "Erneut transkribieren",
                glib::clone!(
                    #[weak]
                    list,
                    #[strong]
                    item,
                    move || list.ask_retry(&item)
                ),
            ));
        }
        if !text.is_empty() {
            let copy = button(
                "Kopieren",
                glib::clone!(
                    #[weak]
                    list,
                    move || {
                        if !list.app.locked() {
                            list.app.copy(&full)
                        }
                    }
                ),
            );
            copy.add_css_class("flat");
            actions.append(&copy);
            let save = button(
                "Als Notiz",
                glib::clone!(
                    #[weak]
                    list,
                    move || list.save_result(&item, field(&item, "text"))
                ),
            );
            save.add_css_class("flat");
            actions.append(&save);
        }
        content.append(&actions);
        card.append(&content);
        card
    }

    fn save_result(&self, item: &Value, text: &str) {
        if self.app.locked() {
            return;
        }
        let fields = json!({"origin":"dictation","sourceId":item["id"],"text":text,"projectId":item["projectId"]});
        match self.app.call("saveNote", fields) {
            Ok(_) => self.app.notice("In den Notizen gesichert."),
            Err(message) => self.app.notice(&message),
        }
    }

    fn confirm_delete(self: &Rc<Self>, id: &str) {
        self.stop();
        let source = id.to_owned();
        let list = Rc::clone(self);
        confirm(
            &self.app.window(),
            "Diktat löschen?",
            "Text und Ton werden gelöscht. Unabhängig gesicherte Notizen und die Statistik bleiben erhalten.",
            &["Abbrechen", "Nur Diktat löschen", "Auch Lernbelege löschen"],
            move |choice| {
                if list.app.locked() || list.app.busy() {
                    return;
                }
                match list
                    .app
                    .call("deleteHistory", json!({"id":source,"forget":choice==2}))
                {
                    Ok(_) => list.reload(),
                    Err(message) => list.app.notice(&message),
                }
            },
        );
    }

    fn cancel_retry(&self) {
        if let Some((job, flag)) = self.retry.take() {
            flag.store(true, Ordering::SeqCst);
            let _ = self.app.call("cancel", json!({"id":job}));
        }
    }

    fn ask_retry(self: &Rc<Self>, item: &Value) {
        self.stop();
        let model = self.app.retry_model();
        if model.is_empty() || model == "gpt-live-transcribe" {
            self.app
                .notice("Wähle für die Wiederholung zuerst ein Dateimodell.");
            return;
        }
        let details = if model.starts_with("local/") {
            format!(
                "{model} verarbeitet die Aufnahme lokal. Du entscheidest danach über das Ergebnis."
            )
        } else {
            let provider = model.split_once('/').map_or("OpenAI", |(name, _)| name);
            format!(
                "Die Aufnahme geht an {provider} ({model}). Es können API-Kosten entstehen. Es wird kein Chatkontext gesendet."
            )
        };
        let list = Rc::clone(self);
        let item = item.clone();
        confirm(
            &self.app.window(),
            "Ton erneut transkribieren?",
            &details,
            &["Abbrechen", "Erneut transkribieren"],
            move |_| {
                if list.app.locked() || list.app.busy() || model != list.app.retry_model() {
                    return;
                }
                list.retry(item, model);
            },
        );
    }

    fn retry(self: &Rc<Self>, item: Value, model: String) {
        let job = glib::uuid_string_random().to_string();
        let cancel = Arc::new(AtomicBool::new(false));
        self.retry.replace(Some((job.clone(), cancel.clone())));
        let (window, body) = sheet(&self.app.window(), "Erneut transkribieren", 490);
        let status = hint("Whisperless verarbeitet die gespeicherte Aufnahme …");
        status.set_wrap(true);
        status.set_max_width_chars(48);
        body.append(&status);
        let end = row(8);
        end.append(&filler());
        let dismiss = dismiss(&window, "Abbrechen");
        end.append(&dismiss);
        body.append(&end);
        let list = self;
        window.connect_close_request(glib::clone!(
            #[weak]
            list,
            #[upgrade_or]
            glib::Propagation::Proceed,
            move |_| {
                list.cancel_retry();
                glib::Propagation::Proceed
            }
        ));
        window.present();
        let args = retry_request(&item, &job, &model, self.app.languages());
        let engine = self.app.engine();
        background(
            move || {
                if cancel.load(Ordering::SeqCst) {
                    return Err("Vorgang abgebrochen.".into());
                }
                engine.call("begin", args)?;
                if cancel.load(Ordering::SeqCst) {
                    let _ = engine.call("cancel", json!({"id":job}));
                    return Err("Vorgang abgebrochen.".into());
                }
                engine.call("finish", json!({"id":job}))
            },
            glib::clone!(
                #[weak]
                list,
                #[weak]
                window,
                #[weak]
                body,
                #[weak]
                status,
                #[weak]
                end,
                #[weak]
                dismiss,
                move |result: Result<Value, String>| {
                    if list.retry.take().is_none() || list.app.locked() || !window.is_visible() {
                        window.close();
                        return;
                    }
                    dismiss.set_label("Schließen");
                    list.reload();
                    match result {
                        Ok(answer) => {
                            let text = field(&answer, "text").to_string();
                            let info = field(&answer, "warning");
                            status.set_text(if info.is_empty() { "Ergebnis" } else { info });
                            let editor = editor_view("Neues Transkript");
                            editor.set_editable(false);
                            editor.buffer().set_text(&text);
                            let preview = scroll(&editor);
                            preview.set_min_content_height(210);
                            body.insert_child_after(&preview, Some(&status));
                            end.prepend(&button(
                                "Kopieren",
                                glib::clone!(
                                    #[weak]
                                    list,
                                    #[strong]
                                    text,
                                    move || list.app.copy(&text)
                                ),
                            ));
                            end.prepend(&primary(
                                "Als Notiz",
                                glib::clone!(
                                    #[weak]
                                    list,
                                    move || list.save_result(&item, &text)
                                ),
                            ));
                        }
                        Err(msg) => status.set_text(&msg),
                    }
                }
            ),
        );
    }

    fn stop(&self) {
        self.play_serial.set(self.play_serial.get() + 1);
        if let Some((player, b)) = self.player.take() {
            player.pause();
            player.clear();
            if let Some(button) = b.upgrade() {
                button.set_label("Anhören")
            }
        }
    }

    fn play(self: &Rc<Self>, button: &gtk::Button, id: &str, hz: u32) {
        let repeat = self
            .player
            .borrow()
            .as_ref()
            .is_some_and(|(_, b)| b.upgrade().as_ref() == Some(button));
        self.stop();
        if repeat || self.app.locked() || self.app.busy() {
            return;
        }
        let token = self.play_serial.get();
        let engine = self.app.engine();
        let id = id.to_owned();
        let list = self;
        background(
            move || wav(engine.samples(&id)?, hz),
            glib::clone!(
                #[weak]
                list,
                #[weak]
                button,
                move |result: Result<Zeroizing<Vec<u8>>, String>| {
                    if !button.is_mapped()
                        || list.app.locked()
                        || list.app.busy()
                        || list.play_serial.get() != token
                    {
                        return;
                    }
                    let data = match result {
                        Ok(data) => data,
                        Err(msg) => {
                            list.app.notice(&msg);
                            return;
                        }
                    };
                    let input = gio::MemoryInputStream::from_bytes(&glib::Bytes::from_owned(data));
                    let player = gtk::MediaFile::for_input_stream(&input);
                    if player.error().is_some() {
                        list.app
                            .notice("Die Audiowiedergabe ist auf diesem System nicht verfügbar.");
                        return;
                    }
                    player.connect_error_notify(glib::clone!(
                        #[weak]
                        list,
                        move |p: &gtk::MediaFile| {
                            if list.play_serial.get() == token && p.error().is_some() {
                                list.stop();
                                list.app
                                    .notice("Die Aufnahme konnte nicht abgespielt werden.");
                            }
                        }
                    ));
                    player.connect_ended_notify(glib::clone!(
                        #[weak]
                        list,
                        move |p: &gtk::MediaFile| {
                            if list.play_serial.get() == token && p.is_ended() {
                                list.stop();
                            }
                        }
                    ));
                    button.set_label("Beenden");
                    list.player
                        .replace(Some((player.clone(), button.downgrade())));
                    player.play();
                }
            ),
        );
    }
}

fn retry_request(item: &Value, job: &str, model: &str, languages: Vec<String>) -> Value {
    json!({"id":item["id"],"job":job,"retry":true,"projectId":item["projectId"],
        "model":model,"mode":item["mode"],"languages":languages,"skipRewrite":true,"live":false})
}

// Give GTK a WAV stream in memory, never a temporary file with private audio.
fn wav(pcm: Vec<i16>, hz: u32) -> Result<Zeroizing<Vec<u8>>, String> {
    let data = Zeroizing::new(pcm);
    if data.is_empty() || !(8000..=192000).contains(&hz) || data.len() > 64 * 1024 * 1024 {
        return Err("Keine gültige Aufnahme verfügbar.".into());
    }
    let size = data.len() as u32 * 2;
    let mut out = Zeroizing::new(Vec::with_capacity(size as usize + 44));
    out.extend_from_slice(b"RIFF");
    out.extend_from_slice(&(size + 36).to_le_bytes());
    out.extend_from_slice(b"WAVEfmt \x10\x00\x00\x00\x01\x00\x01\x00");
    out.extend_from_slice(&hz.to_le_bytes());
    out.extend_from_slice(&(hz * 2).to_le_bytes());
    out.extend_from_slice(b"\x02\x00\x10\x00data");
    out.extend_from_slice(&size.to_le_bytes());
    out.extend(data.iter().flat_map(|item| item.to_le_bytes()));
    Ok(out)
}
