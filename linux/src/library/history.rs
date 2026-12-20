use super::*;
use std::sync::{
    Arc,
    atomic::{AtomicBool, Ordering},
};
use zeroize::Zeroizing;
mod edit_time;

const PAGE_SIZE: usize = 16;
const WINDOW_SIZE: usize = 4 * PAGE_SIZE;

// Update the current list without rebuilding the page and losing its filters.
thread_local! {
    static CURRENT_HISTORY: RefCell<std::rc::Weak<History>> = const { RefCell::new(std::rc::Weak::new()) };
}

impl App {
    pub(crate) fn refresh_delivery_history(&self) {
        if !self.locked()
            && self.0.page.get() == crate::Page::History
            && let Some(list) = CURRENT_HISTORY.with_borrow(|list| list.upgrade())
            && Rc::ptr_eq(&list.app.0, &self.0)
        {
            list.seek(list.start.get(), true);
        }
    }
}

struct History {
    app: App,
    private: bool,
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
    assistant: RefCell<Option<String>>,
    revision: Cell<usize>,
    player: RefCell<Option<(gtk::MediaFile, glib::WeakRef<gtk::Button>)>>,
    play_serial: Cell<usize>,
    retry: RefCell<Option<(String, Arc<AtomicBool>)>>,
}

pub fn history(app: &App) -> gtk::Box {
    styles();
    let page = column(18);
    let header = row(8);
    let input = search(tr!("Diktate durchsuchen"));
    input.set_width_request(150);
    input.set_hexpand(true);
    header.append(&input);
    page.append(&header);
    let settings = app.settings();
    let private = settings["privateMode"] != false;
    let recording_disabled = settings["historyDays"] == 0;
    if private || recording_disabled {
        let notice = if private {
            tr!("Im Privatmodus landen keine neuen Diktate im Verlauf.")
        } else {
            tr!("Dein Textverlauf ist deaktiviert. Für Tonaufnahmen gelten eigene Einstellungen.")
        };
        page.append(&hint(notice));
    }
    let assistant = HANDOFF_APP.with(|request| request.take());
    let filter = row(8);
    if let Some(name) = &assistant {
        let target = label(&format!("{} · {name}", tr!("Bestätigte Übergaben")));
        target.set_hexpand(true);
        filter.append(&target);
        page.append(&filter);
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
        private,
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
        assistant: RefCell::new(assistant),
        revision: Cell::new(0),
        player: RefCell::new(None),
        play_serial: Cell::new(0),
        retry: RefCell::new(None),
    });
    CURRENT_HISTORY.with(|current| current.replace(Rc::downgrade(&list)));
    if list.assistant.borrow().is_some() {
        filter.append(&button(
            tr!("Alle Diktate"),
            glib::clone!(
                #[weak]
                list,
                #[weak]
                filter,
                move || {
                    filter.set_visible(false);
                    list.assistant.take();
                    list.reload()
                }
            ),
        ));
    }
    header.append(&crate::ui::segmented(
        tr!("Bereich"),
        &[tr!("Aktiv"), tr!("Archiv")],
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
    if !private && !recording_disabled && settings["stats"] == true {
        header.append(&icon_button(
            "view-list-symbolic",
            tr!("Einfügen nach App"),
            glib::clone!(
                #[weak]
                list,
                move || list.delivery_report()
            ),
        ));
    }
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
    if let Some(id) = LIVE_REQUEST.with(|request| request.take()) {
        glib::idle_add_local_once(glib::clone!(
            #[weak]
            list,
            move || list.ask_recovery(&id)
        ));
    }
    app.before_leave(move || {
        list.stop();
        list.cancel_retry();
        true
    });
    page
}

impl History {
    fn delivery_report(&self) {
        if self.private || self.app.locked() {
            return;
        }
        let rows = match self.app.call("deliveryStats", json!({})) {
            Ok(Value::Array(rows)) => rows,
            Ok(_) => return,
            Err(error) => return self.app.notice(&error),
        };
        let (window, body) = sheet(&self.app.window(), tr!("Einfügen nach App"), 490);
        body.append(&hint(tr!("Automatisches Einfügen im gesamten Verlauf, gruppiert nach der App beim Start. Die Zeit läuft vom Loslassen bis zur Bestätigung.")));
        let items = column(10);
        if rows.is_empty() {
            items.append(&hint(tr!("Noch keine automatischen Übergaben im Verlauf.")));
        }
        for (index, entry) in rows.iter().enumerate() {
            if index > 0 {
                items.append(&rule());
            }
            let app = match field(entry, "app") {
                "" => tr!("Ohne App-Zuordnung"),
                name => name,
            };
            let group = column(4);
            let title = label(app);
            title.add_css_class("label-strong");
            group.append(&title);
            let total = entry["total"].as_u64().unwrap_or_default();
            let count = entry["confirmed"].as_u64().unwrap_or_default();
            let percent = (count * 100 + total / 2) / total.max(1);
            let numbers = row(7);
            numbers.append(&label(&tr!(
                "{0} von {1} bestätigt · {2} %",
                count,
                total,
                percent
            )));
            numbers.append(&filler());
            if let Some(ms) = entry["avgWaitMs"].as_u64() {
                numbers.append(&label(&tr!("Ø {0} ms", ms)));
            }
            group.append(&numbers);
            group.append(&hint(&tr!(
                "Entwürfe {0} · Unklar {1}",
                entry["draft"],
                entry["uncertain"]
            )));
            items.append(&group);
        }
        let viewport = scroll(&items);
        viewport.set_max_content_height(310);
        viewport.set_propagate_natural_height(true);
        body.append(&viewport);
        let close = dismiss(&window, tr!("Schließen"));
        close.set_halign(gtk::Align::End);
        body.append(&close);
        window.present();
    }

    fn copy_stored(self: &Rc<Self>, item: &Value) {
        if self.private || self.app.locked() {
            return;
        }
        let selection = json!({"id":item["id"],"archived":item["archived"]});
        match self.app.call("dictationText", selection) {
            Ok(Value::String(text)) if text == field(item, "text") => self.app.copy(&text),
            Ok(_) => {
                self.reload();
                self.app
                    .notice(tr!("Das Diktat hat sich geändert. Prüfe den Verlauf."));
            }
            Err(error) => self.app.notice(&error),
        }
    }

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
                tr!("Vorherige Diktate"),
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
            "assistant":*self.assistant.borrow(),"favoritesFirst":true,"offset":offset,"limit":PAGE_SIZE+1});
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
                            tr!("Erneut laden"),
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
                    let caption = if !query.is_empty() || list.assistant.borrow().is_some() {
                        tr!("Keine Treffer")
                    } else if list.archived.get() {
                        tr!("Das Archiv ist leer.")
                    } else {
                        tr!("Noch keine Diktate")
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
                        caption = tr!("Favoriten").into()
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
                        tr!("Weitere Diktate"),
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
            ("favorite", true) => ("starred-symbolic", tr!("Aus Favoriten entfernen")),
            ("favorite", false) => ("non-starred-symbolic", tr!("Favorisieren")),
            (_, true) => ("folder-open-symbolic", tr!("Aus dem Archiv zurückholen")),
            (_, false) => ("folder-download-symbolic", tr!("Archivieren")),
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
        if self.app.locked() || self.app.private() {
            return;
        }
        self.stop();
        let (window, body) = sheet(&self.app.window(), tr!("Diktat bearbeiten"), 570);
        let text = editor_view(tr!("Diktat"));
        let original = field(item, "text").to_owned();
        let id = field(item, "id").to_owned();
        let buffer = text.buffer();
        buffer.set_text(&original);
        let view = scroll(&text);
        view.set_min_content_height(205);
        body.append(&view);
        let settings = self.app.settings();
        let timer = (settings["stats"] == true
            && settings["historyDays"] != 0
            && !field(item, "assistant").is_empty())
        .then(|| edit_time::selector(&window, &body, &buffer));
        let error = hint("");
        error.set_visible(false);
        body.append(&error);
        let actions = row(4);
        let weak = Rc::downgrade(self);
        actions.append(&button(
            tr!("Kopieren"),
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
        actions.append(&dismiss(&window, tr!("Abbrechen")));
        actions.append(&primary(
            tr!("Speichern"),
            glib::clone!(
                #[weak]
                window,
                move || {
                    let Some(list) = weak.upgrade() else { return };
                    if list.app.locked() || !window.is_visible() || list.app.private() {
                        return;
                    }
                    let mut data = json!({"id":id,"previous":original,"text":all_text(&buffer)});
                    if data["text"] != original
                        && let Some(ms) = timer.as_ref().and_then(|time| time())
                    {
                        data["editMs"] = json!(ms);
                    }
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
            "raw" | "original" => (tr!("Originalgetreu"), "audio-x-generic-symbolic"),
            "corrected" => (tr!("Intelligent korrigiert"), "document-edit-symbolic"),
            "prompt" => (tr!("KI-Prompt"), "mail-message-new-symbolic"),
            _ => (tr!("Diktat"), "audio-input-microphone-symbolic"),
        };
        let glyph = gtk::Image::from_icon_name(symbol);
        glyph.add_css_class("wl-accent");
        glyph.set_tooltip_text(Some(mode));
        top.append(&glyph);
        let origin = match field(item, "assistant") {
            "" => field(item, "sourceApp"),
            app => app,
        };
        let caption = if item["failed"] == true {
            tr!("Fehlgeschlagen")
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
        if !self.private && !text.is_empty() && item["failed"] != true {
            let status = match field(item, "delivery") {
                "confirmed" => tr!("Einfügen bestätigt"),
                "manual" => tr!("Entwurf manuell eingefügt"),
                "uncertain" | "manualUncertain" => {
                    tr!("Einfügen nicht bestätigt. Prüfe, ob der Text schon im Feld steht.")
                }
                "draft" | "prepared" => tr!("Als Entwurf bereitgestellt"),
                "note" | "manualNote" => tr!("An Notiz übergeben"),
                "retry" => tr!("Erneut transkribiert · kein Einfügeversuch"),
                _ => tr!("Übergabe nicht erfasst"),
            };
            content.append(&hint(status));
        }
        let active = item["matchedOriginal"] == true;
        let preview = if text.is_empty() {
            if item["failed"] == true {
                match field(item, "failureReason") {
                    "" => tr!("Kein fertiges Transkript vorhanden.").to_owned(),
                    reason => crate::i18n::error(reason.to_owned()),
                }
            } else {
                tr!("Kein Text gespeichert.").to_owned()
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
        if item["failed"] == true && !self.private {
            self.failure_actions(item, &content);
        }
        let details = column(7);
        if !raw.is_empty() && raw != text {
            let original = column(4);
            original.add_css_class("wl-history-original");
            if !text.is_empty() {
                original.append(&changes::view(&self.app, raw, text));
            }
            let line = row(8);
            let title = hint(if active {
                tr!("Treffer im Original")
            } else {
                tr!("Original")
            });
            title.set_hexpand(true);
            line.append(&title);
            if !self.private {
                let raw = raw.to_owned();
                line.append(&button(
                    tr!("Original kopieren"),
                    glib::clone!(
                        #[weak]
                        list,
                        move || {
                            if !list.app.locked() && !list.app.private() {
                                list.app.copy(&raw);
                            }
                        }
                    ),
                ));
            }
            original.append(&line);
            let body = label(raw);
            body.set_selectable(true);
            body.set_max_width_chars(75);
            original.append(&body);
            details.append(&original);
        }
        let seconds = item["durationMs"].as_u64().unwrap_or(0).div_ceil(1000);
        let duration = tr!(
            "{0}:{1} Min.",
            seconds / 60,
            format_args!("{:02}", seconds % 60)
        );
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
            tr!("Diktat löschen"),
            glib::clone!(
                #[weak]
                list,
                move || list.confirm_delete(&id)
            ),
        ));
        if !self.private && !text.is_empty() && item["failed"] != true {
            let project = item["projectId"].clone();
            let sample = if raw.is_empty() { text } else { raw }
                .chars()
                .take(1200)
                .collect::<String>();
            metadata.append(&button(
                tr!("Ins Wörterbuch …"),
                glib::clone!(
                    #[weak]
                    list,
                    move || {
                        let app = list.app.clone();
                        dictionary::edit(&list.app, &Value::Null, &project, &sample, move |_| {
                            app.notice(tr!("Begriff gesichert."))
                        })
                    }
                ),
            ));
        }
        details.append(&metadata);
        let disclosure = gtk::Revealer::builder()
            .transition_type(gtk::RevealerTransitionType::SlideDown)
            .transition_duration(155)
            .child(&details)
            .build();
        content.append(&disclosure);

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
            disclosure.set_reveal_child(visible);
            b.set_label(if visible {
                tr!("Weniger")
            } else {
                tr!("Details")
            });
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
            let play = gtk::Button::with_label(tr!("Anhören"));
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
                tr!("Erneut transkribieren"),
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
                    tr!("Diktat bearbeiten"),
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
                tr!("Kopieren"),
                glib::clone!(
                    #[weak]
                    list,
                    move || list.copy_stored(&record)
                ),
            );
            copy.set_sensitive(!self.private);
            copy.add_css_class("flat");
            let save = icon_button(
                "document-new-symbolic",
                tr!("Als Notiz speichern"),
                glib::clone!(
                    #[weak]
                    list,
                    move || {
                        if let Err(message) = list.save_result(&item, field(&item, "text")) {
                            list.app.notice(&message)
                        }
                    }
                ),
            );
            actions.append(&save);
            actions.append(&copy);
        }
        content.append(&actions);
        card.append(&content);
        card
    }

    fn failure_actions(self: &Rc<Self>, item: &Value, content: &gtk::Box) {
        let list = self;
        let id = field(item, "id");
        if self.app.0.audio.live_recovery.borrow().as_deref() == Some(id) {
            let controls = column(6);
            let actions = row(6);
            let id = id.to_owned();
            actions.append(&primary(
                tr!("Live-Diktat retten …"),
                glib::clone!(
                    #[weak]
                    list,
                    #[strong]
                    id,
                    move || list.ask_recovery(&id)
                ),
            ));
            actions.append(&button(
                tr!("Verwerfen"),
                glib::clone!(
                    #[weak]
                    list,
                    move || {
                        if list.app.0.audio.live_recovery.borrow().as_ref() == Some(&id) {
                            list.app.discard_live_recovery();
                        }
                    }
                ),
            ));
            controls.append(&actions);
            controls.append(&hint(tr!(
                "Der Ton bleibt bis zu 2 Minuten im Arbeitsspeicher. Ein neues Diktat verwirft ihn."
            )));
            self.app.0.audio.recovery_actions.set(Some(&controls));
            content.append(&controls);
        }
        let code = field(item, "failureCode");
        if crate::issue::valid_code(code) {
            // Separate from playback and recovery so actions fit narrow windows.
            let report = row(8);
            let badge = hint(code);
            badge.set_wrap(false);
            report.append(&badge);
            let code = code.to_owned();
            let preview = button(
                tr!("Fehler melden …"),
                glib::clone!(
                    #[weak]
                    list,
                    move || {
                        list.app.present_issue(Some(&code));
                    }
                ),
            );
            preview.add_css_class("text-action");
            report.append(&preview);
            content.append(&report);
        }
    }

    fn save_result(&self, item: &Value, text: &str) -> Result<(), String> {
        if self.app.locked() {
            return Err(tr!("Vorgang abgebrochen.").into());
        }
        let fields = json!({"origin":"dictation","sourceId":item["id"],"text":text,"projectId":item["projectId"]});
        let note = self
            .app
            .call("saveNote", fields)
            .inspect_err(|_| self.app.refresh_issue(Some("WL-STORE-01")))?;
        open_note(field(&note, "id"));
        self.app.go(crate::Page::Notes);
        self.app.notice(tr!("Als Notiz gesichert."));
        Ok(())
    }

    fn confirm_delete(self: &Rc<Self>, id: &str) {
        self.stop();
        let source = id.to_owned();
        let list = Rc::clone(self);
        confirm(
            &self.app.window(),
            tr!("Diktat löschen?"),
            tr!(
                "Text und Ton werden gelöscht. Unabhängig gesicherte Notizen und die Statistik bleiben erhalten."
            ),
            &[
                tr!("Abbrechen"),
                tr!("Nur Diktat löschen"),
                tr!("Auch Lernbelege löschen"),
            ],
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
            self.app.0.audio.retrying.set(false);
            flag.store(true, Ordering::SeqCst);
            let _ = self.app.call("cancel", json!({"id":job}));
            self.app.sync_live_recovery();
        }
    }

    fn recovery_ready(&self, id: &str) -> bool {
        self.app.sync_live_recovery();
        if !self.app.private() && self.app.0.audio.live_recovery.borrow().as_deref() == Some(id) {
            return true;
        }
        self.app
            .notice(tr!("Die vorübergehende Aufnahme ist nicht mehr verfügbar."));
        false
    }

    fn ask_recovery(self: &Rc<Self>, id: &str) {
        if !self.app.locked() && !self.app.busy() && self.recovery_ready(id) {
            self.ask_retry(&json!({"id":id, "mode":"raw", "recoverLive":true}));
        }
    }

    fn ask_retry(self: &Rc<Self>, item: &Value) {
        if self.app.locked() || self.app.busy() {
            return;
        }
        self.stop();
        let model = self.app.retry_model();
        if model.is_empty() || model == "gpt-live-transcribe" {
            self.app
                .notice(tr!("Wähle für die Wiederholung zuerst ein Dateimodell."));
            return;
        }
        let mut details = if model.starts_with("local/") {
            tr!(
                "{0} verarbeitet die Aufnahme lokal. Du entscheidest danach über das Ergebnis.",
                model
            )
        } else {
            let provider = model.split_once('/').map_or("OpenAI", |(name, _)| name);
            tr!(
                "Die Aufnahme geht an {0} ({1}). Es können API-Kosten entstehen. Es wird kein Chatkontext gesendet.",
                provider,
                model
            )
        };
        if item["recoverLive"] == true {
            details.push_str("\n\n");
            details.push_str(tr!("Du hast einen Versuch. Danach löscht Spokello die Aufnahme, auch wenn die Erkennung scheitert."));
        }
        let list = Rc::clone(self);
        let item = item.clone();
        let epoch = self.app.0.epoch.get();
        confirm(
            &self.app.window(),
            tr!("Ton erneut transkribieren?"),
            &details,
            &[tr!("Abbrechen"), tr!("Erneut transkribieren")],
            move |_| {
                if list.app.locked()
                    || list.app.busy()
                    || list.app.0.terminating.get()
                    || list.app.0.epoch.get() != epoch
                    || model != list.app.retry_model()
                {
                    return;
                }
                if item["recoverLive"] == true && !list.recovery_ready(field(&item, "id")) {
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
        self.app.0.audio.retrying.set(true);
        let _ = self.app.call("clearIssue", json!({}));
        self.app.refresh_issue(None);
        let (window, body) = sheet(&self.app.window(), tr!("Erneut transkribieren"), 490);
        let recovering = item["recoverLive"] == true;
        let local = model.starts_with("local/");
        let status = hint(if recovering {
            tr!("Verarbeitet")
        } else {
            tr!("Spokello verarbeitet die gespeicherte Aufnahme …")
        });
        status.set_wrap(true);
        status.set_max_width_chars(48);
        body.append(&status);
        let end = row(8);
        end.append(&filler());
        let dismiss = dismiss(&window, tr!("Abbrechen"));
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
        let expected = job.clone();
        let complete = glib::clone!(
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
                if !list
                    .retry
                    .borrow()
                    .as_ref()
                    .is_some_and(|(id, _)| id == &expected)
                {
                    return;
                }
                list.retry.take();
                list.app.0.audio.retrying.set(false);
                list.app.sync_live_recovery();
                if list.app.locked() || !window.is_visible() {
                    window.close();
                    return;
                }
                dismiss.set_label(tr!("Schließen"));
                list.reload();
                match result {
                    Ok(answer) => {
                        if let Some(code) = answer["failureCode"].as_str() {
                            list.app.refresh_issue(Some(code));
                        }
                        let text = field(&answer, "text").to_string();
                        let info = &crate::i18n::error(field(&answer, "warning").to_owned());
                        status.set_text(if info.is_empty() {
                            tr!("Ergebnis")
                        } else {
                            info
                        });
                        let editor = editor_view(tr!("Neues Transkript"));
                        editor.set_editable(false);
                        editor.buffer().set_text(&text);
                        let preview = scroll(&editor);
                        preview.set_min_content_height(210);
                        body.insert_child_after(&preview, Some(&status));
                        end.prepend(&button(
                            tr!("Kopieren"),
                            glib::clone!(
                                #[weak]
                                list,
                                #[strong]
                                text,
                                move || list.app.copy(&text)
                            ),
                        ));
                        end.prepend(&primary(
                            tr!("Als Notiz"),
                            glib::clone!(
                                #[weak]
                                list,
                                #[weak]
                                window,
                                #[weak]
                                status,
                                move || {
                                    // A private retry may leave this dialog as the only copy.
                                    match list.save_result(&item, &text) {
                                        Ok(()) => window.close(),
                                        Err(message) => status.set_text(&message),
                                    }
                                }
                            ),
                        ));
                    }
                    Err(msg) => {
                        let code = if recovering
                            && list.app.0.audio.live_recovery.borrow().as_deref()
                                == Some(field(&item, "id"))
                        {
                            Some(if local { "WL-STT-03" } else { "WL-KEY-01" })
                        } else {
                            recovering.then_some("WL-LIVE-08")
                        };
                        list.app.refresh_capture_issue(code);
                        status.set_text(&msg);
                    }
                }
            }
        );
        let app = self.app.clone();
        let engine = app.engine();
        let stopped = cancel.clone();
        work(
            move || {
                if stopped.load(Ordering::SeqCst) {
                    return Err(tr!("Vorgang abgebrochen.").into());
                }
                if recovering {
                    // A lookup must not consume the only copy if the file
                    // model was removed or the credential store is locked.
                    let op = if local { "localReady" } else { "hasKey" };
                    if engine.call(op, json!({"model":model}))? != true {
                        return Err(tr!(
                            "Hinterlege den Schlüssel für {0} oder entsperre den Schlüsselbund.",
                            crate::preferences::provider(&model)
                        ));
                    }
                    if stopped.load(Ordering::SeqCst) {
                        return Err(tr!("Vorgang abgebrochen.").into());
                    }
                }
                engine.call("begin", args)?;
                Ok(engine)
            },
            move |started| {
                app.sync_live_recovery();
                let engine = match started {
                    Ok(engine) => engine,
                    Err(error) => return complete(Err(error)),
                };
                if app.locked() || app.0.terminating.get() || cancel.load(Ordering::SeqCst) {
                    let _ = engine.call("cancel", json!({"id":job}));
                    return;
                }
                work(move || engine.call("finish", json!({"id":job})), complete);
            },
        );
    }

    fn stop(&self) {
        self.play_serial.set(self.play_serial.get() + 1);
        if let Some((player, b)) = self.player.take() {
            player.pause();
            player.clear();
            if let Some(button) = b.upgrade() {
                button.set_label(tr!("Anhören"))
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
                        list.app.notice(tr!(
                            "Die Audiowiedergabe ist auf diesem System nicht verfügbar."
                        ));
                        return;
                    }
                    player.connect_error_notify(glib::clone!(
                        #[weak]
                        list,
                        move |p: &gtk::MediaFile| {
                            if list.play_serial.get() == token && p.error().is_some() {
                                list.stop();
                                list.app
                                    .notice(tr!("Die Aufnahme konnte nicht abgespielt werden."));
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
                    button.set_label(tr!("Stoppen"));
                    list.player
                        .replace(Some((player.clone(), button.downgrade())));
                    player.play();
                }
            ),
        );
    }
}

fn retry_request(item: &Value, job: &str, model: &str, languages: Vec<String>) -> Value {
    if item["recoverLive"] == true {
        return json!({"id":item["id"],"job":job,"retry":true,"recoverLive":true,
            "model":model,"mode":"raw","languages":languages,"skipRewrite":true,"live":false});
    }
    json!({"id":item["id"],"job":job,"retry":true,"projectId":item["projectId"],
        "model":model,"mode":item["mode"],"languages":languages,"skipRewrite":true,"live":false})
}

// Give GTK a WAV stream in memory, never a temporary file with private audio.
fn wav(pcm: Vec<i16>, hz: u32) -> Result<Zeroizing<Vec<u8>>, String> {
    let data = Zeroizing::new(pcm);
    if data.is_empty() || !(8000..=192000).contains(&hz) || data.len() > 64 * 1024 * 1024 {
        return Err(tr!("Keine gültige Aufnahme verfügbar.").into());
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
