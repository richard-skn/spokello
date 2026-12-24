//! The only portable fields are the desired spelling and its optional spoken forms.
//! A word list can never select a project, grant access or contain file references.
use super::normalized;
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};
use spokello_credentials::sensitive_for_transfer;
use std::{
    collections::{HashMap, HashSet},
    fs::OpenOptions,
    io::Read,
    path::Path,
};
use unicode_normalization::UnicodeNormalization;

pub const MAX_BYTES: usize = 256 * 1024;
pub const MAX_ENTRIES: usize = 500;
const MAX_FORMS: usize = 8;

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Word {
    pub term: String,
    #[serde(default)]
    pub alias: String,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct List {
    #[serde(alias = "whisperless")]
    spokello: String,
    entries: Vec<Word>,
}

fn phrase(input: &str) -> Option<String> {
    if input.len() > 192
        || !input.chars().all(|c| {
            c.is_alphanumeric()
                || unicode_normalization::char::is_combining_mark(c)
                || " ._-+#&'’‑".contains(c)
        })
        || sensitive_for_transfer(input)
    {
        return None;
    }
    let value: String = input
        .split_whitespace()
        .collect::<Vec<_>>()
        .join(" ")
        .nfc()
        .collect();
    (value.chars().any(char::is_alphabetic)
        && !value.contains("..")
        && !value.starts_with(['-', '+'])
        && value.split_whitespace().count() <= 10)
        .then_some(value)
}

impl Word {
    pub fn checked(&self) -> Option<Self> {
        let term = phrase(&self.term)?;
        if self.alias.is_empty() {
            return Some(Self {
                term,
                alias: String::new(),
            });
        }
        // Commas are never part of a phrase. Reject a malformed list in full,
        // including a trailing comma, instead of silently dropping a variant.
        if self.alias.len() > 192 || sensitive_for_transfer(&self.alias) {
            return None;
        }
        let mut forms = Vec::new();
        let mut seen = HashSet::new();
        for raw in self.alias.split(',') {
            let form = phrase(raw)?;
            let key = normalized(&form);
            if forms.len() == MAX_FORMS
                || form.chars().filter(|c| c.is_alphanumeric()).count() < 2
                || form == term
                || sensitive_for_transfer(&key)
                || !seen.insert(key)
            {
                return None;
            }
            forms.push(form);
        }
        let alias = forms.join(", ");
        (alias.len() <= 192 && (alias == self.alias || !sensitive_for_transfer(&alias)))
            .then_some(Self { term, alias })
    }

    pub(crate) fn forms(&self) -> impl Iterator<Item = &str> {
        self.alias
            .split(',')
            .map(str::trim)
            .filter(|s| !s.is_empty())
    }

    pub(crate) fn keys(&self) -> impl Iterator<Item = String> {
        let term = normalized(&self.term);
        std::iter::once(term.clone())
            .chain(self.forms().map(normalized).filter(move |a| a != &term))
    }

    pub fn matches(&self, query: &str) -> bool {
        let key = normalized(query);
        !key.is_empty() && self.keys().any(|word| word.contains(&key))
    }
}

pub fn snapshot(entries: &[Word]) -> Value {
    json!({"spokello":"dictionary/1","entries":entries})
}

fn json_words(source: &str) -> Option<Vec<Word>> {
    let list: List = serde_json::from_str(source).ok()?;
    (list.spokello == "dictionary/1" && (1..=MAX_ENTRIES).contains(&list.entries.len()))
        .then_some(list.entries)
}

pub fn read_dictionary(source: &str) -> Option<Vec<Word>> {
    if source.len() > MAX_BYTES {
        return None;
    }
    let entries = json_words(source)?;
    let mut seen = HashSet::new();
    entries
        .into_iter()
        .map(|input| {
            let word = input.checked()?;
            let unique = word.keys().all(|key| seen.insert(key));
            unique.then_some(word)
        })
        .collect()
}

/// Reject malformed JSON rather than falling through to interpreting it as words.
/// A tab separates the desired spelling from the spoken form. An arrow reads the other way.
pub(crate) fn parse(source: &str) -> Option<Vec<Word>> {
    if source.len() > MAX_BYTES {
        return None;
    }
    let source = source.strip_prefix('\u{feff}').unwrap_or(source);
    if source.trim_start().starts_with(['{', '[']) {
        return json_words(source);
    }
    let words: Vec<_> = source
        .lines()
        .filter(|s| !s.trim().is_empty())
        .take(MAX_ENTRIES + 1)
        .map(|line| {
            let (term, alias) = line.split_once('\t').unwrap_or_else(|| {
                line.split_once("=>")
                    .map_or((line, ""), |(alias, term)| (term, alias))
            });
            Word {
                term: term.to_owned(),
                alias: alias.to_owned(),
            }
        })
        .collect();
    (1..=MAX_ENTRIES).contains(&words.len()).then_some(words)
}

/// Use the same collision rules in the app preview and in the read-only MCP proposal.
/// Two different replacements for the same phrase must both remain unselected.
pub fn classify(
    words: &[Word],
    existing: &[Word],
    globals: &[Word],
    blocked: &HashSet<String>,
) -> Vec<Value> {
    let checked: Vec<_> = words.iter().map(Word::checked).collect();
    let index = |rows: &[Word]| {
        rows.iter()
            .enumerate()
            .flat_map(|(i, w)| w.keys().map(move |k| (k, i)))
            .collect::<HashMap<_, _>>()
    };
    let local = index(existing);
    let general = index(globals);
    let mut first = HashMap::new();
    let mut ambiguous = HashSet::new();
    for (i, word) in checked.iter().enumerate() {
        if let Some(word) = word {
            for key in word.keys() {
                let prior = *first.entry(key.clone()).or_insert(i);
                if checked[prior].as_ref() != Some(word) {
                    ambiguous.insert(key);
                }
            }
        }
    }
    checked
        .iter()
        .enumerate()
        .map(|(i, item)| {
            let Some(word) = item else {
                return json!({"status":"invalid"});
            };
            let mut row = json!(word);
            let status = if word.keys().any(|key| blocked.contains(&key)) {
                "blocked"
            } else if let Some(old) = word.keys().find_map(|key| local.get(&key)) {
                if existing[*old] == *word {
                    "existing"
                } else {
                    "conflict"
                }
            } else if word.keys().any(|key| ambiguous.contains(&key)) {
                "conflict"
            } else if word.keys().any(|key| first[&key] != i) {
                "duplicate"
            } else if let Some(other) = word.keys().find_map(|key| general.get(&key)) {
                // The review can explicitly approve one shadowed entry.
                // Never silently drop a second rule through the other spelling.
                if word
                    .keys()
                    .filter_map(|key| general.get(&key))
                    .any(|id| id != other)
                {
                    "conflict"
                } else {
                    row["general"] = json!(&globals[*other]);
                    "override"
                }
            } else {
                "new"
            };
            row["status"] = json!(status);
            row
        })
        .collect()
}

/// Read once, after a native picker or an explicit CLI argument. No FIFO, device,
/// remote Windows path or final symlink. The descriptor is also checked after open.
pub fn read_file(path: &Path) -> Option<String> {
    if !path.is_absolute() {
        return None;
    }
    let mut options = OpenOptions::new();
    options.read(true);
    #[cfg(unix)]
    {
        use std::os::unix::fs::OpenOptionsExt;
        options.custom_flags(libc::O_NOFOLLOW | libc::O_NONBLOCK);
    }
    #[cfg(windows)]
    let _parent = {
        use std::os::windows::fs::OpenOptionsExt;
        if !crate::windows::plain_name(path.file_name()?) {
            return None;
        }
        options.custom_flags(windows_sys::Win32::Storage::FileSystem::FILE_FLAG_OPEN_REPARSE_POINT);
        crate::windows::open_directory(path.parent()?, false).ok()?
    };
    if !path.symlink_metadata().ok()?.is_file() {
        return None;
    }
    let file = options.open(path).ok()?;
    #[cfg(windows)]
    crate::windows::file_info(&file).ok()?;
    let meta = file.metadata().ok()?;
    if !meta.is_file() || meta.len() > MAX_BYTES as u64 {
        return None;
    }
    let mut source = String::new();
    file.take(MAX_BYTES as u64 + 1)
        .read_to_string(&mut source)
        .ok()?;
    (source.len() <= MAX_BYTES).then_some(source)
}
