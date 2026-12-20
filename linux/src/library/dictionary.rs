//! An inspected list and the project in use are independent. Only the latter
//! affects dictation, and the active note always takes priority in its editor.
use super::*;
mod transfer;

thread_local! {
    static SESSION: RefCell<Value> = const { RefCell::new(Value::Null) };
    static NOTE: RefCell<Value> = const { RefCell::new(Value::Null) };
}

pub(crate) fn selected(editor: bool) -> Value {
    if editor { &NOTE } else { &SESSION }.with_borrow(Clone::clone)
}

pub(crate) fn note(project: Value) {
    NOTE.set(project);
}

pub(crate) fn reset() {
    SESSION.set(Value::Null);
    NOTE.set(Value::Null);
}

pub(super) fn forget(id: &Value) {
    if selected(false) == *id {
        SESSION.set(Value::Null);
    }
    if selected(true) == *id {
        NOTE.set(Value::Null);
    }
}

fn allowed(app: &App) -> bool {
    !app.locked() && !app.0.terminating.get() && !app.busy() && !app.private()
}

fn picker(projects: &[Value], active: &Value) -> gtk::DropDown {
    let input = projects::picker(tr!("Wortliste"));
    let choices: Vec<_> = std::iter::once(tr!("Allgemein"))
        .chain(projects.iter().map(|p| field(p, "name")))
        .collect();
    input.set_model(Some(&gtk::StringList::new(&choices)));
    input.set_selected(projects::selection(projects, active));
    input
}

struct List {
    app: App,
    projects: Vec<Value>,
    scope: gtk::DropDown,
    search: gtk::SearchEntry,
    status: gtk::Label,
    use_project: gtk::Button,
    enabled: gtk::Switch,
    entries: gtk::Box,
    result: gtk::Label,
    offset: Cell<usize>,
}

pub(crate) fn page(app: &App) -> gtk::Box {
    let page = column(12);
    if app.private() || app.locked() {
        page.append(&heading(tr!("Wörterbuch pausiert")));
        page.append(&hint(tr!(
            "Im Privatmodus bleiben deine Schreibweisen verborgen."
        )));
        return page;
    }
    let (projects, enabled) = match projects::all(app).and_then(|list| {
        app.call("dictionaryInfo", json!({}))
            .map(|info| (list, info["enabled"] == true))
    }) {
        Ok(data) => data,
        Err(e) => {
            page.append(&hint(&e));
            return page;
        }
    };
    if !enabled || projects::selection(&projects, &selected(false)) == 0 {
        SESSION.set(Value::Null)
    }
    let list = Rc::new(List {
        app: app.clone(),
        scope: picker(&projects, &selected(false)),
        projects,
        search: search(tr!("Begriff oder Ersetzung suchen")),
        status: hint(""),
        use_project: gtk::Button::with_label(tr!("Für Diktate wählen")),
        enabled: gtk::Switch::builder()
            .active(enabled)
            .valign(gtk::Align::Center)
            .build(),
        entries: column(0),
        result: label(""),
        offset: Cell::new(0),
    });
    page.append(&list.toolbar());
    let controls = row(10);
    list.scope.set_size_request(144, -1);
    list.scope.set_hexpand(true);
    controls.append(&list.scope);
    list.use_project.set_tooltip_text(Some(tr!(
        "Gilt in allen Apps bis zur Sperre oder bis du das Projekt wechselst."
    )));
    let caption = label(tr!("Wörterbuch anwenden"));
    caption.set_wrap(false);
    caption.set_mnemonic_widget(Some(&list.enabled));
    controls.append(&caption);
    accessible(&list.enabled, tr!("Wörterbuch anwenden"));
    controls.append(&list.enabled);
    page.append(&controls);
    let state = row(8);
    truncate(&list.status);
    state.append(&list.status);
    state.append(&list.use_project);
    state.append(&button(
        tr!("Importieren …"),
        glib::clone!(
            #[weak]
            list,
            move || transfer::import(&list)
        ),
    ));
    page.append(&state);
    let card = panel();
    let header = row(8);
    pad(&header, 12, 10);
    let space = filler();
    space.set_hexpand(false);
    space.set_size_request(91, -1);
    header.append(&columns(tr!("Erkannte Formen"), tr!("Schreibweise"), true));
    header.append(&space);
    card.append(&header);
    card.append(&rule());
    card.append(&scroll(&list.entries));
    page.append(&card);
    page.append(&list.test_box());
    list.search.connect_search_changed(glib::clone!(
        #[weak]
        list,
        move |_| list.reload()
    ));
    list.scope.connect_selected_notify(glib::clone!(
        #[weak]
        list,
        move |_| {
            list.search.set_text("");
            list.reload();
        }
    ));
    list.use_project.connect_clicked(glib::clone!(
        #[weak]
        list,
        move |_| {
            if allowed(&list.app) && list.enabled.is_active() {
                SESSION.set(list.project());
                list.update_status()
            }
        }
    ));
    list.enabled.connect_active_notify(glib::clone!(
        #[weak]
        list,
        move |toggle| {
            if list.write(
                "setDictionaryEnabled",
                json!({"enabled":toggle.is_active()}),
            ) {
                if !toggle.is_active() {
                    SESSION.set(Value::Null);
                }
                list.update_status()
            } else {
                list.app.refresh()
            }
        }
    ));
    list.reload();
    page.connect_destroy(move |_| list.result.set_text(""));
    page
}

