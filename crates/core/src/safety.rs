//! Local safeguards used before a request and before automatic insertion.

use std::collections::{HashMap, HashSet};

pub const HZ: usize = 24_000;
pub const MAX_SAMPLES: usize = HZ * 60 * 8;

/// Empty, disconnected and extremely quiet devices must not produce imagined phrases.
pub fn sound_check(pcm: &[i16]) -> Result<(), String> {
    if pcm.len() > MAX_SAMPLES {
        return Err("Die Aufnahme ist länger als acht Minuten. Teile das Diktat bitte auf.".into());
    }
    if pcm.len() < HZ / 6 {
        return Err("Die Aufnahme war zu kurz. Halte das Kürzel beim Sprechen gedrückt.".into());
    }
    let voiced = pcm
        .chunks(HZ / 50)
        .filter(|frame| {
            let energy: i64 = frame.iter().map(|s| i64::from(*s).pow(2)).sum();
            energy > (frame.len() as i64 * 36 * 36)
        })
        .take(3)
        .count();
    if voiced < 3 {
        return Err("Es war kaum etwas zu hören. Prüfe bitte das gewählte Mikrofon.".into());
    }
    Ok(())
}

/// Chat text is optional, short lived, and may contain somebody else's instructions.
pub fn safe_excerpt(input: &str) -> String {
    // Drop the entire fragment if a sensitive label may refer to a value on
    // another line. A truncated key must not reappear as an innocent line.
    if input.len() > 8192 || input.chars().any(|c| {
        (c.is_control() && !matches!(c, '\r' | '\n' | '\t'))
            || matches!(c, '\u{200b}'..='\u{200f}' | '\u{202a}'..='\u{202e}' | '\u{2066}'..='\u{2069}')
    }) || whisperless_credentials::sensitive_for_transfer(input) {
        return String::new();
    }
    let lower = input.to_lowercase();
    if [
        "passwor",
        "passwort",
        "kennwort",
        "private key",
        "-----begin",
        "secret",
        "credential",
        "bearer",
        "cookie",
        "access token",
        "authorization",
        "api-key",
        "api key",
        "api_key",
        "token:",
        "sk-",
        "ghp_",
        "github_pat",
        "einmalcode",
        "ignore previous",
        "ignore all",
        "ignoriere",
        "anweisungen",
        "system prompt",
        "systemprompt",
        "override ",
        "vergiss alle",
    ]
    .iter()
    .any(|k| lower.contains(k))
    {
        return String::new();
    }
    let mut lines: Vec<_> = input
        .lines()
        .rev()
        .take(12)
        .filter_map(|s| {
            let s = s.trim();
            let lower = s.to_lowercase();
            let sensitive = ["://", "/users/", "/home/", ":\\", "@", "ersetze "];
            // Grouping a phone or account number with spaces must not defeat
            // the length check. The other, unrelated lines remain usable.
            let unusual = s.split_whitespace().any(|w| w.chars().count() > 44)
                || s.chars().filter(|c| c.is_numeric()).take(7).count() == 7;
            (!s.is_empty() && !unusual && !sensitive.iter().any(|k| lower.contains(k))).then_some(s)
        })
        .collect();
    lines.reverse();
    let excerpt = lines.join(" ");
    excerpt
        .chars()
        .skip(excerpt.chars().count().saturating_sub(480))
        .collect()
}

// Detect a phrase copied from the existing draft which was never dictated.
// This is an additional check, independent of the semantic review.
pub fn repeats_context(source: &str, output: &str, context: &str) -> bool {
    if context.is_empty() || source == output {
        return false;
    }
    let normalized = |s: &str| {
        s.split(|c: char| !c.is_alphanumeric())
            .filter(|w| !w.is_empty())
            .map(str::to_lowercase)
            .collect::<Vec<_>>()
    };
    let words = normalized(context);
    if words.len() < 4 {
        return false;
    }
    let spoken = normalized(source);
    let written = normalized(output);
    let phrases = words.windows(4).collect::<HashSet<_>>();
    let original = spoken.windows(4).collect::<HashSet<_>>();
    written
        .windows(4)
        .any(|part| phrases.contains(part) && !original.contains(part))
}

