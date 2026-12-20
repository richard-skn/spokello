//! Explicit local spellings. Match whole words in the original text, never the output of another rule.
use std::{borrow::Cow, collections::HashMap};
use unicode_normalization::UnicodeNormalization;

pub type Alias = (String, String);

fn key(word: &str) -> String {
    word.nfc().collect::<String>().to_lowercase()
}

fn punctuation(c: char) -> bool {
    ".,:;!?…„“”«»()[]{}\"".contains(c)
}

pub fn code_like(text: &str) -> bool {
    text.contains(['=', '{', '}'])
        || ["()", " :: ", " --", "$(", "->", "&&", "||", "```", "~~~"]
            .iter()
            .any(|pattern| text.contains(pattern))
        || text.lines().any(|line| {
            matches!(
                line.split_whitespace().next(),
                Some(
                    "$" | "./"
                        | "git"
                        | "cargo"
                        | "npm"
                        | "pnpm"
                        | "yarn"
                        | "brew"
                        | "sudo"
                        | "ssh"
                        | "scp"
                        | "curl"
                        | "python"
                        | "python3"
                        | "docker"
                        | "podman"
                        | "rm"
                        | "mv"
                        | "cp"
                        | "mkdir"
                        | "chmod"
                        | "chown"
                        | "cd"
                )
            )
        })
}

/// Only compare complete runs of words. No partial names, substrings of URLs, path components,
/// e-mail addresses, inline code or matches across line breaks. Prefer the longest spoken form.
pub fn replace<'a>(source: &'a str, rules: &[Alias]) -> Cow<'a, str> {
    if rules.is_empty() || source.is_empty() || code_like(source) {
        return source.into();
    }
    let mut index = HashMap::<String, Vec<(Vec<String>, &str)>>::new();
    for (alias, term) in rules {
        let parts: Vec<_> = alias.split_whitespace().map(key).collect();
        if let Some(first) = parts.first() {
            let bucket = first.trim_end_matches(punctuation);
            if !bucket.is_empty() {
                index
                    .entry(bucket.to_owned())
                    .or_default()
                    .push((parts, term));
            }
        }
    }
    for group in index.values_mut() {
        group.sort_by_key(|(words, _)| {
            std::cmp::Reverse((words.len(), words.last().map(String::len)))
        });
    }

    let mut result = String::new();
    let mut cursor = 0;
    let mut copied = 0;
    let mut backticks = 0;
    while cursor < source.len() {
        let tail = source[cursor..].trim_start();
        let Some(first) = tail.split_whitespace().next() else {
            break;
        };
        let start = source.len() - tail.len();
        cursor = start + first.len();
        if first.contains('`') {
            // Markdown spans can use two delimiters to quote a literal single
            // backtick. Only a run of the original length closes the span.
            for run in first.split(|ch| ch != '`').filter(|run| !run.is_empty()) {
                if backticks == 0 {
                    backticks = run.len();
                } else if backticks == run.len() {
                    backticks = 0;
                }
            }
            continue;
        }
        if backticks != 0 || first.contains(['/', '@', '\\']) {
            continue;
        }
        let word = first.trim_start_matches(['„', '“', '«', '(', '[', '"']);
        let normalized = key(word);
        let Some(group) = index.get(normalized.trim_end_matches(punctuation)) else {
            continue;
        };
        let left = cursor - word.len();
        'rules: for (parts, term) in group {
            let mut remaining = &source[left..];
            let mut current = word;
            for expected in &parts[..parts.len() - 1] {
                if key(current) != *expected {
                    continue 'rules;
                }
                remaining = remaining[current.len()..].trim_start_matches([' ', '\t', '\u{a0}']);
                if remaining.starts_with(char::is_whitespace) {
                    continue 'rules;
                }
                let Some(next) = remaining.split_whitespace().next() else {
                    continue 'rules;
                };
                if next.contains(['/', '@', '\\', '`']) {
                    continue 'rules;
                }
                current = next;
            }
            let last = key(current);
            let Some(suffix) = last.strip_prefix(&parts[parts.len() - 1]) else {
                continue;
            };
            if !suffix.chars().all(punctuation) {
                continue;
            }
            cursor = source.len() - remaining.len() + current.len();
            let right = cursor - suffix.len();
            result.push_str(&source[copied..left]);
            result.push_str(term);
            if result.len() > 512 * 1024 {
                return source.into();
            }
            copied = right;
            break;
        }
    }
    if copied == 0 {
        return source.into();
    }
    result.push_str(&source[copied..]);
    if result.len() > 512 * 1024 {
        source.into()
    } else {
        result.into()
    }
}