fn columns(from: &str, to: &str, header: bool) -> gtk::Box {
    let pair = row(9);
    pair.set_hexpand(true);
    let size = gtk::SizeGroup::new(gtk::SizeGroupMode::Horizontal);
    for (i, text) in [from, to].iter().enumerate() {
        if i == 1 {
            let arrow = hint(if header { "" } else { "→" });
            arrow.set_width_chars(2);
            pair.append(&arrow);
        }
        let part = if header || i == 0 {
            hint(text)
        } else {
            label(text)
        };
        part.set_hexpand(true);
        part.set_max_width_chars(28);
        if !header && i == 1 {
            part.add_css_class("label-strong");
        }
        pair.append(&part);
        size.add_widget(&part);
    }
    pair
}

impl List {
    fn project(&self) -> Value {
        projects::selected(&self.projects, self.scope.selected())
    }

    fn write(&self, op: &str, data: Value) -> bool {
        if !allowed(&self.app) {
            if self.app.busy() {
                self.app.notice(tr!("Beende zuerst dein Diktat."))
            }
            return false;
        }
        if let Err(e) = self.app.call(op, data) {
            self.app.notice(&e);
            return false;
        }
        self.result.set_visible(false);
        true
    }

    fn toolbar(self: &Rc<Self>) -> gtk::Box {
        let list = self;
        let bar = row(10);
        self.search.set_hexpand(true);
        bar.append(&self.search);
        bar.append(&primary(
            tr!("Neuer Begriff"),
            glib::clone!(
                #[weak]
                list,
                move || list.editor(&Value::Null)
            ),
        ));
        let extra = gtk::MenuButton::builder()
            .icon_name("view-more-symbolic")
            .build();
        accessible(&extra, tr!("Wortlisten und Projekte"));
        extra.set_tooltip_text(Some(tr!("Wortlisten und Projekte")));
        let popover = gtk::Popover::new();
        let menu = column(3);
        let commands = [
            (tr!("Wortliste importieren …"), 0),
            (tr!("Für MCP exportieren …"), 1),
            (tr!("MCP einrichten …"), 2),
            (tr!("Projekte verwalten …"), 3),
        ];
        for (caption, choice) in commands {
            menu.append(&button(
                caption,
                glib::clone!(
                    #[weak]
                    popover,
                    #[weak]
                    list,
                    move || {
                        popover.popdown();
                        if !allowed(&list.app) {
                            return;
                        }
                        match choice {
                            0 => transfer::import(&list),
                            1 => transfer::export(&list),
                            2 => transfer::configure(&list.app),
                            _ => projects::manage(
                                &list.app,
                                glib::clone!(
                                    #[weak]
                                    list,
                                    move || list.app.refresh()
                                ),
                            ),
                        }
                    }
                ),
            ));
        }
        popover.set_child(Some(&menu));
        extra.set_popover(Some(&popover));
        bar.append(&extra);
        bar
    }

    fn test_box(self: &Rc<Self>) -> gtk::Box {
        let list = self;
        let card = panel();
        let bar = row(8);
        pad(&bar, 12, 9);
        let title = tr!("Probesatz ohne Mikrofon");
        let input = gtk::Entry::builder()
            .placeholder_text(title)
            .hexpand(true)
            .build();
        accessible(&input, title);
        let test = button(
            tr!("Testen"),
            glib::clone!(
                #[weak]
                list,
                #[weak]
                input,
                move || {
                    if !allowed(&list.app) || !list.enabled.is_active() {
                        return;
                    }
                    let text = input.text();
                    match list.app.call(
                        "dictionaryTest",
                        json!({"projectId":list.project(), "text":text.as_str()}),
                    ) {
                        Ok(data) => {
                            let result = field(&data, "text");
                            list.result.set_text(if result == text.as_str() {
                                tr!("Keine Änderung")
                            } else {
                                result
                            });
                            list.result.set_visible(true)
                        }
                        Err(e) => list.app.notice(&e),
                    }
                }
            ),
        );
        test.set_sensitive(false);
        input.connect_activate(glib::clone!(
            #[weak]
            test,
            move |_| if test.is_sensitive() {
                test.emit_clicked()
            }
        ));
        input.connect_changed(glib::clone!(
            #[weak]
            list,
            #[weak]
            test,
            move |input| {
                list.result.set_visible(false);
                test.set_sensitive(!input.text().trim().is_empty() && list.enabled.is_active())
            }
        ));
        self.enabled.connect_active_notify(glib::clone!(
            #[weak]
            test,
            #[weak]
            input,
            move |s| test.set_sensitive(!input.text().trim().is_empty() && s.is_active())
        ));
        self.scope.connect_selected_notify(glib::clone!(
            #[weak]
            input,
            move |_| input.set_text("")
        ));
        bar.append(&input);
        bar.append(&test);
        card.append(&bar);
        pad(&self.result, 12, 7);
        self.result.set_selectable(true);
        self.result.set_lines(3);
        self.result.set_ellipsize(pango::EllipsizeMode::End);
        card.append(&self.result);
        card
    }

