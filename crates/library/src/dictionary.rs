//! Local, explicitly approved dictionary. No prompts, transcript mining or remote calls.
use super::*;
use crate::wordlist::{self, Word};
use rusqlite::params;
use std::collections::HashSet;

const BAD_WORD: Error =
    Error("Bitte verwende eine kurze Schreibweise ohne Pfad, Adresse oder Steuerzeichen.");
const BAD_LIST: Error =
    Error("Wähle eine UTF-8-Wortliste mit 1 bis 500 Einträgen und höchstens 256 KiB.");
const CHANGED: Error = Error("Die Liste hat sich geändert. Prüfe den Import erneut.");

fn scope<'a>(db: &Connection, v: &'a Value) -> DbResult<Option<&'a str>> {
    v.get("projectId").ok_or(INVALID)?;
    project(db, v)
}

fn enabled(db: &Connection) -> DbResult<bool> {
    Ok(db.query_row(
        "SELECT coalesce((SELECT dictionary_enabled FROM writing_options),1)",
        [],
        |r| r.get(0),
    )?)
}

fn word(v: &Value) -> DbResult<Word> {
    let alias = optional(v, "alias", 192)?.unwrap_or("");
    Word {
        term: required(v, "term", 192)?.into(),
        alias: alias.into(),
    }
    .checked()
    .ok_or(if alias.contains(',') {
        Error("Prüfe die erkannten Formen. Trenne bis zu acht verschiedene Varianten mit Kommas.")
    } else {
        BAD_WORD
    })
}

// Validate once per transaction, for either activation order. In particular,
// importing general terms must not give an existing project rule two targets.
fn check_overrides(db: &Connection) -> DbResult<()> {
    if db
        .prepare_cached(
            "WITH active AS MATERIALIZED (
            SELECT k.* FROM dictionary_keys k JOIN dictionary_words d ON d.id=k.id
         )
         SELECT 1 FROM active p JOIN active g ON g.spelling=p.spelling
         WHERE p.project_id IS NOT NULL AND g.project_id IS NULL
         GROUP BY p.id HAVING count(DISTINCT g.id)>1",
        )?
        .exists([])?
    {
        return Err(Error(
            "Eine Projektregel würde zwei allgemeine Einträge ersetzen.",
        ));
    }
    Ok(())
}

fn activate(db: &Connection, mut item: Value, active: bool) -> DbResult<Value> {
    let eid = id(&item)?;
    if active {
        word(&item)?;
        let pid = item["projectId"].as_str();
        // The comma in a legacy free-form alias never becomes implicit consent.
        if item["origin"] != "manual"
            || item["blocked"] != false
            || db
                .prepare_cached("SELECT 1 FROM knowledge WHERE id=?1 AND instr(alias, ',')>0")?
                .exists([eid])?
            || db
                .prepare_cached(
                    "SELECT 1 FROM dictionary_keys a JOIN knowledge b ON b.term_key=a.spelling
                 WHERE a.id=?1 AND b.blocked AND (b.project_id IS NULL OR b.project_id IS ?2)",
                )?
                .exists(params![eid, pid])?
        {
            return Err(Error(
                "Gesperrte oder gelernte Begriffe bitte zuerst bearbeiten.",
            ));
        }
        db.prepare_cached("INSERT OR IGNORE INTO dictionary_words VALUES(?1)")?
            .execute([eid])?;
    } else {
        db.execute("DELETE FROM dictionary_words WHERE id=?1", [eid])?;
    }
    item["enabled"] = json!(active);
    Ok(item)
}

