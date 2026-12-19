//! A conservative typesetter for prose left unstructured by the model.
//! Only layout, not generated facts, can survive a rejected rewrite.
use std::borrow::Cow;

const ORDINALS: [&str; 10] = [
    "erstens",
    "zweitens",
    "drittens",
    "viertens",
    "fünftens",
    "sechstens",
    "siebtens",
    "achtens",
    "neuntens",
    "zehntens",
];
const NUMBERS: [&str; 10] = [
    "eins", "zwei", "drei", "vier", "fünf", "sechs", "sieben", "acht", "neun", "zehn",
];

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
enum Kind {
    Spoken,
    Point,
    Letter,
    Digit,
    Bullet,
}

#[derive(Clone, Copy)]
struct Mark {
    start: usize,
    body: usize,
    kind: Kind,
    number: usize,
}

fn bare(s: &str) -> &str {
    s.trim_end_matches([':', ',', ';', '.'])
}

fn marker(words: &[&str], i: usize) -> Option<Mark> {
    let word = *words.get(i)?;
    let previous = i.checked_sub(1).map(|j| words[j]).unwrap_or("");
    let next = *words.get(i + 1)?;
    let token = bare(word).to_lowercase();
    let mut body = i + 1;
    let (kind, number) = if let Some(n) = ORDINALS.iter().position(|&w| w == token) {
        (Kind::Spoken, n + 1)
    } else if token == "punkt" {
        let digit = bare(next).to_lowercase();
        let n = NUMBERS
            .iter()
            .position(|&w| w == digit)
            .map(|n| n + 1)
            .or_else(|| digit.parse::<usize>().ok())?;
        body += 1;
        (Kind::Point, n)
    } else if matches!(
        token.as_str(),
        "stichpunkt" | "spiegelstrich" | "aufzählungspunkt"
    ) {
        (Kind::Bullet, 0)
    } else if word.ends_with(['.', ')']) && word.len() == 2 && word.as_bytes()[0].is_ascii_digit() {
        // An ordinal date or version is not a list label.
        if next.starts_with(char::is_numeric)
            || matches!(
                bare(next).to_lowercase().as_str(),
                "januar"
                    | "februar"
                    | "märz"
                    | "april"
                    | "mai"
                    | "juni"
                    | "juli"
                    | "august"
                    | "september"
                    | "oktober"
                    | "november"
                    | "dezember"
                    | "january"
                    | "february"
                    | "march"
                    | "may"
                    | "june"
                    | "july"
                    | "october"
                    | "december"
            )
        {
            return None;
        }
        let n = usize::from(word.as_bytes()[0] - b'0');
        if n == 1 && i > 0 && !previous.ends_with([':', '.', '?', '!']) {
            return None;
        }
        (Kind::Digit, n)
    } else {
        let letter = word.trim_end_matches([')', ':', '.']);
        if letter.len() != 1 || !letter.as_bytes()[0].is_ascii_uppercase() {
            return None;
        }
        let n = usize::from(letter.as_bytes()[0] - b'A') + 1;
        // Bare A/B are common in "Plan A oder Plan B", routes and measurements.
        if letter == word
            && i > 0
            && !previous.ends_with([':', '.', ',', ';'])
            && !matches!(
                previous.to_lowercase().as_str(),
                "dass" | "und" | "sowie" | "wäre"
            )
        {
            return None;
        }
        (Kind::Letter, n)
    };
    let start = if number != 1 && matches!(previous.to_lowercase().as_str(), "und" | "sowie") {
        i - 1
    } else {
        i
    };
    (body < words.len()).then_some(Mark {
        start,
        body,
        kind,
        number,
    })
}