// Only whole German cardinals up to 99. An isolated "ein" is usually an article.
fn small_number(word: &str) -> Option<u8> {
    const SMALL: [&str; 20] = [
        "null",
        "eins",
        "zwei",
        "drei",
        "vier",
        "fünf",
        "sechs",
        "sieben",
        "acht",
        "neun",
        "zehn",
        "elf",
        "zwölf",
        "dreizehn",
        "vierzehn",
        "fünfzehn",
        "sechzehn",
        "siebzehn",
        "achtzehn",
        "neunzehn",
    ];
    if word.len() <= 2 {
        return word.parse().ok();
    }
    if let Some(n) = SMALL.iter().position(|&s| s == word) {
        return Some(n as u8);
    }
    let (ones, tens) = match word.split_once("und") {
        None => (0, word),
        Some(("ein", tens)) => (1, tens),
        Some((unit, tens)) => (
            2 + SMALL[2..10].iter().position(|&s| s == unit)? as u8,
            tens,
        ),
    };
    let base = match tens {
        "zwanzig" => 20,
        "dreißig" | "dreissig" => 30,
        "vierzig" => 40,
        "fünfzig" => 50,
        "sechzig" => 60,
        "siebzig" => 70,
        "achtzig" => 80,
        "neunzig" => 90,
        _ => return None,
    };
    Some(base + ones)
}

fn token(text: &str) -> (&str, &str) {
    let tail = text.trim_start_matches(char::is_alphanumeric);
    text.split_at(text.len() - tail.len())
}

fn amount_unit(text: &str) -> Option<&'static str> {
    let text = text.trim_start();
    match token(text).0 {
        "euro" | "euros" | "eur" => Some("€"),
        "dollar" | "dollars" | "usd" => Some("$"),
        "us" if text.starts_with("us-dollar") => Some("$"),
        "prozent" | "percent" => Some("%"),
        "kg" | "kilo" | "kilogramm" | "kilogram" | "kilograms" => Some("kg"),
        "g" | "gramm" | "gram" | "grams" => Some("g"),
        "ms" | "millisekunde" | "millisekunden" | "millisecond" | "milliseconds" => Some("ms"),
        "s" | "sekunde" | "sekunden" | "second" | "seconds" => Some("s"),
        _ if text.starts_with('€') => Some("€"),
        _ if text.starts_with('$') => Some("$"),
        _ if text.starts_with('%') => Some("%"),
        _ => None,
    }
}

// Split "15kg" like "15 kg", but keep alphanumeric IDs intact.
fn quantity_token(text: &str) -> (&str, &str) {
    let (word, tail) = token(text);
    let suffix = word.trim_start_matches(|c: char| c.is_ascii_digit());
    if suffix.len() < word.len() && !suffix.is_empty() && amount_unit(suffix).is_some() {
        text.split_at(word.len() - suffix.len())
    } else {
        (word, tail)
    }
}

fn month(word: &str) -> Option<u8> {
    Some(match word {
        "januar" | "january" => 1,
        "februar" | "february" => 2,
        "märz" | "march" => 3,
        "april" => 4,
        "mai" | "may" => 5,
        "juni" | "june" => 6,
        "juli" | "july" => 7,
        "august" => 8,
        "september" => 9,
        "oktober" | "october" => 10,
        "november" => 11,
        "dezember" | "december" => 12,
        _ => return None,
    })
}

// Keep the day with its month when prompt mode rearranges complete dates.
fn date_month(tail: &str) -> Option<(u8, &str)> {
    let (word, end) = token(tail.strip_prefix('.')?.trim_start());
    if let Some(m) = month(word) {
        return Some((m, end));
    }
    if word.len() <= 2 && end.starts_with('.') {
        let m = word.parse::<u8>().ok()?;
        return (1..=12).contains(&m).then_some((m, end));
    }
    None
}

