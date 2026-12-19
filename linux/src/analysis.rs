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

impl Report {
    fn local(text: &str, meeting: bool) -> Self {
        let mut report = Self::default();
        for sentence in text
            .lines()
            .flat_map(|s| clean_time(s).split_inclusive(['.', '!', '?']))
        {
            let value = sentence.trim();
            if !value.chars().any(char::is_alphanumeric) {
                continue;
            }
            let mut phrase = value.chars().take(320).collect::<String>();
            if phrase.len() != value.len() {
                phrase.push('…')
            }
            let lower = phrase.to_lowercase();
            let mentions = |terms: &[&str]| terms.iter().any(|term| lower.contains(term));
            let uncertain = lower.ends_with('?')
                || mentions(&[
                    "nicht entschieden",
                    "noch offen",
                    "keine entscheidung",
                    "not decided",
                ]);
            let (list, limit) = if meeting
                && !uncertain
                && mentions(&[
                    "beschlossen",
                    "entschieden",
                    "wir entscheiden",
                    "entscheidung:",
                    "vereinbart",
                    "wir einigen",
                    "we decided",
                    "agreed to",
                ]) {
                (&mut report.decisions, 12)
            } else if meeting
                && !uncertain
                && mentions(&[
                    "aufgabe",
                    "übernimmt",
                    "übernehme",
                    "kümmert sich",
                    "bis morgen",
                    "bitte ",
                    "to-do",
                    "todo:",
                    "action item",
                    "will follow up",
                ])
            {
                (&mut report.tasks, 20)
            } else {
                (&mut report.points, 5)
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
            ("Stichpunkte", self.points),
            ("Entscheidungen", self.decisions),
            ("Aufgaben", self.tasks),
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

pub fn propose(engine: &Engine, action: &str, model: &str, input: &str) -> Result<String> {
    if input.trim().is_empty() {
        return Err(INVALID.into());
    }
    if model.is_empty() {
        if !matches!(action, "meeting" | "summary") {
            return Err("Wähle unter „Audio & Sprache“ ein Textmodell.".into());
        }
        return Report::local(input, action == "meeting").render(action == "meeting");
    }
    if engine.call("settings", Value::Null)?["privateMode"] != false {
        return Err("Im Privatmodus bleibt der Text auf diesem Gerät.".into());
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
