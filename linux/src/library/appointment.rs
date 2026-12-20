//! Only the reviewed draft reaches the file chooser. A meeting or
//! model response cannot set a destination, recipients, reminders or URLs.
use super::*;
mod evidence;
pub(crate) use evidence::appointment;

fn clock_parts(clock: &str) -> Option<(i32, i32)> {
    let (h, m) = clock.split_once(':')?;
    if !(1..=2).contains(&h.len())
        || m.len() != 2
        || !h.bytes().chain(m.bytes()).all(|b| b.is_ascii_digit())
    {
        return None;
    }
    let (h, m) = (h.parse().ok()?, m.parse().ok()?);
    (h < 24 && m < 60).then_some((h, m))
}

fn time_zone(text: &str) -> Option<glib::TimeZone> {
    let id = text.trim();
    if id.is_empty() {
        return Some(glib::TimeZone::local());
    }
    if id.eq_ignore_ascii_case("UTC") {
        return Some(glib::TimeZone::utc());
    }
    if let Some(offset) = id.to_ascii_uppercase().strip_prefix("UTC") {
        let sign = match offset.as_bytes().first()? {
            b'+' => 1,
            b'-' => -1,
            _ => return None,
        };
        let (h, m) = clock_parts(&offset[1..])?;
        return (h * 60 + m <= 14 * 60)
            .then(|| glib::TimeZone::from_offset(sign * (h * 3600 + m * 60)));
    }
    // GLib 2.66 also accepts paths and silently substitutes UTC on failure.
    // Restrict input to named zones and verify that the requested ID survived.
    if !id.contains('/')
        || id.len() > 96
        || !id.split('/').all(|part| {
            !part.is_empty()
                && part
                    .bytes()
                    .all(|b| b.is_ascii_alphabetic() || b == b'_' || b == b'-')
        })
    {
        return None;
    }
    let zone = glib::TimeZone::new(Some(id));
    (zone.identifier().as_str() == id).then_some(zone)
}

// GLib silently picks one of two local times during a fall-back and adjusts
// missing times during a spring-forward. Check both suggestions and edits.
fn unique_time(
    zone: &glib::TimeZone,
    y: i32,
    mo: i32,
    d: i32,
    h: i32,
    m: i32,
) -> Option<glib::DateTime> {
    let wall = glib::DateTime::from_utc(y, mo, d, h, m, 0.).ok()?.to_unix();
    let interval = zone.find_interval(glib::TimeType::Standard, wall);
    if interval < 0 || interval != zone.find_interval(glib::TimeType::Daylight, wall) {
        return None;
    }
    glib::DateTime::new(zone, y, mo, d, h, m, 0.).ok()
}

