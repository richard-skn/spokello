//! Shared paste guard for model IDs, authorization, saved text and optional context.
//! Opaque keys are not identifiable. A match never selects a network destination.
#![forbid(unsafe_code)]

#[derive(Debug, PartialEq, Eq)]
pub enum Credential {
    OpenAI,
    Anthropic,
    ElevenLabs,
    Groq,
    Xai,
    Unsupported,
}

pub fn classify(value: &str) -> Option<Credential> {
    use Credential::*;
    let starts = |prefix: &str| {
        value
            .get(..prefix.len())
            .is_some_and(|s| s.eq_ignore_ascii_case(prefix))
    };
    if starts("sk-admin-") || starts("sutkn_") || starts("hf_") {
        return Some(Unsupported);
    }
    if starts("sk-ant-api") {
        return Some(Anthropic);
    }
    if starts("sk-ant-") {
        // Do not accept console, OAuth or administration tokens as API keys.
        return Some(Unsupported);
    }
    if starts("sk-") {
        return Some(OpenAI);
    }
    if starts("sk_") {
        return Some(ElevenLabs);
    }
    if starts("gsk_") {
        return Some(Groq);
    }
    if starts("xai-") {
        return Some(Xai);
    }
    let git_key = [
        "ghp_",
        "github_pat_",
        "ghs_",
        "gho_",
        "ghu_",
        "ghr_",
        "glpat-",
        "gloas-",
        "gldt-",
        "glrt-",
        "glrtr-",
        "glcbt-",
        "gljsrt-",
        "glptt-",
        "glft-",
        "glimt-",
        "glagent-",
        "glwt-",
        "glsoat-",
        "glffct-",
    ]
    .into_iter()
    .any(starts)
        || value
            .as_bytes()
            .windows(7)
            .any(|s| s.eq_ignore_ascii_case(b"-glpat-"));
    git_key.then_some(Unsupported)
}

/// A conservative minimum length limits false positives in ordinary prose.
pub fn sensitive(s: &str) -> bool {
    s.contains("PRIVATE KEY-----")
        || s.split(|c: char| !(c.is_ascii_alphanumeric() || matches!(c, '-' | '_')))
            .any(|part| part.len() >= 20 && classify(part).is_some())
}

// Keep the original suffix so "password: value" can be distinguished from
// "password ändern". No full copy of a potentially private document is needed.
fn words_with_tail(mut rest: &str) -> impl Iterator<Item = (&str, &str)> + Clone {
    std::iter::from_fn(move || {
        let first = rest.trim_start_matches(|ch: char| !ch.is_alphanumeric());
        if first.is_empty() {
            return None;
        }
        let end = first
            .find(|ch: char| !ch.is_alphanumeric())
            .unwrap_or(first.len());
        let (word, tail) = first.split_at(end);
        rest = tail;
        Some((word, tail))
    })
}

fn password_label(label: &str) -> bool {
    matches!(label, "passwort" | "kennwort" | "password" | "passphrase")
}

// Only count adjacent groups after a label. In particular, splitting on all
// punctuation would turn appointment dates and times into passwords.
fn grouped_digits(tail: &str) -> bool {
    let mut digits = 0;
    let value = tail.trim_start_matches([':', '=', '：']);
    for (i, word) in value.split_whitespace().take(5).enumerate() {
        if word.len() > 13 {
            break;
        }
        let token = word.trim_end_matches(['.', ',', '!', '?', ';', ':']);
        match token.to_lowercase().as_str() {
            "ist" | "is" | "lautet" | "heißt" | "heisst" if i == 0 => continue,
            "null" | "eins" | "zwei" | "zwo" | "drei" | "vier" | "fünf" | "fuenf" | "sechs"
            | "sieben" | "acht" | "neun" | "zero" | "one" | "two" | "three" | "four" | "five"
            | "six" | "seven" | "eight" | "nine" => digits += 1,
            _ if !token.is_empty() && token.chars().all(char::is_numeric) => {
                digits += token.chars().count();
            }
            _ => break,
        }
        if digits >= 4 {
            return true;
        }
        if token != word && !word.ends_with(',') {
            break;
        }
    }
    false
}

