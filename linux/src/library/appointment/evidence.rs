//! Trace a proposed task or appointment to the original, editable transcript.
//! Never treat the generated report as an independent source.
use super::*;

fn transcript(note: &str) -> String {
    use crate::i18n::matches_label;
    let note = note.replace("\r\n", "\n");
    // Shared notes can have a macOS transcript heading or a GTK report
    // appended later. Keep the actual recorded paragraphs, in order.
    let mut text = note.as_str();
    for line in note.split_inclusive('\n') {
        if matches_label("Transkript", line.trim_end()) {
            let end = line.as_ptr() as usize - note.as_ptr() as usize + line.len();
            text = &note[end..];
            break;
        }
    }
    text.split("\n\n")
        .filter(|block| {
            !block.trim().split_once('\n').is_some_and(|(name, items)| {
                ["Stichpunkte", "Aufgaben", "Entscheidungen"]
                    .iter()
                    .any(|heading| matches_label(heading, name))
                    && items.lines().all(|line| line.starts_with("• "))
            })
        })
        .collect::<Vec<_>>()
        .join("\n\n")
}

fn proof(parent: &gtk::Window, caption: &str, text: &str, offset: usize, quote: &str) {
    if !text
        .get(offset..)
        .is_some_and(|tail| tail.starts_with(quote))
    {
        return;
    }
    let (window, body) = sheet(parent, tr!("Transkript"), 535);
    body.append(&heading(caption));
    let view = editor_view(tr!("Transkript"));
    view.set_editable(false);
    let buffer = view.buffer();
    buffer.set_text(text);
    let start = text[..offset].chars().count() as i32;
    let first = buffer.iter_at_offset(start);
    let last = buffer.iter_at_offset(start + quote.chars().count() as i32);
    // A tag, not a selection: GTK must not claim the desktop's primary selection.
    let emphasis = gtk::TextTag::builder()
        .weight(700)
        .underline(pango::Underline::Single)
        .build();
    buffer.tag_table().add(&emphasis);
    buffer.apply_tag(&emphasis, &first, &last);
    buffer.place_cursor(&first);
    let mark = buffer.create_mark(None, &first, true);
    let pane = scroll(&view);
    pane.set_min_content_height(300);
    body.append(&pane);
    body.append(&dismiss(&window, tr!("Zurück")));
    window.present();
    view.scroll_to_mark(&mark, 0.1, true, 0., 0.3);
}