// Accept one explicit local date with an adjacent 24-hour time. Never
// reinterpret "tomorrow" or a weekday from a previously saved meeting.
fn suggested(text: &str) -> Option<glib::DateTime> {
    if text.len() > 32_768 {
        return None;
    }
    let mut candidate = None;
    let mut dates = 0;
    let mut times = 0;
    for line in text.lines() {
        let words = line
            .split_whitespace()
            .map(|s| s.trim_matches(['(', ')', ',', '.', ';', '!', '?']))
            .collect::<Vec<_>>();
        for (i, word) in words.iter().enumerate() {
            let next = words.get(i + 1).copied().unwrap_or_default();
            if word.contains(':') && word.starts_with(|c: char| c.is_ascii_digit())
                || (word.parse::<u8>().is_ok() && next.eq_ignore_ascii_case("uhr"))
            {
                times += 1;
            }
            let parts = word.split(['.', '-']).collect::<Vec<_>>();
            if parts.len() != 3
                || !parts
                    .iter()
                    .all(|s| !s.is_empty() && s.bytes().all(|c| c.is_ascii_digit()))
            {
                continue;
            }
            dates += 1;
            let (year, month, day) = if parts[2].len() == 4 && !word.contains('-') {
                (parts[2], parts[1], parts[0])
            } else if parts[0].len() == 4 && !word.contains('.') {
                (parts[0], parts[1], parts[2])
            } else {
                continue;
            };
            let j = i
                + 1
                + usize::from(
                    ["um", "at", "à", "alle", "às"]
                        .iter()
                        .any(|w| next.eq_ignore_ascii_case(w)),
                );
            let time = words.get(j)?;
            let (hour, minute) = if let Some((h, m)) = time.split_once(':') {
                if m.len() != 2 {
                    return None;
                }
                (h, m)
            } else if words.get(j + 1)?.eq_ignore_ascii_case("uhr") {
                (*time, "00")
            } else {
                continue;
            };
            if hour.len() > 2
                || !hour
                    .bytes()
                    .chain(minute.bytes())
                    .all(|c| c.is_ascii_digit())
            {
                return None;
            }
            // Skip "Uhr" before checking for a time zone, offset or AM/PM.
            let mut rest = words[j + 1..]
                .iter()
                .copied()
                .skip_while(|s| s.eq_ignore_ascii_case("uhr"));
            let suffix = rest.next().unwrap_or_default();
            let label = suffix.replace('.', "").to_ascii_lowercase();
            const TIME_LABELS: &[&str] = &[
                "am", "pm", "z", "cet", "cest", "mez", "mesz", "pst", "pdt", "mst", "mdt", "cst",
                "cdt", "est", "edt",
            ];
            if suffix.starts_with(['+', '-', '−'])
                || suffix.contains('/')
                || label.starts_with("utc")
                || label.starts_with("gmt")
                || TIME_LABELS.contains(&label.as_str())
                || (2..=5).contains(&suffix.len()) && suffix.bytes().all(|c| c.is_ascii_uppercase())
                || rest.take(2).any(|s| s.eq_ignore_ascii_case("time"))
            {
                return None;
            }
            let (h, m) = (hour.parse::<i32>().ok()?, minute.parse::<i32>().ok()?);
            let (y, mo, d) = (
                year.parse::<i32>().ok()?,
                month.parse::<i32>().ok()?,
                day.parse::<i32>().ok()?,
            );
            if !(2000..=2099).contains(&y)
                || !(1..=12).contains(&mo)
                || !(1..=31).contains(&d)
                || !(0..24).contains(&h)
                || !(0..60).contains(&m)
            {
                return None;
            }
            let date = unique_time(&glib::TimeZone::local(), y, mo, d, h, m)?;
            if date.to_unix() <= glib::real_time() / 1_000_000 {
                return None;
            }
            candidate = Some(date);
        }
    }
    if dates == 1 && times == 1 {
        candidate
    } else {
        None
    }
}