fn spoken_list(words: &[&str]) -> Option<String> {
    let mut items = Vec::<Mark>::new();
    for i in 0..words.len() {
        let Some(mark) = marker(words, i) else {
            continue;
        };
        if let Some(last) = items.last() {
            if mark.kind != last.kind {
                continue;
            }
            if mark.start <= last.body
                || (mark.kind != Kind::Bullet && mark.number != last.number + 1)
            {
                return None;
            }
        } else if mark.kind != Kind::Bullet && mark.number != 1 {
            continue;
        }
        items.push(mark);
    }
    if items.len() < 2
        || words
            .last()
            .is_some_and(|last| ORDINALS.contains(&bare(last).to_lowercase().as_str()))
    {
        return None;
    }
    let first = items[0];
    if first.start > 0
        && (matches!(first.kind, Kind::Point | Kind::Bullet)
            && !words[first.start - 1].ends_with([':', '.', '?', '!'])
            || matches!(
                bare(words[first.start - 1]).to_lowercase().as_str(),
                "nicht" | "kein" | "keinen" | "niemals" | "keinesfalls"
            ))
    {
        return None;
    }
    if first.kind == Kind::Letter && first.start == 0 && words[0] == "A" {
        // A and B might be variables, groups or grades, not bullet labels.
        return None;
    }
    let mut output = words[..first.start].join(" ");
    if !output.is_empty() {
        if output.ends_with([',', ';']) {
            output.pop();
        }
        output.push_str("\n\n");
    }
    let last = items.last()?.body;
    let tail = last + list_end(&words[last..]);
    for (i, item) in items.iter().enumerate() {
        let end = items.get(i + 1).map_or(tail, |next| next.start);
        let phrase = &words[item.body..end];
        if matches!(item.kind, Kind::Letter) && words[item.body - 1].len() == 1 && phrase.len() < 2
        {
            return None;
        }
        let mut text = phrase.join(" ");
        if i + 1 < items.len() && text.ends_with([',', ';']) {
            text.pop();
        }
        if text.is_empty() {
            return None;
        }
        if i > 0 {
            output.push('\n');
        }
        match item.kind {
            Kind::Letter => {
                output.push((b'A' + i as u8) as char);
                output.push_str(") ");
            }
            Kind::Bullet => output.push_str("- "),
            _ => output.push_str(&format!("{}. ", i + 1)),
        }
        output.push_str(&text);
    }
    if tail < words.len() {
        output.push_str("\n\n");
        output.push_str(&words[tail..].join(" "));
    }
    Some(output)
}

fn ends_sentence(word: &str) -> bool {
    word.ends_with(['.', '?', '!'])
        && word.len() >= 3
        && !bare(word).ends_with(char::is_numeric)
        && !matches!(
            word,
            "Dr."
                | "Prof."
                | "z.B."
                | "Nr."
                | "bzw."
                | "ca."
                | "bspw."
                | "ggf."
                | "inkl."
                | "zzgl."
                | "Mio."
                | "Abs."
                | "Std."
                | "Min."
        )
}

// A shared constraint or sign-off belongs outside the final item.
fn list_end(words: &[&str]) -> usize {
    words
        .windows(2)
        .position(|pair| {
            ends_sentence(pair[0])
                && matches!(
                    pair[1],
                    "Wichtig" | "Wichtig:" | "Dabei" | "Insgesamt" | "Abschließend" | "Danke"
                )
        })
        .map_or(words.len(), |i| i + 1)
}