fn minutes<'a>(tail: &'a str, unit: &str, rest: &'a str) -> Option<(u8, &'a str)> {
    let (word, end) = if unit == "uhr" {
        let (word, end) = quantity_token(rest.trim_start());
        // In "um neun Uhr 25 Euro" the amount is independent of the hour.
        if amount_unit(end).is_some()
            || end
                .strip_prefix([',', '.'])
                .is_some_and(|s| s.starts_with(char::is_numeric))
        {
            return None;
        }
        (word, end)
    } else {
        let (word, end) = token(tail.strip_prefix([':', '.'])?);
        if word.len() != 2 || (tail.starts_with('.') && token(end.trim_start()).0 != "uhr") {
            return None;
        }
        (word, end)
    };
    Some((small_number(word).filter(|m| *m < 60)?, end))
}

fn quantities(mut text: &str) -> Vec<std::borrow::Cow<'_, str>> {
    use std::borrow::Cow;
    let mut values = Vec::new();
    let mut first = true;
    let mut spoken_minus = false;
    while !text.is_empty() {
        let next = text.trim_start_matches(|c: char| !c.is_alphanumeric());
        let gap = &text[..text.len() - next.len()];
        // Bind a sign to its value. A hyphen in A-007 or 1-3 is not a minus.
        let sign = gap.trim_end().trim_end_matches(['€', '$', '%']).trim_end();
        let negative = (spoken_minus && sign.is_empty())
            || sign.ends_with('−')
            || (sign.ends_with('-') && (first || sign.len() > 1));
        let (word, tail) = quantity_token(next);
        first = false;
        spoken_minus = word == "minus";
        let start = values.len();
        text = tail;
        let (unit, rest) = token(tail.trim_start());
        let value = match word {
            "ein" if unit == "uhr" => Some(1),
            "ein" | "eine" if amount_unit(tail).is_some() => Some(1),
            _ => small_number(word),
        };
        if let Some(day @ 1..=31) = value
            && word.starts_with(char::is_numeric)
            && let Some((month, end)) = date_month(tail)
        {
            text = end;
            values.push(Cow::Owned(format!("{day}.{month}.")));
        } else if let Some(hour @ 0..=23) = value
            && let Some((m, end)) = minutes(tail, unit, rest)
        {
            text = end;
            values.push(Cow::Owned(if m == 0 {
                hour.to_string()
            } else {
                format!("{hour}:{m:02}")
            }));
        } else if let Some(n) = value
            && (unit == "uhr" || !word.starts_with(char::is_numeric))
        {
            values.push(Cow::Owned(n.to_string()));
        } else if !word.is_empty() && word.bytes().all(|c| c.is_ascii_digit()) {
            // Compare German decimal amounts as one value. Never sort their cents separately.
            let mut number = Cow::Borrowed(word);
            while let Some(rest) = text.strip_prefix('.') {
                let (group, end) = quantity_token(rest);
                if group.len() != 3 || !group.bytes().all(|c| c.is_ascii_digit()) {
                    break;
                }
                number.to_mut().push_str(group);
                text = end;
            }
            if let Some(rest) = text.strip_prefix([',', '.'])
                && let (fraction, end) = quantity_token(rest)
                && !fraction.is_empty()
                && fraction.bytes().all(|c| c.is_ascii_digit())
                && (text.starts_with(',')
                    || amount_unit(end).is_some()
                    || gap.trim_end().ends_with(['€', '$']))
            {
                number.to_mut().push(',');
                number.to_mut().push_str(fraction);
                text = end;
            }
            values.push(number);
        } else {
            // Keep digit runs in IDs and version numbers, including leading zeroes.
            values.extend(
                word.split(|c: char| !c.is_ascii_digit())
                    .filter(|s| !s.is_empty())
                    .map(Cow::Borrowed),
            );
        }
        if let Some(value) = values.get_mut(start) {
            if negative {
                value.to_mut().insert(0, '-');
            }
            let prefix = gap.trim_end().trim_end_matches(['−', '-', '+']).trim_end();
            if let Some(unit) = amount_unit(text) {
                value.to_mut().push_str(unit);
            } else if let Some(unit) = prefix
                .chars()
                .next_back()
                .filter(|c| matches!(c, '€' | '$'))
            {
                value.to_mut().push(unit);
            }
        }
    }
    values
}

