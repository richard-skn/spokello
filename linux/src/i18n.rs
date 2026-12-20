//! Translate authored UI strings and trusted engine diagnostics at their source.
//! Never run labels, user text, model output or protocol identifiers through a translator.
use std::{
    collections::HashMap,
    fmt::{Display, Write},
    sync::{
        LazyLock,
        atomic::{AtomicUsize, Ordering},
    },
};

macro_rules! tr {
    ($key:literal $(,)?) => { $crate::i18n::text($key) };
    ($key:literal, $($arg:expr),+ $(,)?) => {
        $crate::i18n::format($crate::i18n::text($key), &[$(&$arg as &dyn std::fmt::Display),+])
    };
}

type Catalog = HashMap<String, String>;

pub struct Language {
    pub code: &'static str,
    pub name: &'static str,
    strings: LazyLock<Catalog>,
    errors: LazyLock<Catalog>,
}

macro_rules! language {
    ($code:literal, $name:literal) => {
        Language {
            code: $code,
            name: $name,
            strings: LazyLock::new(|| {
                serde_json::from_str(include_str!(concat!("../locales/", $code, ".json")))
                    .expect("invalid UI catalog")
            }),
            errors: LazyLock::new(|| {
                serde_json::from_str(include_str!(concat!(
                    "../../locales/errors/",
                    $code,
                    ".json"
                )))
                .expect("invalid error catalog")
            }),
        }
    };
}

// The system entry is a preference, never an active language.
pub static LANGUAGES: [Language; 9] = [
    Language {
        code: "system",
        name: "Sprache des Systems",
        strings: LazyLock::new(Catalog::new),
        errors: LazyLock::new(Catalog::new),
    },
    Language {
        code: "de",
        name: "Deutsch",
        strings: LazyLock::new(Catalog::new),
        errors: LazyLock::new(Catalog::new),
    },
    language!("en", "English"),
    language!("es", "Español"),
    language!("fr", "Français"),
    language!("it", "Italiano"),
    language!("pt", "Português (Brasil)"),
    language!("zh-Hans", "简体中文"),
    language!("ja", "日本語"),
];
const GERMAN: usize = 1;
const ENGLISH: usize = 2;
// GTK has one application window. Background workers also create status messages.
static ACTIVE: AtomicUsize = AtomicUsize::new(GERMAN);

pub fn supported(code: &str) -> bool {
    LANGUAGES.iter().any(|language| language.code == code)
}

fn resolve(preference: &str, system: &[impl AsRef<str>]) -> usize {
    if preference != "system" {
        return LANGUAGES
            .iter()
            .position(|l| l.code == preference)
            .unwrap_or(ENGLISH);
    }
    // GLib includes generic "zh" after a regional preference, even for Traditional Chinese.
    let mut traditional = false;
    for tag in system {
        let raw = tag.as_ref().split(['.', '@']).next().unwrap_or_default();
        let normalized = raw.replace('_', "-").to_ascii_lowercase();
        let code = match normalized.split('-').next() {
            Some("zh")
                if normalized
                    .split('-')
                    .any(|s| matches!(s, "hant" | "tw" | "hk" | "mo")) =>
            {
                traditional = true;
                continue;
            }
            Some("zh") if traditional && normalized == "zh" => continue,
            Some("zh") => "zh-Hans",
            Some(code) => code,
            None => continue,
        };
        if let Some(i) = LANGUAGES
            .iter()
            .position(|l| l.code == code && l.code != "system")
        {
            return i;
        }
    }
    ENGLISH
}

pub fn set(preference: &str, system: &[impl AsRef<str>]) {
    ACTIVE.store(resolve(preference, system), Ordering::Relaxed);
}

fn current() -> &'static Language {
    &LANGUAGES[ACTIVE.load(Ordering::Relaxed)]
}

pub fn code() -> &'static str {
    current().code
}

pub fn date_pattern() -> &'static str {
    match code() {
        "de" => "%d.%m.%Y",
        "en" => "%m/%d/%Y",
        "zh-Hans" | "ja" => "%Y/%m/%d",
        _ => "%d/%m/%Y",
    }
}

pub fn thousands_separator() -> &'static str {
    match code() {
        "en" | "ja" | "zh-Hans" => ",",
        "fr" => "\u{202f}",
        _ => ".",
    }
}

pub fn text(key: &str) -> &str {
    let lang = current();
    if lang.code == "de" {
        return key;
    }
    lang.strings
        .get(key)
        .or_else(|| LANGUAGES[ENGLISH].strings.get(key))
        .map_or(key, String::as_str)
}

// A saved meeting can predate a change of interface language. Only the
// authored heading is a lookup key, never the user's text.
pub(crate) fn matches_label(key: &str, label: &str) -> bool {
    label == key
        || LANGUAGES[ENGLISH..]
            .iter()
            .any(|lang| lang.strings.get(key).is_some_and(|s| s == label))
}

// Only template bytes are scanned. An inserted value such as "{1}" stays literal.
pub fn format(mut template: &str, args: &[&dyn Display]) -> String {
    let mut output = String::with_capacity(template.len());
    while let Some((head, tail)) = template.split_once('{')
        && let Some((index, rest)) = tail.split_once('}')
        && let Ok(index) = index.parse::<usize>()
        && let Some(value) = args.get(index)
    {
        output.push_str(head);
        let _ = write!(output, "{value}");
        template = rest;
    }
    output.push_str(template);
    output
}

pub fn error(message: String) -> String {
    translate_error(current(), message)
}

fn diagnostic_argument<'a>(message: &'a str, key: &str) -> Option<&'a str> {
    let (prefix, suffix) = key.split_once("{0}")?;
    let value = message.strip_prefix(prefix)?.strip_suffix(suffix)?;
    (!value.is_empty()).then_some(value)
}

fn translate_error(lang: &Language, message: String) -> String {
    if lang.code == "de" || message.is_empty() {
        return message;
    }
    let lookup = |s: &str| lang.errors.get(s).or_else(|| lang.strings.get(s));
    if let Some(value) = lookup(&message) {
        return value.clone();
    }
    // The core can wrap a provider error. Match that context before a provider
    // template can mistake it for part of the name. Resolve the reason just once.
    let contexts = [
        "{0} Du kannst die Aufnahme im Verlauf erneut verarbeiten.",
        "{0} Die Aufnahme konnte nicht gesichert werden.",
        "Nur die Transkription liegt vor. {0}",
        "Das Diktat konnte nicht lokal gespeichert werden. {0}",
    ];
    let context = contexts
        .iter()
        .find_map(|key| Some((lang.errors.get(*key)?, diagnostic_argument(&message, key)?)));
    let reason = context.map_or(message.as_str(), |(_, detail)| detail);
    let shortcuts = [
        "{0} ist in Hyprland bereits belegt.",
        "{0} ist unter Windows bereits belegt oder reserviert.",
    ];
    let translated = lang.errors.get(reason).cloned().or_else(|| {
        let mut keys = lang.errors.keys().map(String::as_str).chain(shortcuts);
        keys.find_map(|key| {
            let value = diagnostic_argument(reason, key)?;
            if contexts.contains(&key) {
                return None;
            }
            // A provider name, system code or shortcut is never a translation key.
            Some(format(lookup(key)?, &[&value]))
        })
    });
    if let Some((template, detail)) = context {
        return format(template, &[&translated.as_deref().unwrap_or(detail)]);
    }
    translated.unwrap_or(message)
}