fn assigned_secret(label: &str, tail: &str) -> bool {
    let password = password_label(label);
    if !password
        && !matches!(
            label,
            "passwd" | "pwd" | "passcode" | "bearer" | "authorization"
        )
    {
        return false;
    }
    let rest = tail.trim_start_matches(['"', '\'']).trim_start();
    if let Some(value) = rest.strip_prefix([':', '=', '：']) {
        return !value.trim().is_empty();
    }
    let mut tokens = rest.split_whitespace();
    let Some(first) = tokens.next() else {
        return false;
    };
    // Speech recognition can omit both the colon and the verb. Only the
    // immediately following token qualifies, not a date elsewhere in the sentence.
    if password && tail.starts_with(char::is_whitespace) {
        let token = first.trim_end_matches(['.', ',', '!', '?', ';']);
        let mixed = token.chars().all(char::is_alphanumeric) && token.chars().any(char::is_numeric);
        let numbered = token
            .split_once(['-', '‑', '_'])
            .is_some_and(|(name, number)| {
                !name.is_empty()
                    && name.chars().all(char::is_alphabetic)
                    && !number.is_empty()
                    && number.chars().all(char::is_numeric)
            });
        if token.chars().take(4).count() == 4 && (mixed || numbered) {
            return true;
        }
    }
    if label == "passcode" && tail.starts_with(char::is_whitespace) {
        // Invitations often omit the colon. Require evidence of a value so
        // an ordinary sentence such as "Kenncode ändern" still works.
        let token = first.trim_end_matches(['.', ',', '!', '?', ';']);
        if token.starts_with(['"', '\'', '„', '“'])
            || token.chars().take(4).count() == 4
                && token
                    .chars()
                    .enumerate()
                    .any(|(i, c)| c.is_numeric() || (i > 0 && c.is_uppercase()))
        {
            return true;
        }
    }
    if label == "bearer" {
        return tail.starts_with(char::is_whitespace)
            && !["token", "tokens", "authentication", "authorization"]
                .iter()
                .any(|name| first.eq_ignore_ascii_case(name));
    }
    if !password && label != "passcode" {
        return false;
    }
    let (verb, attached) = first.split_once([':', '=', '：']).unwrap_or((first, ""));
    let value = if attached.is_empty() {
        tokens.next()
    } else {
        Some(attached)
    };
    let Some(value) = value else {
        return false;
    };
    match verb.to_lowercase().as_str() {
        "lautet" | "heißt" | "heisst" => true,
        "ist" | "is" => {
            // A descriptive sentence such as "Das Passwort ist abgelaufen"
            // does not establish a value. Look for a quoted or token-like word.
            let token = value.trim_end_matches(['.', ',', '!', '?', ';']);
            // A pair of names followed by a boundary or service name is a
            // passphrase candidate. Leave ordinary descriptions alone.
            let capitalized =
                |s: &str| s.starts_with(char::is_uppercase) && s.chars().all(char::is_alphabetic);
            let next = tokens.next();
            let phrase = password
                && capitalized(value)
                && next.is_some_and(|word| {
                    let second = word.trim_end_matches(['.', ',', '!', '?', ';']);
                    capitalized(second)
                        && (word != second
                            || matches!(tokens.next(), None | Some("bei" | "für" | "at" | "for")))
                });
            phrase
                || (verb != first && next.is_none())
                || token.starts_with(['"', '\'', '„', '“'])
                || token.chars().skip(1).any(|c| !c.is_lowercase())
        }
        _ => false,
    }
}

// A calendar week followed by a day ("KW25 · 18.06." / "KW 25 am
// 18. Juni") can otherwise look like a grouped account number. Keep
// checking all following words, including other codes in the same title.
fn week_with_date(word: &str, tail: &str) -> bool {
    if !word.get(..2).is_some_and(|s| s.eq_ignore_ascii_case("kw")) {
        return false;
    }
    let (week, rest) = if word.len() == 2 {
        let tail = tail.trim_start();
        tail.split_at(
            tail.find(|c: char| !c.is_ascii_digit())
                .unwrap_or(tail.len()),
        )
    } else {
        (&word[2..], tail)
    };
    let rest = rest.trim_start_matches([' ', '\t', '·', ',', ':']);
    let rest = rest.strip_prefix("am ").unwrap_or(rest);
    week.len() <= 2
        && matches!(week.parse::<u8>(), Ok(1..=53))
        && rest
            .split_once('.')
            .is_some_and(|(day, _)| day.len() <= 2 && matches!(day.parse::<u8>(), Ok(1..=31)))
}

fn code_label(word: &str, prev: &str, before: &str) -> bool {
    if matches!(
        word,
        "pin"
            | "otp"
            | "mfa"
            | "2fa"
            | "tan"
            | "itan"
            | "mtan"
            | "sms"
            | "einmalpasswort"
            | "passcode"
            | "verification"
            | "authenticator"
            | "iban"
            | "bankverbindung"
    ) {
        return true;
    }
    // Separators include spaces, hyphens, non-breaking hyphens and underscores.
    let stem = match word.strip_suffix("code") {
        Some("") => prev,
        Some(stem) => stem,
        None if word == "password" => prev,
        None => return false,
    };
    matches!(
        stem,
        "einmal"
            | "anmelde"
            | "einlogg"
            | "login"
            | "signin"
            | "onetime"
            | "sicherheits"
            | "bestätigungs"
            | "bestaetigungs"
            | "verifizierungs"
            | "authentifizierungs"
            | "security"
            | "auth"
            | "authentication"
            | "verification"
            | "2fa"
            | "mfa"
            | "sms"
            | "pin"
            | "otp"
            | "tan"
    ) || matches!(
        (before, stem),
        ("one", "time") | ("sign" | "log", "in") | ("zwei" | "2", "faktor")
    )
}