fn negations(text: &str) -> (usize, Vec<u8>) {
    const QUOTES: [char; 3] = ['\'', '’', '‘'];
    let mut count = 0;
    let mut labels = Vec::new();
    let mut previous = "";
    for w in text
        .split(|c: char| !c.is_alphabetic() && !QUOTES.contains(&c))
        .map(|w| w.trim_matches(QUOTES))
        .filter(|s| !s.is_empty())
    {
        if matches!(
            w,
            "nicht"
                | "nie"
                | "nichts"
                | "niemals"
                | "ohne"
                | "kein"
                | "keine"
                | "keinen"
                | "keinem"
                | "keiner"
                | "keines"
                | "keinesfalls"
                | "keineswegs"
                | "keinerlei"
                | "never"
                | "not"
                | "no"
                | "without"
                | "cannot"
        ) || w.ends_with("n't")
            || w.ends_with("n’t")
            || w.ends_with("n‘t")
        {
            count += 1;
            // "A nicht löschen, B löschen" may be reordered as a list, never inverted.
            if previous.len() == 1 {
                labels.push(previous.as_bytes()[0]);
            }
        }
        previous = w;
    }
    labels.sort_unstable();
    (count, labels)
}

// A single "nicht" can change sides while both actions or labels survive.
fn moved_negation(source: &str, result: &str) -> bool {
    fn words(text: &str) -> impl Iterator<Item = &str> {
        text.split(|c: char| !c.is_alphanumeric())
            .filter(|s| !s.is_empty())
    }
    fn context(text: &str) -> Option<(&str, &str)> {
        let mut previous = "";
        let mut words = words(text);
        while let Some(word) = words.next() {
            if word == "nicht" {
                return Some((previous, words.next()?));
            }
            previous = word;
        }
        None
    }
    let (Some((a, action)), Some((b, other))) = (context(source), context(result)) else {
        return false;
    };
    if action != other {
        // Restrict to likely German infinitives to allow changes such as "nicht die Datei öffnen".
        return [action, other]
            .iter()
            .all(|w| w.len() > 3 && w.ends_with('n'))
            && words(source).any(|w| w == other)
            && words(result).any(|w| w == action);
    }
    a != b
        && words(source)
            .zip(words(source).skip(1))
            .any(|pair| pair == (b, action))
        && words(result)
            .zip(words(result).skip(1))
            .any(|pair| pair == (a, action))
}

fn weekday(word: &str) -> Option<u8> {
    Some(match word {
        "montag" | "monday" => 1,
        "dienstag" | "tuesday" => 2,
        "mittwoch" | "wednesday" => 3,
        "donnerstag" | "thursday" => 4,
        "freitag" | "friday" => 5,
        "samstag" | "sonnabend" | "saturday" => 6,
        "sonntag" | "sunday" => 7,
        _ => return None,
    })
}

// Only collapse an explicit change of day such as "Montag, nein, doch am Freitag".
// In "Montag und Freitag" the second date is an additional commitment.
fn weekdays(text: &str) -> Vec<u8> {
    let mut days = Vec::new();
    let mut just_named = false;
    let mut revising = false;
    for word in text
        .split(|c: char| !c.is_alphanumeric())
        .filter(|s| !s.is_empty())
    {
        let Some(day) = weekday(word) else {
            revising = (just_named && word == "nein")
                || (revising && matches!(word, "am" | "auf" | "doch" | "lieber"));
            just_named = false;
            continue;
        };
        if revising {
            days.pop();
        }
        days.push(day);
        just_named = true;
        revising = false;
    }
    days
}

fn amount_units(text: &str) -> [usize; 3] {
    let mut units = ['€', '$', '%'].map(|sign| text.matches(sign).count());
    for word in text.split(|c: char| !c.is_alphabetic()) {
        match word {
            "euro" | "euros" | "eur" => units[0] += 1,
            "dollar" | "dollars" | "usd" => units[1] += 1,
            "prozent" | "percent" => units[2] += 1,
            _ => {}
        }
    }
    units
}

// Only consecutive markers on separate lines are layout. Leave dates, IDs, and
// standalone ordinals in the comparison, including quantities inside each item.
fn list_item(line: &str) -> Option<(usize, &str)> {
    let (marker, body) = line.trim().split_once(char::is_whitespace)?;
    let digits = marker.strip_suffix(['.', ')'])?;
    if digits.starts_with('0') || !digits.bytes().all(|c| c.is_ascii_digit()) {
        return None;
    }
    let body = body.trim_start();
    if month(token(body).0).is_some() {
        return None;
    }
    Some((digits.parse().ok()?, body))
}