fn announced_list(words: &[&str]) -> Option<String> {
    let (start, count) = words.iter().enumerate().find_map(|(i, word)| {
        if !word.ends_with([':', '.']) {
            return None;
        }
        let noun = bare(word).to_lowercase();
        if noun == "folgendes" {
            return Some((i + 1, None));
        }
        if !matches!(
            noun.as_str(),
            "aufgaben"
                | "wünsche"
                | "schritte"
                | "punkte"
                | "fragen"
                | "änderungen"
                | "anforderungen"
                | "dinge"
                | "verbesserungen"
                | "ziele"
                | "ideen"
        ) {
            return None;
        }
        let previous = words[..i].last().copied().unwrap_or("").to_lowercase();
        let count = NUMBERS
            .iter()
            .position(|&n| n == previous)
            .map(|n| n + 1)
            .or_else(|| previous.parse::<usize>().ok());
        (count.is_some_and(|n| (2..=10).contains(&n))
            || (count.is_none() && (word.ends_with(':') || previous == "folgende")))
            .then_some((i + 1, count))
    })?;
    let end = start + list_end(&words[start..]);
    let mut parts = Vec::new();
    let mut from = start;
    for i in start..end {
        if i + 1 == end
            || words[i].ends_with(';')
            || (ends_sentence(words[i]) && words[i + 1].starts_with(char::is_uppercase))
        {
            parts.push(&words[from..=i]);
            from = i + 1;
        }
    }
    if parts.len() == 1 {
        // A comma or "und" alone often connects objects of a single task.
        parts.clear();
        from = start;
        for i in start..end {
            let conjunction = matches!(words[i], "und" | "sowie");
            if conjunction || words[i].ends_with(',') || i + 1 == end {
                parts.push(&words[from..i + usize::from(!conjunction)]);
                from = i + 1;
            }
        }
        if matches!(words[end - 1], "und" | "sowie") || words[end - 1].ends_with(',') {
            return None;
        }
        let actions = parts.iter().all(|part| {
            let Some(last) = part.last() else {
                return false;
            };
            let verb = bare(last);
            !matches!(
                part[0],
                "ob" | "wie" | "wenn" | "dass" | "falls" | "weil" | "oder"
            ) && verb.starts_with(char::is_lowercase)
                && ["en", "eln", "ern"]
                    .iter()
                    .any(|suffix| verb.ends_with(suffix))
        });
        let wishes = count.is_some()
            && bare(words[start - 1]).eq_ignore_ascii_case("Wünsche")
            && parts.iter().all(|part| {
                part.first().is_some_and(|s| {
                    matches!(
                        s.to_lowercase().as_str(),
                        "ein" | "eine" | "einen" | "mehr" | "weniger"
                    )
                }) && !part.iter().any(|s| s.contains(char::is_numeric))
            });
        if !actions && !wishes {
            return None;
        }
    }
    if parts.len() < 2
        || count.is_some_and(|n| n != parts.len())
        || parts.iter().any(|part| part.len() < 2)
    {
        return None;
    }
    let mut output = words[..start].join(" ");
    output.push('\n');
    for part in parts {
        output.push_str("\n- ");
        output.push_str(part.join(" ").trim_end_matches([',', ';']));
    }
    if end < words.len() {
        output.push_str("\n\n");
        output.push_str(&words[end..].join(" "));
    }
    Some(output)
}

// With no introduction or numbering, require a run of at least three complete,
// parallel requirements or requests. Adjacent declarative sentences are prose.
fn parallel_requests(words: &[&str], inline: bool) -> Option<String> {
    if words.len() < 9 {
        return None;
    }
    let mut run = Vec::new();
    let mut imperative = false;
    let mut start = 0;
    let mut offset = 0;
    for sentence in words.split_inclusive(|word| ends_sentence(word)) {
        let first = sentence[0];
        let request = matches!(
            first,
            "Prüfe"
                | "Teste"
                | "Vergleiche"
                | "Erstelle"
                | "Ergänze"
                | "Verbessere"
                | "Entferne"
                | "Überprüfe"
                | "Dokumentiere"
                | "Erkläre"
                | "Zeige"
                | "Beschreibe"
                | "Aktualisiere"
                | "Behalte"
                | "Erhalte"
                | "Optimiere"
                | "Analysiere"
        );
        let requirement = matches!(first, "Die" | "Das" | "Der" | "Ein" | "Eine")
            && sentence.iter().skip(2).take(4).any(|&w| {
                matches!(
                    w,
                    "soll" | "sollen" | "muss" | "müssen" | "sollte" | "sollten"
                )
            });
        let independent =
            (request || requirement) && sentence.len() >= 3 && !sentence.last()?.ends_with('?');
        if !independent || request != imperative {
            if run.len() >= 3 {
                break;
            }
            run.clear();
        }
        if independent {
            if run.is_empty() {
                start = offset;
            }
            imperative = request;
            run.push(sentence);
        }
        offset += sentence.len();
    }
    if run.len() < 3 {
        return None;
    }
    let count: usize = run.iter().map(|part| part.len()).sum();
    let mut output = words[..start].join(" ");
    if !output.is_empty() {
        output.push_str(if inline { " " } else { "\n\n" });
    }
    for (index, part) in run.iter().enumerate() {
        if inline {
            if index > 0 {
                output.push_str(" • ");
            }
        } else {
            if index > 0 {
                output.push('\n');
            }
            output.push_str("- ");
        }
        output.push_str(&part.join(" "));
    }
    if start + count < words.len() {
        output.push_str(if inline { " " } else { "\n\n" });
        output.push_str(&words[start + count..].join(" "));
    }
    Some(output)
}