    fn update_status(&self) {
        let active = selected(false);
        let name = projects::name(&self.projects, &active);
        self.use_project
            .set_visible(self.enabled.is_active() && self.project() != active);
        self.status.set_text(&if !self.enabled.is_active() {
            tr!("Wörterbuch pausiert").to_owned()
        } else if name.is_empty() {
            tr!("Beim Diktieren · Allgemein").to_owned()
        } else {
            tr!("Bis zur Sperre · Allgemein und {0}", name)
        });
        self.status.set_tooltip_text(Some(&self.status.text()));
    }

    fn reload(self: &Rc<Self>) {
        self.result.set_visible(false);
        self.update_status();
        clear(&self.entries);
        self.offset.set(0);
        self.more();
    }

    fn words(&self, offset: usize, limit: usize) -> Result<Vec<Value>, String> {
        let rows = self.app.call(
            "knowledge",
            json!({"projectId":self.project(),
            "query":self.search.text().as_str(), "limit":limit, "offset":offset}),
        )?;
        Ok(rows.as_array().cloned().unwrap_or_default())
    }

    fn more(self: &Rc<Self>) {
        let list = self;
        let index = self.offset.get();
        let rows = match self.words(index, 51) {
            Ok(rows) => rows,
            Err(e) => {
                self.entries.append(&hint(&e));
                return;
            }
        };
        if rows.is_empty() && index == 0 {
            let empty = column(9);
            pad(&empty, 22, 18);
            let new = self.search.text().is_empty();
            empty.append(&heading(if new {
                tr!("Noch keine eigenen Schreibweisen")
            } else {
                tr!("Keine Treffer")
            }));
            if new {
                empty.append(&hint(tr!("Hinterlege zum Beispiel „Spokelo“ als erkannte Form und „Spokello“ als Schreibweise.")));
                let sample = button(
                    tr!("Beispiel bearbeiten"),
                    glib::clone!(
                        #[weak]
                        list,
                        move || {
                            list.editor(&json!({"term":"Spokello","alias":"Spokelo, Spo kello"}))
                        }
                    ),
                );
                sample.set_halign(gtk::Align::Start);
                empty.append(&sample);
            }
            self.entries.append(&empty)
        }
        for word in rows.iter().take(50) {
            if self.entries.last_child().is_some() {
                self.entries.append(&rule())
            }
            self.entries.append(&self.word(word));
        }
        self.offset.set(index + rows.len().min(50));
        if rows.len() > 50 {
            let more = gtk::Button::with_label(tr!("Mehr laden"));
            more.connect_clicked(glib::clone!(
                #[weak]
                list,
                move |b| {
                    list.entries.remove(b);
                    list.more();
                }
            ));
            self.entries.append(&more)
        }
    }