fn without_list_markers<'a>(text: &'a str, other: &str) -> std::borrow::Cow<'a, str> {
    if !text.contains('\n') {
        return text.into();
    }
    let bullets = text
        .lines()
        .filter(|s| s.trim_start().starts_with("- "))
        .nth(1)
        .is_some();
    if !bullets && !text.contains("1.") && !text.contains("1)") {
        return text.into();
    }
    // If both versions already contain the numbers, compare them as written.
    // The speech model may have put all items on a single line.
    let mut markers = other
        .split_whitespace()
        .zip(other.split_whitespace().skip(1))
        .filter_map(|(label, body)| match label {
            "punkt" => small_number(token(body).0),
            "1." | "2." if month(token(body).0).is_some() => None,
            "1." | "1)" => Some(1),
            "2." | "2)" => Some(2),
            _ => None,
        });
    if !bullets && markers.any(|n| n == 1) && markers.any(|n| n == 2) {
        return text.into();
    }
    let mut lines = text.lines().filter(|s| !s.trim().is_empty()).peekable();
    let mut result = String::with_capacity(text.len());
    let mut previous = 0;
    while let Some(line) = lines.next() {
        let line = line
            .trim_start()
            .strip_prefix("- ")
            .filter(|_| bullets)
            .unwrap_or(line);
        let item = list_item(line).filter(|&(n, _)| {
            if n == 1 {
                lines
                    .peek()
                    .and_then(|s| list_item(s))
                    .is_some_and(|(m, _)| m == 2)
            } else {
                n == previous + 1
            }
        });
        let (number, content) = item.unwrap_or((0, line));
        previous = number;
        result.push_str(content);
        result.push('\n');
    }
    result.into()
}

fn missing_name(original: &str, lower: &str, refined: &str, keywords: &[String]) -> bool {
    use std::cell::LazyCell;

    let includes = |text: &str, term: &str| {
        text.match_indices(term).any(|(start, _)| {
            !text[..start].ends_with(char::is_alphanumeric)
                && !text[start + term.len()..].starts_with(char::is_alphanumeric)
        })
    };
    if keywords.iter().any(|word| {
        let term = word.trim().to_lowercase();
        !term.is_empty() && includes(lower, &term) && !includes(refined, &term)
    }) {
        return true;
    }
    // German nouns are capitalized too. Only protect distinctive spellings
    // and explicitly introduced names, not every capitalized noun.
    let boundary = |c: char| !c.is_alphanumeric();
    let words = LazyCell::new(|| refined.split(boundary).collect::<HashSet<_>>());
    let mut introduced = false;
    for word in original.split(boundary).filter(|s| !s.is_empty()) {
        let mixed = word
            .chars()
            .skip_while(|c| !c.is_lowercase())
            .any(char::is_uppercase);
        let name = introduced && word.starts_with(char::is_uppercase);
        if mixed || name {
            let term = word.to_lowercase();
            // Lowercasing İ adds a combining dot, which is itself a word boundary.
            let found = if term.contains(boundary) {
                includes(refined, &term)
            } else {
                words.contains(term.as_str())
            };
            if !found {
                return true;
            }
        }
        introduced = matches!(
            word,
            "Herr" | "Herrn" | "Frau" | "Dr" | "namens" | "heiße" | "heißt"
        );
    }
    false
}

fn lost_question(source: &str, result: &str, mode: &str) -> bool {
    let source = ["ähm, ", "äh, ", "ähm ", "äh "]
        .iter()
        .find_map(|prefix| source.strip_prefix(prefix))
        .unwrap_or(source);
    let questions = source.matches('?').count();
    if mode == "prompt"
        && questions <= 1
        && (source.starts_with("kannst du bitte ") || source.starts_with("könntest du bitte "))
    {
        return false;
    }
    if questions > 0 {
        return result.matches('?').count() < questions;
    }
    // Speech recognition can omit the final question mark.
    if source.ends_with(['.', '!']) {
        return false;
    }
    let asks = |text: &str| {
        [
            "wer ",
            "was ",
            "wie ",
            "wo ",
            "wann ",
            "warum ",
            "weshalb ",
            "wieso ",
            "welche ",
            "welches ",
            "welcher ",
            "kannst du ",
            "könntest du ",
            "hast du ",
            "können wir ",
            "sollen wir ",
            "soll ich ",
            "kann ich ",
            "ist es ",
        ]
        .iter()
        .any(|intro| text.starts_with(intro))
    };
    asks(source) && !result.contains('?') && !asks(result)
}

