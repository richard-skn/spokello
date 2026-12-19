use super::*;
use std::sync::{
    Arc,
    atomic::{AtomicBool, Ordering},
};
use zeroize::Zeroizing;

const PAGE_SIZE: usize = 16;
const WINDOW_SIZE: usize = 4 * PAGE_SIZE;

struct History {
    app: App,
    items: gtk::Box,
    viewport: gtk::ScrolledWindow,
    rail: gtk::Box,
    timeline: gtk::ScrolledWindow,
    sections: RefCell<Vec<(usize, gtk::Button)>>,
    anchors: RefCell<Vec<(usize, glib::WeakRef<gtk::Box>)>>,
    oldest: Cell<bool>,
    archived: Cell<bool>,
    next: Cell<Option<usize>>,
    start: Cell<usize>,
    query: RefCell<String>,
    revision: Cell<usize>,
    player: RefCell<Option<(gtk::MediaFile, glib::WeakRef<gtk::Button>)>>,
    play_serial: Cell<usize>,
    retry: RefCell<Option<(String, Arc<AtomicBool>)>>,
}

pub fn history(app: &App) -> gtk::Box {
    styles();
    let page = column(18);
    let header = row(8);
    let input = search("Diktate durchsuchen");
    input.set_width_request(150);
    input.set_hexpand(true);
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
    let rail = column(2);
    rail.add_css_class("wl-months");
    let timeline = scroll(&rail);
    timeline.set_hexpand(false);
    timeline.set_width_request(87);
    timeline.set_visible(false);
    let items = column(9);
    items.set_margin_start(4);
    items.set_margin_end(8);
    items.set_margin_bottom(6);
    let viewport = scroll(&items);
    let body = row(10);
    body.append(&viewport);
    body.append(&timeline);
    page.append(&body);
    let list = Rc::new(History {
        app: app.clone(),
        items,
        viewport,
        rail,
        timeline,
        sections: RefCell::new(Vec::new()),
        anchors: RefCell::new(Vec::new()),
        oldest: Cell::default(),
        archived: Cell::default(),
        next: Cell::default(),
        start: Cell::default(),
        query: RefCell::new(String::new()),
        revision: Cell::new(0),
        player: RefCell::new(None),
        play_serial: Cell::new(0),
        retry: RefCell::new(None),
    });
    header.append(&crate::ui::segmented(
        "Bereich",
        &["Aktiv", "Archiv"],
        0,
        glib::clone!(
            #[weak]
            list,
            move |i| {
                list.archived.set(i == 1);
                list.reload()
            }
        ),
    ));
    header.append(&order_button(
        &list.oldest,
        glib::clone!(
            #[weak]
            list,
            move |value| {
                list.oldest.set(value);
                list.reload()
            }
        ),
    ));
    list.viewport
        .vadjustment()
        .connect_value_changed(glib::clone!(
            #[weak]
            list,
            move |a| {
                list.track(a.value() as i32);
                if a.value() > 0.0
                    && a.value() + a.page_size() >= a.upper() - 120.0
                    && let Some(offset) = list.next.get()
                    && offset - list.start.get() < WINDOW_SIZE
                {
                    list.more();
                }
            }
        ));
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
        self.seek(0, true)
    }
    fn seek(self: &Rc<Self>, offset: usize, update_months: bool) {
        self.stop();
        self.revision.set(self.revision.get().wrapping_add(1));
        self.next.set(None);
        self.start.set(offset);
        self.anchors.borrow_mut().clear();
        self.viewport.vadjustment().set_value(0.);
        clear(&self.items);
        if update_months {
            self.sections.borrow_mut().clear();
            self.timeline.set_visible(false);
            clear(&self.rail);
        }
        if offset > 0 {
            let previous = button(
                "Vorherige Diktate",
                glib::clone!(
                    #[weak(rename_to=list)]
                    self,
                    move || list.seek(offset.saturating_sub(PAGE_SIZE), false)
                ),
            );
            previous.set_halign(gtk::Align::Center);
            self.items.append(&previous);
        }
        self.load(offset, update_months);
    }
    fn more(self: &Rc<Self>) {
        let Some(offset) = self.next.take() else {
            return;
        };
        if offset - self.start.get() >= WINDOW_SIZE {
            // Bound the number of resident GTK rows, including long original transcripts.
            self.seek(offset, false)
        } else {
            if let Some(b) = self.items.last_child() {
                self.items.remove(&b)
            }
            self.load(offset, false)
        }
    }
    fn mark_active(&self, offset: usize, follow: bool) {
        let sections = self.sections.borrow();
        let Some(current) = sections.iter().rposition(|(start, _)| *start <= offset) else {
            return;
        };
        for (i, (_, button)) in sections.iter().enumerate() {
            if i == current {
                if button.has_css_class("current") {
                    continue;
                }
                button.add_css_class("current");
                if follow && let Some(bounds) = button.compute_bounds(&self.rail) {
                    self.timeline
                        .vadjustment()
                        .clamp_page(bounds.y() as f64, (bounds.y() + bounds.height()) as f64)
                }
            } else if button.has_css_class("current") {
                button.remove_css_class("current")
            }
        }
    }
    fn track(&self, top: i32) {
        let anchors = self.anchors.borrow();
        let offset = anchors
            .iter()
            .rev()
            .find(|(_, widget)| {
                widget.upgrade().is_some_and(|row| {
                    row.height() > 0
                        && row
                            .compute_bounds(&self.items)
                            .is_some_and(|b| b.y() <= (top + 50) as f32)
                })
            })
            .map_or(self.start.get(), |(offset, _)| *offset);
        self.mark_active(offset, true)
    }
    fn months(self: &Rc<Self>, groups: &Value) {
        let mut offset = 0usize;
        let mut sections = self.sections.borrow_mut();
        for month in groups.as_array().into_iter().flatten() {
            let id = field(month, "id");
            let count = month["count"].as_u64().unwrap_or(0) as usize;
            let start = offset;
            let button = button(
                &month_name(id, true),
                glib::clone!(
                    #[weak(rename_to=list)]
                    self,
                    move || list.seek(start, false)
                ),
            );
            button.add_css_class("flat");
            let detail = format!("{} · {count}", month_name(id, false));
            accessible(&button, &detail);
            button.set_tooltip_text(Some(&detail));
            self.rail.append(&button);
            sections.push((start, button));
            offset += count;
        }
        self.timeline.set_visible(sections.len() > 1)
    }
    fn load(self: &Rc<Self>, offset: usize, update_months: bool) {
        let query = self.query.borrow().clone();
        let token = self.revision.get();
        let weak = Rc::downgrade(self);
        let engine = self.app.engine();
        let args = json!({"query":query,"archived":self.archived.get(),"oldest":self.oldest.get(),
            "favoritesFirst":true,"offset":offset,"limit":PAGE_SIZE+1});
        work(
            move || {
                let groups = if update_months {
                    Some(engine.call("historyMonths", args.clone())?)
                } else {
                    None
                };
                let rows = engine.call("history", args)?;
                Ok((rows, groups))
            },
            move |answer| {
                let Some(list) = weak.upgrade() else { return };
                if list.app.locked() || list.revision.get() != token {
                    return;
                }
                let (response, groups) = match answer {
                    Ok(data) => data,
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
                let Value::Array(rows) = response else {
                    return;
                };
                if let Some(groups) = groups {
                    list.months(&groups)
                }
                if offset == list.start.get() {
                    list.mark_active(offset, false)
                }
                if rows.is_empty() {
                    if offset > 0 {
                        list.reload();
                        return;
                    }
                    let caption = if !query.is_empty() {
                        "Keine Treffer"
                    } else if list.archived.get() {
                        "Das Archiv ist leer."
                    } else {
                        "Noch keine Diktate"
                    };
                    let head = hint(caption);
                    head.set_halign(gtk::Align::Center);
                    head.set_margin_top(100);
                    list.items.append(&head);
                    return;
                }
                let projects = projects::all(&list.app).unwrap_or_default();
                let mut day = String::new();
                let has_more = rows.len() > PAGE_SIZE;
                for (index, item) in rows.into_iter().take(PAGE_SIZE).enumerate() {
                    let (mut caption, time) = date(&item["createdAt"]);
                    let favorite = item["favorite"] == true;
                    if favorite {
                        caption = "Favoriten".into()
                    }
                    if day != caption {
                        if list
                            .items
                            .last_child()
                            .is_none_or(|last| last.widget_name() != caption)
                        {
                            let title = heading(&caption);
                            title.set_margin_top(6);
                            list.items.append(&title);
                        }
                        day = caption;
                    }
                    let timestamp = if favorite {
                        format!("{} · {time}", date(&item["createdAt"]).0)
                    } else {
                        time
                    };
                    let card = list.card(Rc::new(item), &timestamp, &projects);
                    card.set_widget_name(&day);
                    list.anchors
                        .borrow_mut()
                        .push((offset + index, card.downgrade()));
                    list.items.append(&card);
                }
                if has_more {
                    list.next.set(Some(offset + PAGE_SIZE));
                    let more = button(
                        "Weitere Diktate",
                        glib::clone!(
                            #[weak]
                            list,
                            move || list.more()
                        ),
                    );
                    more.set_halign(gtk::Align::Center);
                    list.items.append(&more)
                }
            },
        );
    }

    fn flag(self: &Rc<Self>, item: &Value, key: &'static str) -> gtk::Button {
        let on = item[key] == true;
        let (icon, caption) = match (key, on) {
            ("favorite", true) => ("starred-symbolic", "Aus Favoriten entfernen"),
            ("favorite", false) => ("non-starred-symbolic", "Favorisieren"),
            (_, true) => ("folder-open-symbolic", "Aus dem Archiv zurückholen"),
            (_, false) => ("folder-download-symbolic", "Archivieren"),
        };
        let id = field(item, "id").to_string();
        let weak = Rc::downgrade(self);
        let b = icon_button(icon, caption, move || {
            let Some(list) = weak.upgrade() else { return };
            if list.app.locked() {
                return;
            }
            match list
                .app
                .call("markHistory", json!({"id":id,"field":key,"enabled":!on}))
            {
                Ok(_) => list.reload(),
                Err(e) => list.app.notice(&e),
            }
        });
        if on {
            b.add_css_class("wl-accent")
        }
        b
    }

    fn edit(self: &Rc<Self>, item: &Value) {
        if self.app.locked() {
            return;
        }
        self.stop();
        let (window, body) = sheet(&self.app.window(), "Diktat bearbeiten", 570);
        let text = editor_view("Diktat");
        let original = field(item, "text").to_owned();
        let id = field(item, "id").to_owned();
        let buffer = text.buffer();
        buffer.set_text(&original);
        let view = scroll(&text);
        view.set_min_content_height(205);
        body.append(&view);
        let error = hint("");
        error.set_visible(false);
        body.append(&error);
        let actions = row(4);
        let weak = Rc::downgrade(self);
        actions.append(&button(
            "Kopieren",
            glib::clone!(
                #[strong]
                buffer,
                #[strong]
                weak,
                move || if let Some(list) = weak.upgrade() {
                    list.app.copy(&all_text(&buffer))
                }
            ),
        ));
        actions.append(&filler());
        actions.append(&dismiss(&window, "Abbrechen"));
        actions.append(&primary(
            "Speichern",
            glib::clone!(
                #[weak]
                window,
                move || {
                    let Some(list) = weak.upgrade() else { return };
                    if list.app.locked() {
                        return;
                    }
                    let data = json!({"id":id,"previous":original,"text":all_text(&buffer)});
                    match list.app.call("editHistory", data) {
                        Ok(_) => {
                            window.close();
                            list.reload()
                        }
                        Err(e) => {
                            error.set_text(&e);
                            error.set_visible(true)
                        }
                    }
                }
            ),
        ));
        body.append(&actions);
        window.present();
        text.grab_focus();
    }

    fn card(self: &Rc<Self>, record: Rc<Value>, time: &str, projects: &[Value]) -> gtk::Box {
        let item = record.as_ref();
        let list = self;
        let card = panel();
        card.add_css_class("wl-history-card");
        let content = column(8);
        pad(&content, 15, 11);
        let top = row(5);
        let (mode, symbol) = match field(item, "mode") {
            "raw" | "original" => ("Originalgetreu", "audio-x-generic-symbolic"),
            "corrected" => ("Intelligent korrigiert", "document-edit-symbolic"),
            "prompt" => ("KI-Prompt", "mail-message-new-symbolic"),
            _ => ("Diktat", "audio-input-microphone-symbolic"),
        };
        let glyph = gtk::Image::from_icon_name(symbol);
        glyph.add_css_class("wl-accent");
        glyph.set_tooltip_text(Some(mode));
        top.append(&glyph);
        let origin = field(item, "sourceApp");
        let caption = if item["failed"] == true {
            "Fehlgeschlagen"
        } else if origin.is_empty() {
            mode
        } else {
            origin
        };
        let source = label(caption);
        source.add_css_class("label-strong");
        truncate(&source);
        source.set_tooltip_text(Some(caption));
        top.append(&source);
        let stamp = hint(time);
        stamp.set_wrap(false);
        top.append(&stamp);
        top.append(&self.flag(item, "favorite"));
        top.append(&self.flag(item, "archived"));
        content.append(&top);

        let text = field(item, "text");
        let raw = field(item, "rawText");
        let active = item["matchedOriginal"] == true;
        let preview = if text.is_empty() {
            if item["failed"] == true {
                "Kein fertiges Transkript vorhanden.".to_owned()
            } else {
                "Kein Text gespeichert.".to_owned()
            }
        } else if let Some((end, _)) = text.char_indices().nth(440) {
            format!("{}…", &text[..end])
        } else {
            text.to_owned()
        };
        let transcript = label(&preview);
        transcript.add_css_class("wl-history-body");
        transcript.set_wrap(true);
        transcript.set_wrap_mode(pango::WrapMode::WordChar);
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
            body.set_selectable(true);
            body.set_max_width_chars(75);
            original.append(&body);
            details.append(&original);
        }
        let seconds = item["durationMs"].as_u64().unwrap_or(0).div_ceil(1000);
        let duration = format!("{}:{:02} Min.", seconds / 60, seconds % 60);
        let meta = [
            mode,
            crate::preferences::model_title(field(item, "model")),
            projects::name(projects, &item["projectId"]),
            &duration,
        ]
        .into_iter()
        .filter(|s| !s.is_empty())
        .collect::<Vec<_>>()
        .join(" · ");
        let metadata = row(6);
        let label = hint(&meta);
        label.set_hexpand(true);
        metadata.append(&label);
        let id = field(item, "id").to_owned();
        metadata.append(&icon_button(
            "user-trash-symbolic",
            "Diktat löschen",
            glib::clone!(
                #[weak]
                list,
                move || list.confirm_delete(&id)
            ),
        ));
        details.append(&metadata);
        content.append(&details);

        let actions = row(4);
        let toggle = gtk::ToggleButton::new();
        toggle.add_css_class("flat");
        let tap = gtk::GestureClick::new();
        tap.set_button(1);
        tap.connect_released(glib::clone!(
            #[weak]
            toggle,
            move |_, _, _, _| {
                if !toggle.is_active() {
                    toggle.set_active(true);
                }
            }
        ));
        transcript.add_controller(tap);
        let display = record.clone();
        let show = move |b: &gtk::ToggleButton| {
            let visible = b.is_active();
            details.set_visible(visible);
            b.set_label(if visible { "Weniger" } else { "Details" });
            transcript.set_lines(if visible { -1 } else { 3 });
            transcript.set_ellipsize(if visible {
                pango::EllipsizeMode::None
            } else {
                pango::EllipsizeMode::End
            });
            let full = field(&display, "text");
            let expanded = visible && !full.is_empty();
            transcript.set_selectable(expanded);
            transcript.set_cursor_from_name(Some(if expanded { "text" } else { "pointer" }));
            transcript.set_text(if expanded { full } else { &preview });
        };
        toggle.set_active(active);
        show(&toggle);
        toggle.connect_toggled(show);
        actions.append(&toggle);
        actions.append(&filler());
        let item = record.clone();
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
            if item["failed"] != true {
                actions.append(&icon_button(
                    "document-edit-symbolic",
                    "Diktat bearbeiten",
                    glib::clone!(
                        #[weak]
                        list,
                        #[strong]
                        item,
                        move || list.edit(&item)
                    ),
                ));
            }
            let copy = button(
                "Kopieren",
                glib::clone!(
                    #[weak]
                    list,
                    move || {
                        if !list.app.locked() {
                            list.app.copy(field(&record, "text"))
                        }
                    }
                ),
            );
            copy.add_css_class("flat");
            let save = icon_button(
                "document-new-symbolic",
                "Als Notiz speichern",
                glib::clone!(
                    #[weak]
                    list,
                    move || list.save_result(&item, field(&item, "text"))
                ),
            );
            actions.append(&save);
            actions.append(&copy);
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
            Ok(note) => {
                open_note(field(&note, "id"));
                self.app.go(crate::Page::Notes);
                self.app.notice("Als Notiz gesichert.");
            }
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
        work(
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
                                    #[weak]
                                    window,
                                    move || {
                                        list.save_result(&item, &text);
                                        window.close()
                                    }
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
        work(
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