    fn word(self: &Rc<Self>, word: &Value) -> gtk::Box {
        let list = self;
        let bar = row(8);
        pad(&bar, 8, 5);
        let alias = field(word, "alias");
        let term = field(word, "term");
        let blocked = word["blocked"] == true;
        let source = if blocked {
            tr!("Gesperrt")
        } else if alias.is_empty() {
            tr!("Groß- und Kleinschreibung")
        } else {
            alias
        };
        let item = word.clone();
        let edit = button(
            "",
            glib::clone!(
                #[weak]
                list,
                move || list.editor(&item)
            ),
        );
        edit.add_css_class("flat");
        edit.set_sensitive(!blocked);
        edit.set_child(Some(&columns(source, term, false)));
        edit.set_hexpand(true);
        accessible(&edit, &tr!("„{0}“ bearbeiten", term));
        bar.append(&edit);
        let id = word["id"].clone();
        if blocked {
            let key = id.clone();
            bar.append(&button(
                tr!("Freigeben"),
                glib::clone!(
                    #[weak]
                    list,
                    move || {
                        if list.write("blockKnowledge", json!({"id":key,"blocked":false})) {
                            list.reload()
                        }
                    }
                ),
            ))
        } else if word["origin"] == "manual" {
            let key = id.clone();
            let active = crate::ui::switch(
                &tr!("„{0}“ anwenden", term),
                word["enabled"] == true,
                glib::clone!(
                    #[weak]
                    list,
                    move |value| {
                        if !list.write("setDictionaryWord", json!({"id":key,"enabled":value})) {
                            list.reload()
                        }
                    }
                ),
            );
            bar.append(&active)
        }
        let prompt = tr!("„{0}“ löschen?", term);
        bar.append(&icon_button(
            "user-trash-symbolic",
            tr!("Löschen"),
            glib::clone!(
                #[weak]
                list,
                move || {
                    let id = id.clone();
                    confirm(
                        &list.app.window(),
                        &prompt,
                        tr!("Der Begriff wird aus dieser Liste entfernt."),
                        &[tr!("Abbrechen"), tr!("Löschen")],
                        glib::clone!(
                            #[weak]
                            list,
                            move |_| {
                                if list.write("deleteKnowledge", json!({"id":id})) {
                                    list.reload()
                                }
                            }
                        ),
                    );
                }
            ),
        ));
        bar
    }

    fn editor(self: &Rc<Self>, item: &Value) {
        let list = self;
        edit(
            &self.app,
            item,
            &self.project(),
            "",
            glib::clone!(
                #[weak]
                list,
                move |id| {
                    list.scope
                        .set_selected(projects::selection(&list.projects, &id));
                    list.search.set_text("");
                    list.reload()
                }
            ),
        )
    }
}

pub(super) fn edit(
    app: &App,
    item: &Value,
    project: &Value,
    sample: &str,
    saved: impl Fn(Value) + 'static,
) {
    if !allowed(app) {
        return;
    }
    let projects = match projects::all(app) {
        Ok(list) => list,
        Err(e) => {
            app.notice(&e);
            return;
        }
    };
    let id = item["id"].clone();
    let caption = if id.is_null() {
        tr!("Neuer Begriff")
    } else {
        tr!("Begriff bearbeiten")
    };
    let (window, body) = sheet(&app.window(), caption, 486);
    if !sample.is_empty() {
        let text = label(sample);
        text.set_selectable(true);
        text.set_max_width_chars(46);
        let viewport = scroll(&text);
        viewport.set_min_content_height(72);
        body.append(&viewport);
    }
    let form = |title, key, example| {
        let bar = row(12);
        let name = label(title);
        name.set_width_chars(15);
        bar.append(&name);
        let entry = gtk::Entry::builder()
            .hexpand(true)
            .placeholder_text(example)
            .text(field(item, key))
            .build();
        accessible(&entry, title);
        bar.append(&entry);
        body.append(&bar);
        entry
    };
    let term = form(tr!("Schreibweise"), "term", tr!("Zum Beispiel Spokello"));
    let alias = form(
        tr!("Erkannte Formen"),
        "alias",
        tr!("Optional, etwa Spokelo, Spo kello"),
    );
    let dropdown = picker(&projects, project);
    body.append(&dropdown);
    let enabled = gtk::Switch::builder()
        .active(id.is_null() || item["enabled"] == true)
        .valign(gtk::Align::Center)
        .build();
    accessible(&enabled, tr!("Beim Diktieren verwenden"));
    let bar = row(9);
    bar.append(&enabled);
    bar.append(&label(tr!("Beim Diktieren verwenden")));
    body.append(&bar);
    let help = hint(tr!(
        "Trenne bis zu acht Varianten mit Kommas. Lässt du das Feld leer, ändert sich nur die Groß- und Kleinschreibung."
    ));
    help.set_max_width_chars(52);
    body.append(&help);
    let controls = row(9);
    controls.append(&dismiss(&window, tr!("Abbrechen")));
    controls.append(&filler());
    let save = primary(
        tr!("Sichern"),
        glib::clone!(
            #[weak]
            window,
            #[strong]
            app,
            move || {
                if !allowed(&app) {
                    return;
                }
                let project = projects::selected(&projects, dropdown.selected());
                let mut entry = json!({"term":term.text().as_str(),"alias":alias.text().as_str(),"projectId":project,"enabled":enabled.is_active()});
                if !id.is_null() {
                    entry["id"] = id.clone()
                }
                match app.call("saveDictionaryWord", entry) {
                    Ok(_) => {
                        saved(project);
                        window.close();
                    }
                    Err(e) => help.set_text(&e),
                }
            }
        ),
    );
    save.set_receives_default(true);
    window.set_default_widget(Some(&save));
    controls.append(&save);
    body.append(&controls);
    window.present();
}