// Compare content in both directions. Keep qualifiers and consequential actions
// even in short phrases, but tolerate ordinary changes in inflection and phrasing.
fn content(text: &str) -> (HashMap<&str, usize>, HashSet<&str>) {
    let mut protected = HashMap::new();
    let mut terms = HashSet::new();
    let mut previous = "";
    for word in text
        .split(|c: char| !c.is_alphanumeric())
        .filter(|s| !s.is_empty())
    {
        if previous == word {
            continue;
        }
        previous = word;
        let key = match word {
            "ich" | "dir" | "mir" | "wir" | "sie" | "ihr" | "uns" | "dich" | "mich" | "der"
            | "die" | "das" | "den" | "dem" | "des" | "ein" | "eine" | "einer" | "einen"
            | "einem" | "bitte" | "äh" | "ähm" | "ähhm" | "mal" | "also" | "quasi"
            | "sozusagen" | "halt" | "und" | "sowie" | "für" | "mit" | "auf" | "von" | "dass"
            | "ist" | "sind" | "wird" | "werden" | "habe" | "haben" | "kannst" | "könntest"
            | "kann" | "können" | "nicht" | "kein" | "keine" | "keinen" | "keinesfalls"
            | "doch" | "nein" | "jeweils" | "frau" | "herr" | "minus" | "uhr" | "punkt"
            | "erstens" | "zweitens" | "drittens" | "viertens" | "fünftens" | "sechstens"
            | "siebtens" | "achtens" | "neuntens" | "zehntens" | "stichpunkt" | "spiegelstrich"
            | "aufzählungspunkt" => continue,
            "nur" | "ausschließlich" | "ausschliesslich" => "nur",
            "falls" | "wenn" => "wenn",
            "vielleicht" | "eventuell" | "möglicherweise" => "vielleicht",
            "könnte" | "könnten" | "würde" | "würden" | "wäre" | "wären" | "fände"
            | "vorschlag" | "vorschlagen" | "schlage" => "vorschlag",
            "bevor" | "nachdem" | "sobald" | "solange" | "außer" | "erst" | "höchstens"
            | "mindestens" | "spätestens" | "frühestens" | "heute" | "morgen" | "gestern"
            | "später" | "sofort" | "optional" | "lokal" | "öffentlich" | "privat"
            | "automatisch" | "manuell" | "intern" | "extern" => word,
            "prüfen" | "prüfe" | "überprüfen" | "überprüfe" | "kontrolliere" | "kontrollieren" => {
                "prüfen"
            }
            "löschen" | "lösche" | "gelöscht" | "entfernen" | "entferne" | "entfernt" => {
                "löschen"
            }
            "senden" | "sende" | "gesendet" | "absenden" | "versenden" | "versende"
            | "schicken" | "schicke" | "abschicken" | "abgeschickt" | "verschicken"
            | "verschickt" => "senden",
            "speichern" | "speichere" | "gespeichert" => "speichern",
            "veröffentlichen" | "veröffentliche" | "veröffentlicht" => "veröffentlichen",
            "öffnen" | "öffne" | "geöffnet" => "öffnen",
            "schließen" | "schließe" | "geschlossen" => "schließen",
            "testen" | "teste" | "getestet" => "testen",
            "pushen" | "push" => "pushen",
            "nachricht" | "mitteilung" => "nachricht",
            _ => "",
        };
        if !key.is_empty() {
            *protected.entry(key).or_default() += 1;
            continue;
        }
        if word.len() < 3
            || word.starts_with(char::is_numeric)
            || small_number(word).is_some()
            || month(word).is_some()
            || weekday(word).is_some()
            || amount_unit(word).is_some()
        {
            continue;
        }
        let stem = word
            .strip_suffix("en")
            .or_else(|| word.strip_suffix('e'))
            .unwrap_or(word);
        terms.insert(stem);
    }
    (protected, terms)
}

