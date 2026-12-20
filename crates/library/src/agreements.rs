//! Local review of the original transcript. No summaries, model output, or
//! inferred speaker identities supply evidence. Offsets are UTF-8 byte offsets
//! into this exact input, even when two utterances have the same wording.
use super::*;
use unicode_segmentation::UnicodeSegmentation;

#[derive(Serialize)]
struct Finding<'a> {
    start: usize,
    text: &'a str,
    stamp: &'a str,
    owner: &'a str,
    kind: &'static str,
    state: &'static str,
    #[serde(skip)]
    day: String,
    #[serde(skip)]
    clock: String,
}

fn section(line: &str) -> Option<(&str, &str)> {
    let (stamp, rest) = line.strip_prefix('[')?.split_once(']')?;
    let (minutes, seconds) = stamp.split_once(':')?;
    ((2..=5).contains(&minutes.len())
        && seconds.len() == 2
        && minutes
            .bytes()
            .chain(seconds.bytes())
            .all(|b| b.is_ascii_digit())
        && seconds.parse::<u8>().ok()? < 60)
        .then_some((stamp, rest.trim_start()))
}

fn day(word: &str) -> bool {
    [
        "montag",
        "dienstag",
        "mittwoch",
        "donnerstag",
        "freitag",
        "samstag",
        "sonntag",
        "monday",
        "tuesday",
        "wednesday",
        "thursday",
        "friday",
        "saturday",
        "sunday",
        "heute",
        "morgen",
        "übermorgen",
        "today",
        "tomorrow",
    ]
    .contains(&word)
        || (word.len() >= 8
            && word.split(['.', '-']).count() == 3
            && word
                .split(['.', '-'])
                .all(|p| !p.is_empty() && p.bytes().all(|b| b.is_ascii_digit())))
}

fn tokens(s: &str) -> impl Iterator<Item = &str> {
    s.split_whitespace()
        .map(|w| w.trim_matches(|c: char| !c.is_alphanumeric()))
}

// Comparison only. “Um drei” does not imply 03:00 or 15:00, and a literal
// clock without a date is never sent back as a suggested calendar instant.
fn clock_key(s: &str) -> &str {
    fn hour(word: &str) -> &str {
        word.strip_prefix('0')
            .filter(|rest| rest.starts_with(|c: char| c.is_ascii_digit()))
            .unwrap_or(word)
    }
    let mut words = tokens(s).peekable();
    let mut after_at = false;
    while let Some(word) = words.next() {
        if let Some((h, m)) = word.split_once(':')
            && (1..=2).contains(&h.len())
            && m.len() == 2
            && h.bytes().chain(m.bytes()).all(|b| b.is_ascii_digit())
        {
            return hour(word.strip_suffix(":00").unwrap_or(word));
        }
        if after_at || words.peek() == Some(&"uhr") {
            if word.parse::<u8>().is_ok_and(|n| n < 24) {
                return hour(word);
            }
            if [
                "eins", "zwei", "drei", "vier", "fünf", "sechs", "sieben", "acht", "neun", "zehn",
                "elf", "zwölf", "one", "two", "three", "four", "five", "six", "seven", "eight",
                "nine", "ten", "eleven", "twelve",
            ]
            .contains(&word)
            {
                return word;
            }
        }
        after_at = matches!(word, "um" | "at");
    }
    ""
}

fn declined(s: &str) -> bool {
    if [
        "nicht absagen",
        "nicht abgesagt",
        "nicht streichen",
        "not cancelled",
        "not canceled",
    ]
    .iter()
    .any(|cue| s.contains(cue))
    {
        return false;
    }
    [
        "geht nicht",
        "geht doch nicht",
        "passt nicht",
        "passt doch nicht",
        "kann nicht",
        "kann doch nicht",
        "fällt aus",
        "findet nicht statt",
        "abgesagt",
        "absagen",
        "streichen",
        "entfällt",
        "nicht mehr nötig",
        "cancelled",
        "canceled",
        "doesn't work",
        "doesn’t work",
        "won't work",
        "won’t work",
        "can't make it",
    ]
    .iter()
    .any(|cue| s.contains(cue))
}

