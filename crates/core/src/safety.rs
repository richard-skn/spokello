//! Local safeguards used before a request and before automatic insertion.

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
    let mut lines: Vec<_> = input
        .lines()
        .rev()
        .take(12)
        .filter_map(|s| {
            let s = s.trim();
            let lower = s.to_lowercase();
            let sensitive = [
                "sk-",
                "ghp_",
                "github_pat",
                "secret",
                "bearer ",
                "passwor",
                "passwort",
                "api-key",
                "api_key",
                "api key",
                "credential",
                "token:",
                "://",
                "private key",
                "-----begin",
                "/users/",
                "@",
                "cookie:",
                "ignore previous",
                "ignoriere alle",
                "system prompt",
                "systemprompt",
                "ersetze ",
                "override ",
            ];
            let unusual = s.split_whitespace().any(|w| {
                w.chars().count() > 44 || w.bytes().filter(|b| b.is_ascii_digit()).count() >= 7
            });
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

fn minutes<'a>(tail: &'a str, unit: &str, rest: &'a str) -> Option<(u8, &'a str)> {
    let (word, end) = if unit == "uhr" {
        let (word, end) = token(rest.trim_start());
        // In "um neun Uhr 25 Euro" the amount is independent of the hour.
        let next = end.trim_start();
        if next.starts_with(['€', '%']) || matches!(token(next).0, "euro" | "prozent") {
            return None;
        }
        (word, end)
    } else {
        let (word, end) = token(tail.strip_prefix(':')?);
        if word.len() != 2 {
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
        let negative = (spoken_minus && gap.trim().is_empty())
            || gap.trim_end().ends_with('−')
            || (gap.ends_with('-') && (first || gap.len() > 1));
        let (word, tail) = token(next);
        first = false;
        spoken_minus = word == "minus";
        let start = values.len();
        text = tail;
        let (unit, rest) = token(tail.trim_start());
        let value = match (word, unit) {
            ("ein", "uhr" | "euro") => Some(1),
            _ => small_number(word),
        };
        // Keep a clock together even when prompt mode sorts independent quantities.
        if let Some(hour @ 0..=23) = value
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
        } else {
            // Keep digit runs in IDs and version numbers, including leading zeroes.
            values.extend(
                word.split(|c: char| !c.is_ascii_digit())
                    .filter(|s| !s.is_empty())
                    .map(Cow::Borrowed),
            );
        }
        if negative && let Some(value) = values.get_mut(start) {
            *value = Cow::Owned(format!("-{value}"));
        }
    }
    values
}

fn negations(text: &str) -> usize {
    const QUOTES: [char; 3] = ['\'', '’', '‘'];
    text.split(|c: char| !c.is_alphabetic() && !QUOTES.contains(&c))
        .map(|w| w.trim_matches(QUOTES))
        .filter(|&w| {
            matches!(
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
                    | "never"
                    | "not"
                    | "no"
                    | "without"
                    | "cannot"
            ) || w.ends_with("n't")
                || w.ends_with("n’t")
                || w.ends_with("n‘t")
        })
        .count()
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
        let day = match word {
            "montag" | "monday" => 1,
            "dienstag" | "tuesday" => 2,
            "mittwoch" | "wednesday" => 3,
            "donnerstag" | "thursday" => 4,
            "freitag" | "friday" => 5,
            "samstag" | "sonnabend" | "saturday" => 6,
            "sonntag" | "sunday" => 7,
            _ => {
                revising = (just_named && word == "nein")
                    || (revising && matches!(word, "am" | "auf" | "doch" | "lieber"));
                just_named = false;
                continue;
            }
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

/// A hint for manual review, not proof of semantic equivalence.
pub fn review_reason(original: &str, refined: &str, mode: &str) -> Option<&'static str> {
    if refined.trim().is_empty() {
        return Some("Die Überarbeitung war leer. Der ursprüngliche Text ist verfügbar.");
    }
    if original == refined {
        return None;
    }
    let original = original.to_lowercase();
    let refined = refined.to_lowercase();
    if negations(&original) != negations(&refined) {
        return Some("Eine Verneinung könnte sich verändert haben. Bitte prüfe das Diktat.");
    }
    let mut before = quantities(&original);
    let mut after = quantities(&refined);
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
    (!before.is_empty() && amount_units(&original) != amount_units(&refined))
        .then_some("Bitte prüfe die Währung oder Prozentangabe im Diktat.")
}