fn edit(
    app: &App,
    window: &gtk::Window,
    body: &gtk::Box,
    subject: &str,
    summary: &str,
    responsible: &str,
    detect_time: bool,
) {
    if app.locked() || app.private() || app.busy() || !window.is_visible() {
        return;
    }
    clear(body);
    body.set_spacing(10);
    window.set_title(Some(tr!("Kalendereintrag")));
    let title = gtk::Entry::builder()
        .placeholder_text(tr!("Titel"))
        .text(if subject.trim().is_empty() {
            tr!("Folgetermin")
        } else {
            subject
        })
        .build();
    accessible(&title, tr!("Titel"));
    body.append(&title);
    let who = row(8);
    who.append(&label(tr!("Verantwortlich")));
    let owner = gtk::Entry::builder()
        .hexpand(true)
        .text(responsible)
        .build();
    accessible(&owner, tr!("Verantwortlich"));
    who.append(&owner);
    body.append(&who);

    let time = row(8);
    let suggestion = if detect_time {
        suggested(summary)
    } else {
        None
    };
    let selected = Rc::new(RefCell::new(suggestion.clone()));
    let date = match &suggestion {
        Some(initial) => gtk::Calendar::builder().date(initial).build(),
        None => gtk::Calendar::new(),
    };
    let popup = column(6);
    popup.append(&date);
    let popover = gtk::Popover::new();
    popover.set_child(Some(&popup));
    let choose = gtk::MenuButton::builder().popover(&popover).build();
    let caption = |d: &glib::DateTime| {
        d.format(crate::i18n::date_pattern())
            .map(|s| s.to_string())
            .unwrap_or_default()
    };
    choose.set_label(
        &suggestion
            .as_ref()
            .map(caption)
            .unwrap_or_else(|| tr!("Datum wählen").to_owned()),
    );
    accessible(&choose, tr!("Datum wählen"));
    popup.append(&button(
        tr!("Übernehmen"),
        glib::clone!(
            #[weak]
            date,
            #[weak]
            choose,
            #[weak]
            popover,
            #[strong]
            selected,
            move || {
                let day = date.date();
                choose.set_label(&caption(&day));
                selected.replace(Some(day));
                popover.popdown();
            }
        ),
    ));
    time.append(&choose);
    let clock = gtk::Entry::builder()
        .placeholder_text("HH:MM")
        .width_chars(6)
        .max_width_chars(6)
        .build();
    if let Some(initial) = &suggestion {
        clock.set_text(&format!("{:02}:{:02}", initial.hour(), initial.minute()));
    }
    accessible(&clock, tr!("Uhrzeit"));
    time.append(&clock);
    time.append(&filler());
    time.append(&label(tr!("Dauer")));
    let duration = gtk::SpinButton::with_range(5., 1440., 5.);
    duration.set_numeric(true);
    duration.set_value(30.);
    duration.set_width_chars(3);
    accessible(&duration, tr!("Dauer"));
    time.append(&duration);
    time.append(&label(tr!("Min.")));
    body.append(&time);
    let where_ = row(8);
    where_.append(&label(tr!("Zeitzone")));
    let zone = gtk::Entry::builder()
        .placeholder_text(tr!("Ortszeit"))
        .hexpand(true)
        .build();
    accessible(&zone, tr!("Zeitzone"));
    where_.append(&zone);
    where_.append(&hint(tr!("z. B. UTC+02:00 oder Europe/Berlin")));
    body.append(&where_);
    if let Some(found) = suggestion.and_then(|d| d.format("%d.%m.%Y · %H:%M").ok()) {
        body.append(&hint(&tr!("Zeitangabe gefunden · {0}", found)));
    }
    body.append(&heading(tr!("Zusammenfassung")));
    let preview = editor_view(tr!("Zusammenfassung"));
    preview.buffer().set_text(summary);
    let viewport = scroll(&preview);
    viewport.set_min_content_height(108);
    body.append(&viewport);
    let help = hint(tr!(
        "Die Kalenderdatei enthält nur die angezeigten Angaben. Import in Apple Kalender, Outlook oder Google Kalender. Es wird niemand eingeladen."
    ));
    help.set_max_width_chars(54);
    body.append(&help);
    let actions = row(8);
    actions.append(&dismiss(window, tr!("Abbrechen")));
    actions.append(&filler());
    let save = glib::clone!(
        #[weak]
        window,
        #[weak]
        help,
        #[weak]
        title,
        #[weak]
        preview,
        #[weak]
        owner,
        #[weak]
        zone,
        #[weak]
        clock,
        #[weak]
        duration,
        #[strong]
        app,
        move |format: &'static str| {
            if app.locked() || app.private() || app.busy() || !window.is_visible() {
                return;
            }
            let (Some(d), Some((h, m))) =
                (selected.borrow().clone(), clock_parts(clock.text().trim()))
            else {
                help.set_text(tr!("Wähle ein Datum und gib die Uhrzeit als HH:MM ein."));
                return;
            };
            let Some(zone) = time_zone(&zone.text()) else {
                help.set_text(tr!(
                    "Prüfe die Zeitzone. Beispiele sind UTC+02:00 und Europe/Berlin."
                ));
                return;
            };
            let Some(start) = unique_time(&zone, d.year(), d.month(), d.day_of_month(), h, m)
            else {
                help.set_text(tr!(
                    "Diese Uhrzeit fällt bei der Zeitumstellung aus oder kommt zweimal vor. Wähle eine andere Uhrzeit."
                ));
                return;
            };
            if start.to_unix() <= glib::real_time() / 1_000_000 {
                help.set_text(tr!("Wähle einen zukünftigen Termin."));
                return;
            }
            let name = owner.text();
            let name = name.trim();
            let mut summary = all_text(&preview.buffer());
            if !name.is_empty() {
                summary = format!("{}\n{summary}", tr!("Verantwortlich · {0}", name));
            }
            let data = json!({"title":title.text().as_str(), "description":summary,
                "start":start.to_unix(), "minutes":duration.value_as_int(),"format":format});
            let file = match app.call("calendarDraft", data) {
                Ok(Value::String(data)) => data,
                Err(error) => {
                    app.refresh_issue(Some("WL-CAL-01"));
                    help.set_text(&error);
                    return;
                }
                _ => {
                    app.refresh_issue(Some("WL-CAL-01"));
                    help.set_text(tr!("Der Termin konnte nicht erstellt werden."));
                    return;
                }
            };
            save_file(&app, &window, file, format, true);
        }
    );
    let export = save.clone();
    let mcp = button(tr!("Für MCP sichern …"), move || export("json"));
    mcp.set_tooltip_text(Some(tr!(
        "Ein eingerichteter MCP-Client kann Titel, Zeit, Zusammenfassung und die angegebene Person lesen."
    )));
    actions.append(&mcp);
    actions.append(&primary(tr!("Als .ics sichern …"), move || save("ics")));
    body.append(&actions);
    title.grab_focus();
}