fn paragraph_breaks(words: &[&str], structured: bool) -> Option<String> {
    let (minimum, group, length) = if structured { (12, 2, 22) } else { (18, 3, 32) };
    if words.len() < minimum {
        return None;
    }
    let mut output = String::new();
    let mut from = 0;
    let mut sentences = 0;
    for (i, pair) in words.windows(2).enumerate() {
        let [before, after] = [pair[0], pair[1]];
        if !ends_sentence(before) || !after.starts_with(char::is_uppercase) {
            continue;
        }
        sentences += 1;
        let transition = matches!(
            after,
            "Außerdem"
                | "Anschließend"
                | "Danach"
                | "Übrigens"
                | "Zusätzlich"
                | "Abschließend"
                | "Ansonsten"
                | "Zudem"
                | "Wichtig"
                | "Wichtig:"
                | "Allerdings"
                | "Dabei"
                | "Deshalb"
                | "Dazu"
        );
        if (transition && i + 1 - from >= 6 && words.len() >= i + 4)
            || (sentences >= group && i + 1 - from >= length && words.len() > i + 6)
        {
            output.push_str(&words[from..=i].join(" "));
            output.push_str("\n\n");
            from = i + 1;
            sentences = 0;
        }
    }
    if output.is_empty() {
        return None;
    }
    output.push_str(&words[from..].join(" "));
    Some(output)
}

/// Retain every object and qualification. Only convert a complete, simple request that
/// the model echoed verbatim. Do not try to infer verbs from arbitrary German sentences.
fn direct_request(words: &[&str]) -> Option<String> {
    let [verb, you, rest @ .., action] = words else {
        return None;
    };
    if !matches!(verb.to_lowercase().as_str(), "kannst" | "könntest")
        || *you != "du"
        || rest.iter().any(|s| {
            s.ends_with(['.', '?', '!', ',', ':'])
                || matches!(
                    *s,
                    "und"
                        | "oder"
                        | "nicht"
                        | "auch"
                        | "vielleicht"
                        | "eventuell"
                        | "überhaupt"
                        | "falls"
                        | "wenn"
                )
        })
    {
        return None;
    }
    let imperative = match action.strip_suffix('?')? {
        "prüfen" => "Prüfe",
        "vergleichen" => "Vergleiche",
        "erstellen" => "Erstelle",
        "erklären" => "Erkläre",
        "analysieren" => "Analysiere",
        "beschreiben" => "Beschreibe",
        "testen" => "Teste",
        "übersetzen" => "Übersetze",
        "verbessern" => "Verbessere",
        _ => return None,
    };
    let object = rest.strip_prefix(&["bitte"])?;
    if object.is_empty() {
        return None;
    }
    Some(format!("{imperative} {}.", object.join(" ")))
}