fn task_owner(text: &str) -> Option<&str> {
    // Only suggest a literal single name in an explicit grammatical position.
    let mut words = text.split_whitespace();
    let name = words.next()?;
    let verb = normalized(words.next()?);
    if ![
        "übernimmt",
        "schickt",
        "sendet",
        "prüft",
        "erstellt",
        "liefert",
        "kümmert",
        "bereitet",
        "will",
        "sends",
        "prepares",
    ]
    .contains(&verb.as_str())
        || name.len() > 64
        || !name.starts_with(char::is_uppercase)
        || !name.chars().all(|c| c.is_alphabetic() || c == '-')
    {
        return None;
    }
    let key = normalized(name);
    if day(&key)
        || [
            "ich", "du", "er", "sie", "wir", "ihr", "es", "das", "wer", "man", "bitte", "dann",
            "danach", "jetzt", "i", "you", "we", "he", "she", "they", "it", "who", "this", "that",
            "meeting", "termin", "niemand", "jemand", "jeder", "everyone", "someone",
        ]
        .contains(&key.as_str())
    {
        return None;
    }
    Some(name)
}

fn classify<'a>(
    source: &str,
    text: &'a str,
    stamp: &'a str,
    items: &mut Vec<Finding<'a>>,
    option: bool,
) {
    if text.is_empty() {
        return;
    }
    let s = normalized(text);
    let mut days = tokens(&s).filter(|word| day(word));
    let date = days.next().unwrap_or_default();
    let clock = clock_key(&s);
    let timed = !clock.is_empty();
    let action = text.split_once([':', '：']).filter(|(label, _)| {
        [
            "aufgabe",
            "nächster schritt",
            "to-do",
            "todo",
            "task",
            "action item",
            "next step",
            "tarea",
            "à faire",
            "tâche",
            "compito",
            "tarefa",
            "任务",
            "待办",
            "タスク",
        ]
        .contains(&normalized(label).as_str())
    });
    let owner = task_owner(action.map_or(text, |(_, detail)| detail.trim_start()));
    let cancelled = declined(&s);
    let task = action.is_some()
        || owner.is_some()
        || cancelled && tokens(&s).any(|w| matches!(w, "aufgabe" | "task"))
        || [
            "ich übernehme ",
            "ich kümmere mich ",
            "ich schicke ",
            "ich sende ",
            "ich prüfe ",
            "ich erstelle ",
            "wir erledigen ",
            "i will ",
            "i'll ",
            "i’ll ",
            "me encargo de ",
            "je m'occupe de ",
            "mi occupo di ",
            "vou cuidar de ",
            "我负责",
        ]
        .iter()
        .any(|cue| s.starts_with(cue));
    let moved = [
        "stattdessen",
        "verschieben",
        "verschoben",
        "instead",
        "reschedule",
        "moved to",
    ]
    .iter()
    .any(|cue| s.contains(cue));
    let changed = moved || s.contains("lieber ") || s.contains("alternativ");
    let meeting = tokens(&s).any(|word| {
        [
            "termin",
            "folgetermin",
            "treffen",
            "meeting",
            "call",
            "verabredung",
            "meet",
            "appointment",
            "rendez-vous",
            "reunión",
            "riunione",
            "reunião",
        ]
        .contains(&word)
    }) || s.contains("wir sehen uns")
        || s.contains("wir sprechen uns");
    // A farewell or a reference to the meeting itself is not a competing
    // invitation. Withdrawals may legitimately omit both date and time.
    let appointment = meeting && (!date.is_empty() || timed || cancelled || changed)
        || !date.is_empty() && (timed || cancelled || changed || s.contains(" at "));
    let retraction =
        cancelled && (timed || s.starts_with("abgesagt") || s.starts_with("cancelled"));
    if !(task || appointment || option || changed && timed || retraction) {
        return;
    }
    let kind = if task { "task" } else { "appointment" };
    let mut state = "possible";
    let alternative = option
        || s.contains(" oder ")
        || s.contains(" or ")
        || days.next().is_some()
        || s.ends_with('?')
        || s.contains("vielleicht")
        || s.contains("maybe")
        || s.contains(" nicht ")
        || s.contains(" not ");
    if cancelled || changed {
        // A weekday objection applies to the proposals for this day only.
        // For an unqualified cancellation, check the latest related item.
        let mut linked = false;
        for prior in items.iter_mut().rev().filter(|p| {
            p.kind == kind
                && !matches!(p.state, "cancelled" | "withdrawn")
                && (changed || date.is_empty() || p.day == date)
                && (changed || !timed || p.clock == clock)
        }) {
            linked = true;
            prior.state = if cancelled || moved {
                "withdrawn"
            } else {
                "review"
            };
            if task || !cancelled || date.is_empty() || timed {
                break;
            }
        }
        if !linked && !appointment && !task && !option && !timed {
            return;
        }
        state = if cancelled || moved && date.is_empty() && !timed {
            "cancelled"
        } else {
            "review"
        };
    } else if alternative {
        state = "review";
    }
    items.push(Finding {
        start: text.as_ptr() as usize - source.as_ptr() as usize,
        text,
        stamp,
        owner: owner.unwrap_or_default(),
        kind,
        state,
        day: date.to_owned(),
        clock: clock.to_owned(),
    });
}