pub(crate) fn export_usage(app: &App) {
    if app.locked() || app.private() || app.busy() {
        return;
    }
    match app.call("usageReport", json!({})) {
        Ok(Value::String(data)) => save_file(app, &app.window(), data, "json", false),
        Err(error) => app.notice(&error),
        _ => app.notice(tr!("Die Datei konnte nicht gesichert werden.")),
    }
}

pub(crate) fn save_file(
    app: &App,
    parent: &impl IsA<gtk::Window>,
    file: String,
    extension: &'static str,
    meeting: bool,
) {
    let window = parent.as_ref().clone();
    let app = app.clone();
    let epoch = app.0.epoch.get();
    let issue_serial = (extension == "txt").then(|| app.0.issue_serial.get());
    glib::spawn_future_local(async move {
        let title = if extension == "txt" {
            tr!("Als Text sichern …")
        } else if extension == "ics" {
            tr!("Kalendereintrag")
        } else if meeting {
            tr!("Für MCP sichern …")
        } else {
            tr!("Zahlen als JSON sichern …")
        };
        let name = if extension == "txt" {
            "Spokello-Diagnose.txt".to_owned()
        } else if meeting {
            format!("Spokello.{extension}")
        } else {
            "Spokello-Stats.json".to_owned()
        };
        let picker = gtk::FileDialog::builder()
            .title(title)
            .initial_name(name)
            .modal(true)
            .build();
        let selected = picker.save_future(Some(&window)).await;
        let stale = || {
            app.locked()
                || !window.is_visible()
                || app.0.epoch.get() != epoch
                || issue_serial
                    .is_some_and(|serial| app.0.issue_serial.get() != serial || app.busy())
                || app.private()
        };
        if stale() {
            return;
        }
        let failed = || {
            if stale() {
                return;
            }
            app.refresh_issue(Some(if meeting { "WL-CAL-01" } else { "WL-STORE-01" }));
            gtk::AlertDialog::builder()
                .message(tr!("Die Datei konnte nicht gesichert werden."))
                .build()
                .show(Some(&window));
        };
        let destination = match selected {
            Ok(f) => f,
            Err(e)
                if e.matches(gtk::DialogError::Dismissed)
                    || e.matches(gtk::DialogError::Cancelled) =>
            {
                return;
            }
            Err(_) => {
                failed();
                return;
            }
        };
        if !destination.is_native()
            || !destination.path().is_some_and(|p| {
                p.extension()
                    .is_some_and(|x| x.eq_ignore_ascii_case(extension))
            })
        {
            gtk::AlertDialog::builder()
                .message(tr!(
                    "Wähle eine lokale Datei mit der Endung .{0}.",
                    extension
                ))
                .build()
                .show(Some(&window));
            return;
        }
        let flags = gio::FileCreateFlags::PRIVATE | gio::FileCreateFlags::REPLACE_DESTINATION;
        if destination
            .replace_contents_future(file.into_bytes(), None, false, flags)
            .await
            .is_err()
        {
            failed();
        } else {
            if meeting || extension == "txt" {
                window.close();
            }
            if !app.locked() {
                app.notice(if extension == "txt" {
                    tr!("Gesichert")
                } else if extension == "ics" {
                    tr!("Kalenderdatei gesichert.")
                } else {
                    tr!("JSON-Datei gesichert.")
                });
            }
        }
    });
}