fn save(db: &Connection, v: &Value, at: i64) -> DbResult<Value> {
    let pid = scope(db, v)?;
    let w = word(v)?;
    let mut forms = w.forms();
    let mut data =
        json!({"projectId":pid,"term":w.term,"alias":forms.next().unwrap_or(""),"createOnly":true});
    if let Some(key) = identifier(v, "id")? {
        data["id"] = json!(key);
    }
    if let Some(detail) = v.get("detail") {
        data["detail"] = detail.clone();
    }
    let mut item = knowledge::save(db, &data, at)?;
    let eid = id(&item)?;
    for (index, form) in (1_i64..).zip(forms) {
        let key = normalized(&knowledge::spelling(form, &w.term)?);
        if knowledge::blocked(db, pid, &key)? {
            return Err(Error("Diese Ersetzung enthält einen gesperrten Begriff."));
        }
        if db
            .prepare_cached(
                "SELECT 1 FROM dictionary_keys a JOIN knowledge k ON k.id=a.id
             WHERE a.project_id IS ?1 AND a.id<>?2 AND a.spelling=?3 AND k.origin='manual'",
            )?
            .exists(params![pid, eid, key])?
        {
            return Err(Error(
                "Diese Schreibweise ist in diesem Bereich bereits vergeben.",
            ));
        }
        db.execute(
            "INSERT INTO dictionary_variants(entry_id,position,form,form_key) VALUES(?1,?2,?3,?4)",
            params![eid, index, form, key],
        )?;
    }
    if w.alias.contains(',') {
        knowledge::check_alias_limit(db)?;
        item = knowledge::get(db, eid)?;
    }
    activate(db, item, flag(v, "enabled", true)?)
}

fn from_row(r: &Row<'_>) -> rusqlite::Result<Word> {
    Ok(Word {
        term: r.get(0)?,
        alias: r.get(1)?,
    })
}

// An explicit project gets first choice on either spelling. A block at
// either level suppresses the entire rule, including its alternate spelling.
fn rules(db: &Connection, pid: Option<&str>) -> DbResult<Vec<(String, String)>> {
    if !enabled(db)? {
        return Ok(Vec::new());
    }
    let mut stmt = db.prepare_cached(
        "SELECT k.term,k.forms FROM dictionary_words d JOIN dictionary_entries k ON k.id=d.id
         WHERE k.origin='manual' AND NOT k.blocked AND (k.project_id IS NULL OR k.project_id=?1)
         AND k.id NOT IN (SELECT id FROM dictionary_keys
             WHERE spelling IN (SELECT term_key FROM knowledge WHERE blocked AND (project_id IS NULL OR project_id=?1)))
         ORDER BY k.project_id IS NULL, k.term_key",
    )?;
    let mut seen = HashSet::new();
    let mut pairs = Vec::new();
    for row in stmt.query_map([pid], from_row)? {
        let w = row?;
        let term = normalized(&w.term);
        if w.keys().any(|key| seen.contains(&key)) {
            continue;
        }
        for form in w.forms() {
            let key = normalized(form);
            if key != term {
                seen.insert(key);
                pairs.push((form.to_owned(), w.term.clone()));
            }
        }
        seen.insert(term);
        pairs.push((w.term.clone(), w.term));
    }
    Ok(pairs)
}

impl Library {
    /// Take one local snapshot without another history purge, a JSON roundtrip
    /// or a cache which could outlive a project, privacy change or lock.
    pub fn dictionary_rules(&self, request: &Value) -> Result<Vec<(String, String)>, String> {
        if self.private_mode()? {
            return Ok(Vec::new());
        }
        public(scope(&self.db, request).and_then(|pid| rules(&self.db, pid)))
    }
}

fn preview(db: &Connection, pid: Option<&str>, words: &[Word]) -> DbResult<Vec<Value>> {
    let mut local = Vec::new();
    let mut global = Vec::new();
    let mut blocked = HashSet::new();
    let mut stmt = db.prepare_cached(
        "SELECT term,forms,blocked,project_id IS ?1,term_key,
            EXISTS(SELECT 1 FROM dictionary_words d WHERE d.id=k.id)
         FROM dictionary_entries k WHERE (project_id IS NULL OR project_id=?1)",
    )?;
    let mut rows = stmt.query([pid])?;
    while let Some(row) = rows.next()? {
        if row.get::<_, bool>(2)? {
            blocked.insert(row.get::<_, String>(4)?);
        } else if row.get::<_, bool>(3)? {
            local.push(from_row(row)?);
        } else if row.get::<_, bool>(5)?
            && let Some(w) = from_row(row)?.checked()
        {
            global.push(w);
        }
    }
    Ok(wordlist::classify(words, &local, &global, &blocked))
}

