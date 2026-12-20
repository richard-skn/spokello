//! A bounded local comparison of displayed text. It cannot replace the
//! independent safety checks that decide whether a correction needs review.
use serde_json::{Value, json};
use unicode_segmentation::UnicodeSegmentation;

type Token<'a> = (usize, &'a str);
const WINDOW: usize = 128;
const MAX_ROWS: usize = 24;

fn words(text: &str) -> Vec<Token<'_>> {
    text.split_word_bound_indices()
        .filter(|(_, w)| !w.trim().is_empty())
        .collect()
}

// Find the first common word of a longest common subsequence, looking only a
// fixed distance ahead. A complete rewrite is shown as a single excerpt, not
// as invented word pairings. Memory is independent of the dictation length.
fn next_anchor(a: &[Token], b: &[Token]) -> (usize, usize) {
    if a.is_empty() || b.is_empty() {
        return (a.len(), b.len());
    }
    let (n, m) = (a.len().min(WINDOW), b.len().min(WINDOW));
    let mut scores = [[0u8; WINDOW + 1]; WINDOW + 1];
    for i in (0..n).rev() {
        for j in (0..m).rev() {
            scores[i][j] = if a[i].1 == b[j].1 {
                1 + scores[i + 1][j + 1]
            } else {
                scores[i + 1][j].max(scores[i][j + 1])
            };
        }
    }
    if scores[0][0] == 0 {
        return (a.len(), b.len());
    }
    let (mut i, mut j) = (0, 0);
    while a[i].1 != b[j].1 {
        if scores[i + 1][j] >= scores[i][j + 1] {
            i += 1
        } else {
            j += 1
        }
    }
    (i, j)
}

fn excerpt(text: &str, tokens: &[Token], short: &mut bool) -> String {
    let (Some((start, _)), Some((end, last))) = (tokens.first(), tokens.last()) else {
        return String::new();
    };
    let section = &text[*start..end + last.len()];
    if section.len() <= 192 {
        return section.to_owned();
    }
    *short = true;
    let head = section
        .grapheme_indices(true)
        .find(|(i, g)| i + g.len() > 92)
        .map_or(0, |(i, _)| i);
    let tail = section
        .grapheme_indices(true)
        .rev()
        .find(|(i, _)| section.len() - i > 92)
        .map_or(section.len(), |(i, g)| i + g.len());
    format!("{}…{}", &section[..head], &section[tail..])
}

/// Prefix/suffix provide bearings even for additions or removals. The original
/// remains available intact. Whitespace alone isn't presented as changed wording.
pub fn compare(original: &str, text: &str) -> Value {
    let (left, right) = (words(original), words(text));
    let (mut a, mut b) = (0, 0);
    let mut changes = Vec::new();
    let mut more = false;
    let mut shortened = false;
    loop {
        let start = a;
        while a < left.len() && b < right.len() && left[a].1 == right[b].1 {
            a += 1;
            b += 1;
        }
        if a == left.len() && b == right.len() {
            break;
        }
        if changes.len() == MAX_ROWS {
            more = true;
            break;
        }
        let (n, m) = next_anchor(&left[a..], &right[b..]);
        let mut same = 0;
        while same < 3
            && a + n + same < left.len()
            && b + m + same < right.len()
            && left[a + n + same].1 == right[b + m + same].1
        {
            same += 1;
        }
        changes.push(json!({
            "lead":excerpt(original,&left[start.max(a.saturating_sub(3))..a],&mut shortened),
            "from":excerpt(original,&left[a..a+n],&mut shortened),
            "to":excerpt(text,&right[b..b+m],&mut shortened),
            "tail":excerpt(original,&left[a+n..a+n+same],&mut shortened),
        }));
        a += n;
        b += m;
    }
    json!({"changes":changes,"more":more || shortened})
}