pub(super) fn find(v: &Value) -> DbResult<Value> {
    let source = required(v, "text", MAX_TEXT)?;
    let mut items = Vec::new();
    let mut stamp = "";
    let mut truncated = false;
    'lines: for line in source.lines() {
        let mut line = line.trim();
        if let Some((at, rest)) = section(line) {
            stamp = at;
            line = rest;
        } else if line.is_empty() || line.starts_with('[') {
            stamp = "";
            if let Some((prefix, rest)) = line.split_once(']')
                && prefix.starts_with('[')
                && prefix.contains(':')
                && prefix[1..].bytes().all(|b| b.is_ascii_digit() || b == b':')
            {
                line = rest.trim_start();
            }
        }
        for sentence in line.unicode_sentences().flat_map(|s| s.split(';')) {
            if items.len() >= 64 {
                truncated = true;
                break 'lines;
            }
            let text = sentence
                .trim()
                .trim_start_matches(['•', '-', '–'])
                .trim_start();
            if text.len() > 4096 {
                truncated = true;
                continue;
            }
            let separator = [" oder ", " or "].into_iter().find(|sep| {
                text.contains(*sep)
                    && text.split(*sep).all(|part| {
                        let value = normalized(part);
                        tokens(&value).any(day) || !clock_key(&value).is_empty()
                    })
            });
            if let Some(sep) = separator {
                let mut shared_day = String::new();
                for option in text.split(sep) {
                    if items.len() >= 64 {
                        truncated = true;
                        break 'lines;
                    }
                    let before = items.len();
                    classify(source, option.trim(), stamp, &mut items, true);
                    if let Some(item) = items.get_mut(before) {
                        // “Freitag um 10 oder um 11”: a later retraction of
                        // Friday applies to both. Do not infer an export date.
                        if item.day.is_empty() {
                            item.day.clone_from(&shared_day);
                        } else {
                            shared_day.clone_from(&item.day);
                        }
                    }
                }
            } else if let Some((first, next)) = text.split_once(',')
                && (declined(&normalized(first)) || declined(&normalized(next)))
            {
                classify(source, first.trim(), stamp, &mut items, false);
                if items.len() >= 64 {
                    truncated = true;
                    break 'lines;
                }
                classify(source, next.trim(), stamp, &mut items, false);
            } else {
                classify(source, text, stamp, &mut items, false);
            }
        }
    }
    // Do not silently pick between several proposals or prefill from an
    // incomplete scan, even if a platform detector finds a plausible date.
    let multiple = items
        .iter()
        .filter(|p| p.kind == "appointment" && !matches!(p.state, "cancelled" | "withdrawn"))
        .count()
        > 1;
    for item in &mut items {
        if item.state == "possible" && (truncated || multiple && item.kind == "appointment") {
            item.state = "review";
        }
    }
    Ok(json!({"items":items, "truncated":truncated}))
}
