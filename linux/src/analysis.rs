//! Local extracts and validated provider proposals, kept separate from the source text.
use super::*;
use serde::Deserialize;

const INVALID: &str = "Die Analyse ist unvollständig. Der ursprüngliche Text bleibt erhalten.";

#[derive(Default, Deserialize)]
#[serde(deny_unknown_fields)]
struct Report {
    points: Vec<String>,
    decisions: Vec<String>,
    tasks: Vec<String>,
}

fn clean_time(s: &str) -> &str {
    let Some((time, rest)) = s.trim().strip_prefix('[').and_then(|v| v.split_once(']')) else {
        return s.trim();
    };
    if time.len() <= 10
        && time.contains(':')
        && time.bytes().all(|c| c.is_ascii_digit() || c == b':')
    {
        rest.trim()
    } else {
        s.trim()
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum Topic {
    Point,
    Decision,
    Task,
}

// Language hints describe the transcript, never the interface. Only use an
// explicit label or an unambiguous opening phrase. Keep the quoted text intact.
fn cue(sentence: &str) -> Option<(Topic, &str)> {
    if let Some((label, text)) = sentence.split_once([':', '：']) {
        match label.trim_end() {
            "beschluss" | "entscheidung" | "decision" | "decisión" | "décision" | "decisione"
            | "decisão" | "决定" | "决议" | "決定" | "決定事項" => {
                return Some((Topic::Decision, text));
            }
            "aufgabe" | "nächster schritt" | "to-do" | "todo" | "task" | "action item"
            | "next step" | "tarea" | "próximo paso" | "à faire" | "tâche" | "prochaine étape"
            | "compito" | "prossimo passo" | "tarefa" | "próximo passo" | "任务" | "待办"
            | "待办事项" | "下一步" | "タスク" | "次のステップ" => {
                return Some((Topic::Task, text));
            }
            _ => (),
        }
    }
    for prefix in [
        "wir entscheiden uns ",
        "wir haben entschieden ",
        "wir haben beschlossen ",
        "wir beschließen ",
        "wir einigen uns ",
        "wir haben vereinbart ",
        "es wurde beschlossen ",
        "we decided to ",
        "we decided that ",
        "we have decided to ",
        "we've decided to ",
        "we agreed to ",
        "hemos decidido ",
        "nous avons décidé de ",
        "nous avons décidé d'",
        "abbiamo deciso di ",
        "ficou decidido que ",
        "我们决定",
    ] {
        if let Some(detail) = sentence.strip_prefix(prefix) {
            return Some((Topic::Decision, detail));
        }
    }
    for prefix in [
        "ich übernehme ",
        "ich kümmere mich um ",
        "nächster schritt ist ",
        "bitte ",
        "i will take care of ",
        "i'll take care of ",
        "me encargo de ",
        "je m'occupe de ",
        "mi occupo di ",
        "vou cuidar de ",
        "我负责",
    ] {
        if let Some(detail) = sentence.strip_prefix(prefix) {
            return Some((Topic::Task, detail));
        }
    }
    let (name, rest) = sentence.split_once(' ')?;
    if !name.chars().all(char::is_alphabetic)
        || matches!(
            name,
            "niemand" | "keiner" | "keine" | "wer" | "jemand" | "wann" | "vielleicht"
        )
    {
        return None;
    }
    rest.strip_prefix("übernimmt ")
        .or_else(|| rest.strip_prefix("kümmert sich um "))
        .map(|text| (Topic::Task, text))
}

fn topic(sentence: &str) -> Topic {
    if sentence.contains(['?', '？', '¿']) {
        return Topic::Point;
    }
    let lower = sentence.to_lowercase().replace('’', "'").replace(',', " ");
    let normalized = lower.split_whitespace().collect::<Vec<_>>().join(" ");
    let Some((kind, detail)) = cue(&normalized) else {
        return Topic::Point;
    };
    let detail = detail.trim_matches(|c: char| !c.is_alphanumeric());
    if detail.chars().filter(|c| c.is_alphabetic()).take(2).count() < 2
        || matches!(
            detail,
            "none" | "pending" | "tbd" | "offen" | "未定" | "なし" | "暂无" | "待定"
        )
        || ["不了", "的", "没有", "暂无"]
            .iter()
            .any(|s| detail.starts_with(s))
        || ["吗", "ますか", "ですか", "ありません"]
            .iter()
            .any(|s| detail.ends_with(s))
        || [
            "nicht entschieden",
            "noch offen",
            "keine entscheidung",
            "not decided",
            "not yet decided",
            "no decision",
            "undecided",
            "no se ha decidido",
            "sin decidir",
            "ninguna decisión",
            "pas décidé",
            "aucune décision",
            "non décidé",
            "nessuna decisione",
            "non deciso",
            "non è stato deciso",
            "não foi decidido",
            "sem decisão",
            "não decidido",
            "未决定",
            "没决定",
            "没有决定",
            "待定",
            "未定",
            "未決定",
            "決まっていな",
            "決定していな",
        ]
        .iter()
        .any(|term| detail.contains(term))
    {
        return Topic::Point;
    }
    // A decision against a proposal is a decision. Declining a task is not a commitment.
    if kind == Topic::Task
        && detail.split(|c: char| !c.is_alphabetic()).any(|word| {
            matches!(
                word,
                "nicht"
                    | "nichts"
                    | "kein"
                    | "keine"
                    | "keinen"
                    | "niemand"
                    | "not"
                    | "no"
                    | "pas"
                    | "non"
                    | "não"
            )
        })
    {
        return Topic::Point;
    }
    kind
}

/// Keep periods inside a numeric date or decimal in the same sentence.
fn sentences(line: &str) -> impl Iterator<Item = &str> {
    let text = clean_time(line);
    let mut offset = 0;
    text.split_inclusive(move |ch: char| {
        let i = offset;
        offset += ch.len_utf8();
        if ch == '.'
            && i > 0
            && text.as_bytes()[i - 1].is_ascii_digit()
            && text.as_bytes().get(i + 1).is_some_and(u8::is_ascii_digit)
        {
            return false;
        }
        matches!(ch, '.' | '!' | '?' | '。' | '！' | '？')
    })
}

impl Report {
    fn local(text: &str, meeting: bool) -> Self {
        let mut report = Self::default();
        for sentence in text.lines().flat_map(sentences) {
            let value = sentence.trim();
            if !value.chars().any(char::is_alphanumeric) {
                continue;
            }
            let mut phrase = value.chars().take(320).collect::<String>();
            let category = if phrase.len() != value.len() {
                phrase.push('…');
                Topic::Point
            } else if meeting {
                topic(value)
            } else {
                Topic::Point
            };
            let (list, limit) = match category {
                Topic::Decision => (&mut report.decisions, 12),
                Topic::Task => (&mut report.tasks, 20),
                Topic::Point => (&mut report.points, 5),
            };
            if list.len() < limit && !list.contains(&phrase) {
                list.push(phrase)
            }
            if !meeting && report.points.len() == 5 {
                break;
            }
        }
        report
    }
    fn decode(response: &str) -> Result<Self> {
        if response.len() > 96 * 1024 {
            return Err(INVALID.into());
        }
        let raw = response.trim();
        let raw = raw
            .strip_prefix("```json")
            .or_else(|| raw.strip_prefix("```"))
            .and_then(|s| s.strip_suffix("```"))
            .unwrap_or(raw);
        let report: Self = serde_json::from_str(raw).map_err(|_| INVALID)?;
        for list in [&report.points, &report.decisions, &report.tasks] {
            if list.len() > 120
                || list.iter().any(|value| {
                    value.trim().is_empty()
                        || value.chars().count() > 1200
                        || value.contains(char::is_control)
                })
            {
                return Err(INVALID.into());
            }
        }
        Ok(report)
    }
    fn render(self, meeting: bool) -> Result<String> {
        let mut groups = Vec::new();
        for (title, items) in [
            (tr!("Stichpunkte"), self.points),
            (tr!("Entscheidungen"), self.decisions),
            (tr!("Aufgaben"), self.tasks),
        ] {
            if items.is_empty() {
                continue;
            }
            let bullets = items
                .into_iter()
                .map(|s| format!("• {s}"))
                .collect::<Vec<_>>()
                .join("\n");
            groups.push(if meeting {
                format!("{title}\n{bullets}")
            } else {
                bullets
            });
        }
        if groups.is_empty() {
            return Err(INVALID.into());
        }
        Ok(groups.join("\n\n"))
    }
}

/// "Append to transcript" saves the accepted report in the note itself.
/// Prefer those bullet groups to regenerating a proposal from raw speech.
pub fn saved_meeting_summary(input: &str) -> Result<String> {
    let normalized = input.replace("\r\n", "\n");
    let headings = ["Stichpunkte", "Entscheidungen", "Aufgaben"];
    let mut before = headings.len();
    let mut sections = Vec::new();
    // Scan the latest report in reverse render order, excluding older drafts.
    for block in normalized.trim().rsplit("\n\n") {
        let rank = block.split_once('\n').and_then(|(heading, items)| {
            if items.is_empty() || !items.lines().all(|line| line.starts_with("• ")) {
                return None;
            }
            headings[..before]
                .iter()
                .position(|key| i18n::matches_label(key, heading))
        });
        if let Some(index) = rank {
            before = index;
            sections.push(block);
        } else if !sections.is_empty() {
            break;
        }
    }
    if sections.is_empty() {
        Report::local(input, true).render(true)
    } else {
        sections.reverse();
        Ok(sections.join("\n\n"))
    }
}

pub fn propose(engine: &Engine, action: &str, model: &str, input: &str) -> Result<String> {
    if input.trim().is_empty() {
        return Err(INVALID.into());
    }
    if model.is_empty() {
        if !matches!(action, "meeting" | "summary") {
            return Err(tr!("Wähle unter „Audio & Sprache“ ein Textmodell.").into());
        }
        return Report::local(input, action == "meeting").render(action == "meeting");
    }
    if engine.call("settings", Value::Null)?["privateMode"] != false {
        return Err(tr!("Im Privatmodus bleibt der Text auf diesem Gerät.").into());
    }
    let value = engine.call(
        "transform",
        json!({"action":action,"textModel":model,"text":input}),
    )?;
    let response = value
        .as_str()
        .filter(|s| !s.trim().is_empty() && !s.contains('\0'))
        .ok_or(INVALID)?;
    if action == "meeting" {
        Report::decode(response)?.render(true)
    } else {
        Ok(response.to_owned())
    }
}