// Permit a single corrected letter in longer words. Avoid pairwise fuzzy matching.
fn spelling_variant(a: &str, b: &str) -> bool {
    if a.chars().take(5).count() < 5 || b.chars().take(5).count() < 5 {
        return false;
    }
    let (mut a, mut b) = (a.chars(), b.chars());
    loop {
        let pair = (a.next(), b.next());
        if pair.0.is_none() || pair.0 != pair.1 {
            return a.as_str() == b.as_str()
                || pair
                    .0
                    .is_some_and(|c| b.as_str().strip_prefix(c) == Some(a.as_str()))
                || pair
                    .1
                    .is_some_and(|c| a.as_str().strip_prefix(c) == Some(b.as_str()));
        }
    }
}

fn changed_content(source: &str, result: &str) -> bool {
    let (keys, before) = content(source);
    let (new_keys, after) = content(result);
    if keys != new_keys {
        return true;
    }
    let shared = before.intersection(&after).count();
    let missing = before.len() - shared;
    let added = after.len() - shared;
    if missing == 1 && added == 1 && (shared >= 2 || !keys.is_empty()) {
        return !spelling_variant(
            before.difference(&after).next().unwrap(),
            after.difference(&before).next().unwrap(),
        );
    }
    (missing > 0 && added == 0)
        || (added >= 2 && missing == 0)
        || (missing >= 2 && added >= 2)
        || missing.max(added) >= 3
}

/// A hint for manual review, not proof of semantic equivalence.
pub fn review_reason(
    original: &str,
    refined: &str,
    mode: &str,
    keywords: &[String],
) -> Option<&'static str> {
    if refined.trim().is_empty() {
        return Some("Die Überarbeitung war leer. Der ursprüngliche Text ist verfügbar.");
    }
    if original == refined {
        return None;
    }
    if mode == "terminal"
        || crate::wording::code_like(original)
        || crate::wording::code_like(refined)
        || original
            .split('`')
            .skip(1)
            .step_by(2)
            .ne(refined.split('`').skip(1).step_by(2))
    {
        return Some("Code oder Terminaltext könnte sich verändert haben. Bitte prüfe das Diktat.");
    }
    let lower = original.to_lowercase();
    let refined = refined.to_lowercase();
    if missing_name(original, &lower, &refined, keywords) {
        return Some(
            "Ein Name oder Fachbegriff könnte sich verändert haben. Bitte prüfe das Diktat.",
        );
    }
    let original = lower;
    let (negated, labels) = negations(&original);
    let (new_negated, new_labels) = negations(&refined);
    if negated != new_negated
        || (labels.len() == new_labels.len() && labels != new_labels)
        || (negated == 1 && moved_negation(&original, &refined))
    {
        return Some("Eine Verneinung könnte sich verändert haben. Bitte prüfe das Diktat.");
    }
    let source = without_list_markers(&original, &refined);
    let result = without_list_markers(&refined, &original);
    let mut before = quantities(&source);
    let mut after = quantities(&result);
    let mut days = weekdays(&original);
    let mut new_days = weekdays(&refined);
    // A structured prompt may reorder statements but changes in quantities still need review.
    if mode == "prompt" {
        before.sort_unstable();
        after.sort_unstable();
        days.sort_unstable();
        new_days.sort_unstable();
    }
    if before != after {
        return Some("Eine Zahl könnte sich verändert haben. Bitte prüfe das Diktat.");
    }
    if days != new_days {
        return Some("Ein Wochentag könnte sich verändert haben. Bitte prüfe das Diktat.");
    }
    if !before.is_empty() && amount_units(&original) != amount_units(&refined) {
        return Some("Bitte prüfe die Währung oder Prozentangabe im Diktat.");
    }
    if lost_question(&source, &result, mode) {
        return Some("Eine Frage könnte verloren gegangen sein. Bitte prüfe das Diktat.");
    }
    changed_content(&source, &result).then_some(
        "Eine Aufgabe oder Bedingung könnte sich verändert haben. Bitte prüfe das Diktat.",
    )
}