fn selection(v: &Value) -> DbResult<&[Value]> {
    let list = v
        .as_array()
        .filter(|a| (1..=wordlist::MAX_ENTRIES).contains(&a.len()))
        .ok_or(INVALID)?;
    Ok(list)
}

fn apply(db: &Connection, v: &Value, at: i64) -> DbResult<Value> {
    let pid = scope(db, v)?;
    let rows = selection(&v["rows"])?;
    let words = rows.iter().map(word).collect::<DbResult<Vec<_>>>()?;
    // Re-run under Library's write transaction. Never apply a partial import,
    // accept changed shadowed entries, or rely on the checkboxes as validation.
    let plan = preview(db, pid, &words)?;
    if plan != rows
        || plan
            .iter()
            .any(|row| !matches!(row["status"].as_str(), Some("new" | "override")))
    {
        return Err(CHANGED);
    }
    for word in words {
        save(
            db,
            &json!({"term":word.term,"alias":word.alias,"projectId":pid}),
            at,
        )?;
    }
    Ok(json!({"added":plan.len()}))
}

fn export(db: &Connection, v: &Value) -> DbResult<Value> {
    let pid = scope(db, v)?;
    let ids = selection(&v["ids"])?;
    let mut stmt=db.prepare_cached(
        "SELECT k.term,k.forms FROM dictionary_words d JOIN dictionary_entries k ON d.id=k.id
         WHERE k.project_id IS ?1 AND NOT k.blocked AND k.origin='manual'
           AND k.id NOT IN (SELECT id FROM dictionary_keys
               WHERE spelling IN (SELECT term_key FROM knowledge WHERE blocked AND (project_id IS NULL OR project_id=?1)))
           AND d.id IN (SELECT value FROM json_each(?2)) ORDER BY k.term_key")?;
    let mut entries = Vec::new();
    for row in stmt.query_map(params![pid, serde_json::to_string(ids)?], from_row)? {
        entries.push(row?.checked().ok_or(BAD_WORD)?);
    }
    if entries.len() != ids.len() {
        return Err(CHANGED);
    }
    let exported = wordlist::snapshot(&entries);
    if exported.to_string().len() > wordlist::MAX_BYTES {
        return Err(BAD_LIST);
    }
    Ok(exported)
}

pub(super) fn call(db: &Connection, op: &str, v: &Value, s: &Settings, at: i64) -> DbResult<Value> {
    if s.private_mode {
        return match op {
            "dictionaryInfo" => Ok(json!({"enabled":false})),
            _ => Err(INVALID),
        };
    }
    match op {
        "dictionaryInfo" => Ok(json!({"enabled":enabled(db)?})),
        "setDictionaryEnabled" => {
            let value = v["enabled"].as_bool().ok_or(INVALID)?;
            db.execute("INSERT INTO writing_options(singleton,dictionary_enabled) VALUES(1,?1)
                ON CONFLICT(singleton) DO UPDATE SET dictionary_enabled=excluded.dictionary_enabled",[value])?;
            Ok(json!({"enabled":value}))
        }
        "saveDictionaryWord" | "setDictionaryWord" | "dictionaryApply" => {
            let reply = match op {
                "dictionaryApply" => apply(db, v, at)?,
                "saveDictionaryWord" => save(db, v, at)?,
                _ => activate(
                    db,
                    knowledge::get(db, id(v)?)?,
                    v["enabled"].as_bool().ok_or(INVALID)?,
                )?,
            };
            if reply["enabled"] != false {
                check_overrides(db)?;
            }
            Ok(reply)
        }
        "dictionaryPreview" => {
            let source = v["source"].as_str().ok_or(INVALID)?;
            let words = wordlist::parse(source).ok_or(BAD_LIST)?;
            Ok(Value::Array(preview(db, scope(db, v)?, &words)?))
        }
        "dictionaryExport" => export(db, v),
        _ => Err(INVALID),
    }
}
