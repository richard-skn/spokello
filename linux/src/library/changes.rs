//! Construct the word comparison only when the user actually opens a record.
use super::*;

fn side(change: &Value, key: &str) -> gtk::Label {
    let word = field(change, key);
    let lead = field(change, "lead");
    let tail = field(change, "tail");
    let parts = [lead, if word.is_empty() { "—" } else { word }, tail];
    let line = label("");
    // The end points are plain text. Mark only the changed word, never
    // interpret transcript characters, URLs or model output as markup.
    let text = parts
        .into_iter()
        .filter(|s| !s.is_empty())
        .collect::<Vec<_>>()
        .join(" ");
    line.set_text(&text);
    let start = lead.len() + usize::from(!lead.is_empty());
    let mut style = pango::AttrInt::new_weight(pango::Weight::Bold);
    style.set_start_index(start as u32);
    style.set_end_index((start + parts[1].len()) as u32);
    let list = pango::AttrList::new();
    list.insert(style);
    line.set_attributes(Some(&list));
    line.set_max_width_chars(29);
    line.set_selectable(true);
    line.set_hexpand(true);
    let title = if key == "from" {
        tr!("Original")
    } else {
        tr!("Geändert")
    };
    let value = if word.is_empty() {
        tr!("Keine Wörter")
    } else {
        word
    };
    accessible(&line, &[title, lead, value, tail].join(" "));
    line
}

pub(crate) fn view(app: &App, original: &str, text: &str) -> gtk::Box {
    let container = column(6);
    let needed = Rc::new(Cell::new(true));
    let engine = app.engine();
    let original = original.to_owned();
    let text = text.to_owned();
    let epoch = app.0.epoch.get();
    container.connect_map(glib::clone!(
        #[strong]
        app,
        move |container| {
            if app.locked() || app.0.epoch.get() != epoch || !needed.replace(false) {
                return;
            }
            let data = json!({"original":original,"text":text});
            let engine = engine.clone();
            work(
                move || engine.call("correctionChanges", data),
                glib::clone!(
                    #[weak]
                    container,
                    #[strong]
                    app,
                    move |result: Result<Value, String>| {
                        if app.locked() || app.0.epoch.get() != epoch {
                            return;
                        }
                        let Ok(v) = result else { return };
                        let Some(changes) = v["changes"].as_array() else {
                            return;
                        };
                        if changes.is_empty() {
                            container.append(&hint(tr!("Nur Abstände oder Umbrüche geändert.")));
                            return;
                        }
                        let headers = row(12);
                        headers.set_homogeneous(true);
                        headers.append(&hint(tr!("Original")));
                        headers.append(&hint(tr!("Geändert")));
                        container.append(&headers);
                        for change in changes {
                            let pair = row(12);
                            pair.set_homogeneous(true);
                            pair.append(&side(change, "from"));
                            pair.append(&side(change, "to"));
                            container.append(&pair);
                        }
                        if v["more"] == true {
                            container.append(&hint(tr!(
                                "Auszug · Vergleiche auch das vollständige Original."
                            )))
                        }
                        container.append(&rule());
                    }
                ),
            );
        }
    ));
    container
}