fn plain_prose(text: &str) -> bool {
    !text.contains(['\n', '\r', '\t', '`', '"', '„', '“', '»', '«'])
        && !text.contains("://")
        && !crate::wording::code_like(text)
}

/// A rewrite can retain all points but turn them into a single line of sentences.
/// Only restore labels if the source starts with a list and the boundaries agree.
fn restore_labels(source: &str, words: &[&str]) -> Option<String> {
    if !matches!(
        bare(source.split_whitespace().next()?)
            .to_lowercase()
            .as_str(),
        "erstens" | "punkt" | "stichpunkt" | "spiegelstrich" | "aufzählungspunkt"
    ) || !plain_prose(source)
    {
        return None;
    }
    let input: Vec<_> = source.split_whitespace().collect();
    let start = marker(&input, 0)?;
    if !matches!(start.number, 0 | 1) {
        return None;
    }
    let list = spoken_list(&input)?;
    let mut labels = list.lines().map(|s| s.split_once(' '));
    let mut output = String::new();
    let mut start = 0;
    for (i, word) in words.iter().enumerate() {
        if !word.ends_with(['.', '!', '?']) {
            continue;
        }
        if !ends_sentence(word) || !words[start].starts_with(char::is_uppercase) {
            return None;
        }
        let (label, _) = labels.next()??;
        if start > 0 {
            output.push('\n');
        }
        output.push_str(label);
        output.push(' ');
        output.push_str(&words[start..=i].join(" "));
        start = i + 1;
    }
    (start == words.len() && labels.next().is_none()).then_some(output)
}

pub fn format<'a>(text: &'a str, mode: &str, accepted_source: Option<&str>) -> Cow<'a, str> {
    // A terminal may host an AI chat. Only separate unmistakable natural-language tasks
    // on one line, never rewrite a command, normalize line breaks or add shell syntax.
    if mode == "terminal"
        && plain_prose(text)
        && text
            .chars()
            .all(|c| c.is_alphanumeric() || " .,:?-".contains(c))
        && let Some(line) = parallel_requests(&text.split_whitespace().collect::<Vec<_>>(), true)
    {
        return line.into();
    }
    if !matches!(
        mode,
        "prompt" | "corrected" | "standard" | "structured" | "message"
    ) || !plain_prose(text)
    {
        return text.into();
    }
    let mut words: Vec<_> = text.split_whitespace().collect();
    let count = words.len();
    let echoed = accepted_source == Some(text);
    if echoed
        && !words.windows(2).any(|pair| {
            matches!(
                bare(pair[0]).to_lowercase().as_str(),
                "wort" | "begriff" | "ausdruck" | "füllwort" | "fülllaut" | "laut"
            ) && matches!(bare(pair[1]).to_lowercase().as_str(), "äh" | "ähm" | "ähhm")
        })
    {
        words.retain(|s| !matches!(bare(s).to_lowercase().as_str(), "äh" | "ähm" | "ähhm"));
        if words.is_empty() {
            return text.into();
        }
    }
    if mode == "prompt"
        && echoed
        && let Some(task) = direct_request(&words)
    {
        return task.into();
    }
    if let Some(layout) = spoken_list(&words)
        .or_else(|| restore_labels(accepted_source.filter(|_| !echoed)?, &words))
        .or_else(|| {
            if mode == "message" {
                return None;
            }
            announced_list(&words)
                .or_else(|| parallel_requests(&words, false))
                .or_else(|| paragraph_breaks(&words, matches!(mode, "structured" | "prompt")))
        })
    {
        return layout.into();
    }
    if words.len() != count {
        let mut clean = words.join(" ");
        if !text.starts_with(words[0])
            && words[0].chars().all(char::is_lowercase)
            && let Some(first) = clean.chars().next()
        {
            clean.replace_range(..first.len_utf8(), &first.to_uppercase().to_string());
        }
        return clean.into();
    }
    text.into()
}