pub(crate) fn appointment(
    app: &App,
    parent: &impl IsA<gtk::Window>,
    subject: &str,
    summary: &str,
    source: &str,
) {
    if app.locked() || app.private() || app.busy() {
        return;
    }
    let (window, body) = sheet(parent, tr!("Vereinbarungen"), 535);
    let progress = gtk::Spinner::new();
    progress.start();
    body.append(&progress);
    body.append(&dismiss(&window, tr!("Abbrechen")));
    window.present();
    let epoch = app.0.epoch.get();
    let engine = app.engine();
    let (subject, summary, source) = (subject.to_owned(), summary.to_owned(), source.to_owned());
    work(
        move || {
            let text = transcript(&source);
            let result = if text.trim().is_empty() {
                Value::Null
            } else {
                engine.call("meetingAgreements", json!({"text":text}))?
            };
            Ok((text, result))
        },
        glib::clone!(
            #[weak]
            window,
            #[weak]
            body,
            #[strong]
            app,
            move |result: Result<(String, Value), String>| {
                if app.locked()
                    || app.private()
                    || app.busy()
                    || app.0.epoch.get() != epoch
                    || !window.is_visible()
                {
                    window.close();
                    return;
                }
                clear(&body);
                let (source, result) = match result {
                    Ok(data) => data,
                    Err(error) => {
                        body.append(&hint(&error));
                        body.append(&dismiss(&window, tr!("Abbrechen")));
                        body.append(&button(
                            tr!("Manuell eintragen …"),
                            glib::clone!(
                                #[weak]
                                window,
                                #[weak]
                                body,
                                move || edit(&app, &window, &body, &subject, "", "", false)
                            ),
                        ));
                        return;
                    }
                };
                let source = Rc::new(source);
                let items = result["items"]
                    .as_array()
                    .map(Vec::as_slice)
                    .unwrap_or_default();
                let truncated = result["truncated"] == true;
                if items.is_empty() && !truncated {
                    edit(&app, &window, &body, &subject, &summary, "", false);
                    return;
                }
                body.append(&hint(if truncated {
                    tr!("Nicht alle Stellen wurden geprüft. Lies das Transkript vor dem Export.")
                } else {
                    tr!("Wähle eine Aussage aus. Prüfe im Transkript, ob sie noch gilt.")
                }));
                let choose = glib::clone!(
                    #[weak]
                    window,
                    #[weak]
                    body,
                    #[strong]
                    app,
                    move |text: &str, name: &str, detect: bool| {
                        edit(&app, &window, &body, &subject, text, name, detect)
                    }
                );
                let rows = column(12);
                for item in items {
                    let Some(offset) = item["start"].as_u64().and_then(|n| usize::try_from(n).ok())
                    else {
                        continue;
                    };
                    let quote = item["text"].as_str().unwrap_or_default().to_owned();
                    if quote.is_empty()
                        || !source.get(offset..).is_some_and(|s| s.starts_with(&quote))
                    {
                        continue;
                    }
                    let state = item["state"].as_str().unwrap_or_default();
                    let mut caption = if item["kind"] == "task" {
                        tr!("Aufgabe")
                    } else {
                        tr!("Termin")
                    }
                    .to_owned();
                    let status = match state {
                        "possible" => "",
                        "cancelled" => tr!("Absage"),
                        "withdrawn" => tr!("Später zurückgenommen"),
                        _ => tr!("Bitte prüfen"),
                    };
                    if !status.is_empty() {
                        caption.push_str(&format!(" · {status}"));
                    }
                    if let Some(stamp) = item["stamp"].as_str().filter(|s| !s.is_empty()) {
                        caption.push_str(&format!(" · {}", tr!("Abschnitt ab {0}", stamp)));
                    }
                    let card = panel();
                    let content = column(7);
                    pad(&content, 12, 12);
                    content.append(&heading(&caption));
                    let excerpt = label(&quote);
                    excerpt.set_lines(4);
                    excerpt.set_ellipsize(pango::EllipsizeMode::End);
                    content.append(&excerpt);
                    let controls = row(8);
                    controls.append(&button(
                        tr!("Im Transkript zeigen"),
                        glib::clone!(
                            #[weak]
                            window,
                            #[strong]
                            app,
                            #[strong]
                            source,
                            #[strong]
                            quote,
                            move || {
                                if !app.private()
                                    && !app.locked()
                                    && window.is_visible()
                                    && app.0.epoch.get() == epoch
                                {
                                    proof(&window, &caption, &source, offset, &quote)
                                }
                            }
                        ),
                    ));
                    if matches!(state, "possible" | "review") {
                        controls.append(&filler());
                        let name = item["owner"].as_str().unwrap_or_default().to_owned();
                        let detect = state == "possible";
                        let select = choose.clone();
                        controls.append(&button(tr!("Auswählen"), move || {
                            select(&quote, &name, detect)
                        }));
                    }
                    content.append(&controls);
                    card.append(&content);
                    rows.append(&card);
                }
                let viewport = scroll(&rows);
                viewport.set_min_content_height(300);
                body.append(&viewport);
                let actions = row(8);
                actions.append(&dismiss(&window, tr!("Abbrechen")));
                actions.append(&filler());
                if !summary.is_empty() {
                    let select = choose.clone();
                    actions.append(&button(tr!("Mit Zusammenfassung …"), move || {
                        select(&summary, "", false)
                    }));
                }
                actions.append(&button(tr!("Manuell eintragen …"), move || {
                    choose("", "", false)
                }));
                body.append(&actions);
            }
        ),
    )
}