/// A stronger filter for automatic clipboard use and outbound text. It must
/// not stop a user saving an ordinary local note that mentions a bank account.
pub fn sensitive_for_transfer(s: &str) -> bool {
    if sensitive(s) {
        return true;
    }
    let mut words = words_with_tail(s);
    let mut digits = 0;
    let mut last_number = None;
    let mut last_label = None;
    let mut prev = String::new();
    let mut before = String::new();
    let mut i = 0usize;
    while let Some((word, tail)) = words.next() {
        // Bank references may be printed in four-character groups, sometimes
        // with a space between the country code and the check digits.
        let bytes = word.as_bytes();
        let split_prefix = bytes.len() == 2
            && bytes.iter().all(u8::is_ascii_uppercase)
            && tail
                .split_whitespace()
                .next()
                .is_some_and(|g| g.len() == 2 && g.bytes().all(|b| b.is_ascii_digit()));
        if split_prefix
            || (4..=34).contains(&bytes.len())
                && bytes[..2].iter().all(u8::is_ascii_alphabetic)
                && bytes[2..4].iter().all(u8::is_ascii_digit)
                && word.is_ascii()
        {
            let mut length = bytes.len();
            let mut numbers = bytes.iter().filter(|n| n.is_ascii_digit()).count();
            for (group, _) in words.clone().take(9) {
                if length >= 15 || !group.is_ascii() || group.len() > 4 {
                    break;
                }
                length += group.len();
                numbers += group.bytes().filter(u8::is_ascii_digit).count();
            }
            if length >= 15 && numbers >= 6 && !week_with_date(word, tail) {
                return true;
            }
        }
        let prefix = word.trim_end_matches(char::is_numeric);
        let lower = if word == "2" {
            word.to_owned()
        } else if (1..=32).contains(&prefix.len()) {
            prefix.to_lowercase()
        } else {
            String::new()
        };
        // Invitations use mixed-case access codes as well as numeric ones.
        // Treat a clearly labelled value like a passcode, including split labels.
        let key = match lower.as_str() {
            "kenncode" | "zugangscode" | "besprechungscode" | "einwahlcode" | "meetingcode"
            | "accesscode" => "passcode",
            "code"
                if matches!(
                    prev.as_str(),
                    "kenn" | "zugangs" | "besprechungs" | "einwahl" | "meeting" | "access" | "pass"
                ) =>
            {
                "passcode"
            }
            word => word,
        };
        if assigned_secret(key, tail) {
            return true;
        }
        let label = code_label(key, &prev, &before);
        if (label || password_label(key)) && grouped_digits(tail) {
            return true;
        }
        if label {
            last_label = Some(i);
        }
        // Do not count the 2 in "2FA" as one of the supplied digits.
        let count = word[prefix.len()..].chars().take(4).count();
        if count == 4 && password_label(key) {
            return true;
        }
        if count > 0 {
            if last_number.is_none_or(|last| i > last + 1) {
                digits = 0;
            }
            digits += count;
            last_number = Some(i);
        } else if !label && (last_label.is_some() || last_number.is_some())
            // Allow one service name ("für DemoApp", not "für den 20.12.") and compound labels
            // following a number ("123456 is your one-time code").
            && (!matches!(prev.as_str(), "für" | "for") || lower == "den")
            && !words.clone().take(2).any(|(w, _)| w.eq_ignore_ascii_case("code"))
            && !matches!(
                lower.as_str(),
                "ist"
                    | "lautet"
                    | "heißt"
                    | "heisst"
                    | "bitte"
                    | "dein"
                    | "deine"
                    | "ihr"
                    | "ihre"
                    | "mein"
                    | "meine"
                    | "is"
                    | "your"
                    | "the"
                    | "code"
                    | "for"
                    | "für"
                    | "zur"
                    | "zum"
                    | "anmeldung"
                    | "bestätigung"
                    | "verifizierung"
            )
        {
            // Do not connect an unrelated date or ticket number to an earlier
            // mention of a PIN, for example a project about a 2FA app.
            last_label = None;
            last_number = None;
            digits = 0;
        }
        if digits >= 4
            && last_number.is_some_and(|n| i - n <= 5)
            && last_label.is_some_and(|n| i - n <= 6)
        {
            return true;
        }
        before = prev;
        prev = lower;
        i += 1;
    }
    false
}
