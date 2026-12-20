use super::*;
use rusqlite::params;
use std::collections::{HashMap, HashSet};
use whisperless_credentials::sensitive_for_transfer as sensitive;

const FIELDS: &str = "SELECT id,term,detail,project_id,origin,uses,blocked,created_at,updated_at,last_used_at,(SELECT forms FROM dictionary_entries WHERE id=vocabulary.id),EXISTS (SELECT 1 FROM dictionary_words w WHERE w.id=vocabulary.id) FROM vocabulary";

fn row(r: &Row<'_>) -> rusqlite::Result<Value> {
    Ok(
        json!({"id":r.get::<_,String>(0)?,"term":r.get::<_,String>(1)?,
        "detail":r.get::<_,String>(2)?,"projectId":r.get::<_,Option<String>>(3)?,
        "origin":r.get::<_,String>(4)?,"uses":r.get::<_,i64>(5)?,
        "blocked":r.get::<_,bool>(6)?,"createdAt":r.get::<_,i64>(7)?,
        "updatedAt":r.get::<_,i64>(8)?,"lastUsedAt":r.get::<_,Option<i64>>(9)?,
        "alias":r.get::<_,String>(10)?,"enabled":r.get::<_,bool>(11)?}),
    )
}

pub(super) fn get(db: &Connection, entry: &str) -> DbResult<Value> {
    db.prepare_cached(&format!("{FIELDS} WHERE id=?1"))?
        .query_row([entry], row)
        .optional()?
        .ok_or(MISSING)
}

pub(super) fn spelling(value: &str, term: &str) -> DbResult<String> {
    if value.contains(['<', '>']) || value.chars().any(char::is_control) {
        return Err(INVALID);
    }
    let alias = value.split_whitespace().collect::<Vec<_>>().join(" ");
    if alias.is_empty() {
        return Ok(alias);
    }
    if alias.chars().filter(|c| c.is_alphanumeric()).count() < 2 {
        return Err(Error(
            "Die erkannte Schreibweise braucht mindestens zwei Buchstaben oder Ziffern.",
        ));
    }
    if alias.nfc().eq(term.nfc()) {
        return Err(Error(
            "Die erkannte Schreibweise entspricht bereits dem Begriff.",
        ));
    }
    let key = normalized(&alias);
    if sensitive(&key)
        || [
            "bearer ",
            "passwort:",
            "passwort=",
            "password:",
            "password=",
            "token:",
            "token=",
            "api_key=",
            "api-key:",
            "private key-----",
        ]
        .iter()
        .any(|pattern| key.contains(pattern))
    {
        return Err(Error(
            "Mögliche Zugangsdaten erkannt. Der Inhalt wird nicht gespeichert.",
        ));
    }
    Ok(alias)
}

// Bound the effective dictionary, not the sum of unrelated projects.
pub(super) fn check_alias_limit(db: &Connection) -> DbResult<()> {
    let count: i64 = db
        .prepare_cached(
            "WITH globals AS (SELECT alias_key FROM dictionary_aliases WHERE project_id IS NULL)
         SELECT (SELECT count(*) FROM globals) + coalesce((
             SELECT count(*) AS n FROM dictionary_aliases
             WHERE project_id IS NOT NULL AND alias_key NOT IN (SELECT alias_key FROM globals)
             GROUP BY project_id ORDER BY n DESC LIMIT 1
         ), 0)",
        )?
        .query_row([], |r| r.get(0))?;
    if count > 256 {
        return Err(Error(
            "Pro Projekt sind zusammen mit den allgemeinen Einträgen bis zu 256 Ersetzungen möglich.",
        ));
    }
    Ok(())
}

pub(super) fn save(db: &Connection, v: &Value, at: i64) -> DbResult<Value> {
    let eid = identifier(v, "id")?;
    let existing = eid.map(|id| get(db, id)).transpose()?;
    let old = existing.as_ref().unwrap_or(&Value::Null);
    let term = required(if v.get("term").is_some() { v } else { old }, "term", 192)?.trim();
    if term.contains(['<', '>']) || term.chars().any(char::is_control) {
        return Err(INVALID);
    }
    let detail = optional(
        if v.get("detail").is_some() { v } else { old },
        "detail",
        1024,
    )?
    .unwrap_or("")
    .trim();
    let pid = project(db, if v.get("projectId").is_some() { v } else { old })?;
    let key = normalized(term);
    let conflict: Option<(String, bool, String)> = db
        .prepare_cached(
            "SELECT id,blocked,alias FROM knowledge WHERE project_id IS ?1 AND term_key=?2",
        )?
        .query_row(params![pid, key], |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?)))
        .optional()?;
    if let Some((_, true, _)) = conflict {
        return Err(Error(
            "Dieser Begriff ist gesperrt. Bitte zuerst freigeben.",
        ));
    }
    if let Some((other, _, _)) = &conflict
        && (eid.is_some_and(|sid| sid != other)
            || (eid.is_none()
                && flag(v, "createOnly", false)?
                && db
                    .prepare_cached("SELECT 1 FROM vocabulary WHERE id=?1")?
                    .exists([other])?))
    {
        return Err(Error(
            "Dieser Begriff existiert bereits im gewählten Bereich.",
        ));
    }
    let prior = old["alias"]
        .as_str()
        .or_else(|| conflict.as_ref().map(|c| c.2.as_str()))
        .unwrap_or("");
    let alias = spelling(optional(v, "alias", 192)?.unwrap_or(prior), term)?;
    if eid.is_none() && !prior.is_empty() && prior != alias {
        return Err(Error(
            "Bitte die bestehende Ersetzung im Wörterbuch bearbeiten.",
        ));
    }
    let alias_key = (!alias.is_empty()).then(|| normalized(&alias));
    if let Some(source) = &alias_key
        && (blocked(db, pid, source)? || blocked(db, pid, &key)?)
    {
        return Err(Error("Diese Ersetzung enthält einen gesperrten Begriff."));
    }
    let target = eid.or_else(|| conflict.as_ref().map(|x| x.0.as_str()));
    if db
        .prepare_cached(
            "SELECT 1 FROM dictionary_aliases WHERE project_id IS ?1 AND id IS NOT ?2 AND alias_key IN (?3,?4)
             UNION ALL SELECT 1 FROM knowledge WHERE project_id IS ?1 AND id IS NOT ?2
             AND term_key=?4 AND origin='manual'",
        )?
        .exists(params![pid, target, key, alias_key])?
    {
        return Err(Error(
            "Diese Schreibweise ist in diesem Bereich bereits vergeben.",
        ));
    }
    let eid = if let Some(existing) = target {
        if old["blocked"] == true {
            return Err(Error("Gesperrte Begriffe bitte zuerst freigeben."));
        }
        db.execute("UPDATE knowledge SET term=?1,term_key=?2,detail=?3,project_id=?4,origin='manual',updated_at=?5,
            alias=?6,alias_key=?7 WHERE id=?8",params![term,key,detail,pid,at,alias,alias_key,existing])?;
        db.execute("DELETE FROM evidence WHERE entry_id=?1", [existing])?;
        existing.to_owned()
    } else {
        db.prepare_cached(
            "INSERT INTO knowledge(term,term_key,detail,project_id,origin,created_at,updated_at,alias,alias_key)
            VALUES(?1,?2,?3,?4,'manual',?5,?5,?6,?7) RETURNING id")?.query_row(
            params![term, key, detail, pid, at, alias, alias_key],
            |r| r.get(0),
        )?
    };
    if alias_key.is_some() {
        check_alias_limit(db)?;
    }
    get(db, &eid)
}

pub(super) fn blocked(db: &Connection, pid: Option<&str>, key: &str) -> DbResult<bool> {
    Ok(db.prepare_cached("SELECT 1 FROM knowledge WHERE blocked AND term_key=?1 AND (project_id IS NULL OR project_id IS ?2)")?
        .exists(params![key,pid])?)
}

fn remember(
    db: &Connection,
    source: &str,
    pid: Option<&str>,
    term: &str,
    correction: bool,
    at: i64,
) -> DbResult<bool> {
    let key = normalized(term);
    if blocked(db, pid, &key)? {
        return Ok(false);
    }
    if db
        .prepare_cached(
            "SELECT 1 FROM dictionary_keys a JOIN knowledge k ON k.id=a.id
         WHERE (a.project_id IS NULL OR a.project_id IS ?2) AND k.origin='manual' AND a.spelling=?1",
        )?
        .exists(params![key, pid])?
    {
        return Ok(false);
    }
    let origin = if correction { "correction" } else { "history" };
    db.execute("INSERT OR IGNORE INTO knowledge(term,term_key,detail,project_id,origin,created_at,updated_at)
        VALUES(?1,?2,'',?3,?4,?5,?5)",params![term,key,pid,origin,at])?;
    let eid: String = db.query_row(
        "SELECT id FROM knowledge WHERE project_id IS ?1 AND term_key=?2",
        params![pid, key],
        |r| r.get(0),
    )?;
    let changed=db.execute("INSERT INTO evidence(entry_id,dictation_id,corrected) VALUES(?1,?2,?3)
        ON CONFLICT(entry_id,dictation_id) DO UPDATE SET corrected=1 WHERE excluded.corrected AND NOT corrected",
        params![eid,source,correction])? > 0;
    if changed {
        db.execute("UPDATE knowledge SET updated_at=?1,origin=CASE WHEN ?2 THEN 'correction' ELSE origin END,
            term=CASE WHEN ?2 THEN ?3 ELSE term END WHERE id=?4",params![at,correction,term,eid])?;
    }
    Ok(changed)
}

pub(super) fn forget_source(db: &Connection, source: &str) -> DbResult<()> {
    db.execute("DELETE FROM evidence WHERE dictation_id=?1", [source])?;
    db.execute(
        "DELETE FROM knowledge WHERE NOT blocked AND origin!='manual'
        AND NOT EXISTS (SELECT 1 FROM evidence WHERE entry_id=knowledge.id)",
        [],
    )?;
    db.execute(
        "UPDATE knowledge SET origin='history' WHERE NOT blocked AND origin='correction'
        AND NOT EXISTS (SELECT 1 FROM evidence WHERE entry_id=knowledge.id AND corrected)",
        [],
    )?;
    Ok(())
}

// Deliberately narrow: no addresses, links, numbers, paths, secrets or ordinary sentences.
fn candidate(s: &str) -> bool {
    let len = s.chars().count();
    (3..=48).contains(&len)
        && s.chars().all(|c| c.is_alphabetic() || c == '-')
        && !s.starts_with('-')
        && !s.ends_with('-')
        && !sensitive(s)
        && !matches!(
            normalized(s).as_str(),
            "bitte"
                | "danke"
                | "das"
                | "der"
                | "den"
                | "die"
                | "ein"
                | "eine"
                | "einen"
                | "ich"
                | "wir"
                | "sie"
                | "nicht"
                | "noch"
                | "nur"
                | "keine"
                | "kein"
                | "nein"
                | "ja"
                | "doch"
                | "und"
                | "oder"
                | "jetzt"
                | "heute"
                | "gestern"
                | "morgen"
                | "montag"
                | "dienstag"
                | "mittwoch"
                | "donnerstag"
                | "freitag"
                | "samstag"
                | "sonntag"
                | "the"
                | "this"
                | "please"
                | "yes"
                | "not"
                | "never"
                | "but"
                | "and"
        )
}

fn terms(text: &str) -> impl Iterator<Item = &str> {
    text.split_whitespace()
        .map(|part| part.trim_matches(|c: char| ",.!?:;()[]{}„“”«»\"'".contains(c)))
        .filter(|s| s.chars().any(char::is_uppercase) && candidate(s))
}

pub(super) fn observe(
    db: &Connection,
    source: &str,
    pid: &str,
    raw: &str,
    at: i64,
) -> DbResult<()> {
    let mut seen = HashSet::new();
    let candidates = terms(raw).filter(|s| seen.insert(normalized(s))).take(24);
    for term in candidates {
        remember(db, source, Some(pid), term, false, at)?;
    }
    Ok(())
}

fn has_corrections(db: &Connection) -> DbResult<bool> {
    Ok(db
        .prepare_cached("SELECT 1 FROM temp.sqlite_schema WHERE name='personal_corrections'")?
        .exists([])?)
}

fn clear_corrections(db: &Connection) -> DbResult<()> {
    if has_corrections(db)? {
        db.execute("DELETE FROM temp.personal_corrections", [])?;
    }
    Ok(())
}

// Library::open uses temp_store=MEMORY. Keep only the spelling and its source, never a second transcript.
fn propose(db: &Connection, source: &str, wrong: &str, term: &str) -> DbResult<bool> {
    let key = normalized(term);
    let prior = normalized(wrong);
    if db
        .prepare_cached("SELECT 1 FROM dictionary_keys WHERE spelling IN (?1,?2)")?
        .exists(params![key, prior])?
    {
        return Ok(false);
    }
    if !has_corrections(db)? {
        db.execute_batch(
            "CREATE TEMP TABLE personal_corrections (
                source TEXT PRIMARY KEY, term TEXT NOT NULL, term_key TEXT UNIQUE NOT NULL, prior TEXT NOT NULL
             ) STRICT;
             CREATE TEMP TRIGGER correction_removed AFTER DELETE ON main.history BEGIN
                DELETE FROM personal_corrections WHERE source=old.id;
             END;
             CREATE TEMP TRIGGER correction_changed AFTER UPDATE ON main.history BEGIN
                DELETE FROM personal_corrections WHERE source=old.id;
             END;
             CREATE TEMP TRIGGER corrections_paused BEFORE INSERT ON main.settings
             WHEN json_extract(new.value,'$.privateMode') OR NOT json_extract(new.value,'$.learning') BEGIN
                DELETE FROM personal_corrections;
             END;
             CREATE TEMP TRIGGER correction_saved AFTER INSERT ON main.knowledge BEGIN
                DELETE FROM personal_corrections WHERE term_key IN (new.term_key,new.alias_key)
                    OR prior IN (new.term_key,new.alias_key);
             END;
             CREATE TEMP TRIGGER correction_variant AFTER INSERT ON main.dictionary_variants BEGIN
                DELETE FROM personal_corrections WHERE term_key=new.form_key OR prior=new.form_key;
             END;
             CREATE TEMP TRIGGER correction_edited AFTER UPDATE OF term_key,alias_key ON main.knowledge BEGIN
                DELETE FROM personal_corrections WHERE term_key IN (new.term_key,new.alias_key)
                    OR prior IN (new.term_key,new.alias_key);
             END;",
        )?;
    }
    let added = db.execute(
        "INSERT OR IGNORE INTO temp.personal_corrections VALUES(?1,?2,?3,?4)",
        params![source, term, key, prior],
    )?;
    db.execute(
        "DELETE FROM temp.personal_corrections WHERE rowid NOT IN
        (SELECT rowid FROM temp.personal_corrections ORDER BY rowid DESC LIMIT 20)",
        [],
    )?;
    Ok(added != 0)
}

// Suggestions never create vocabulary or evidence. Source permissions are fixed at record time.
fn suggestions(db: &Connection, s: &Settings) -> DbResult<Value> {
    if !s.learning || s.private_mode || s.history_days == 0 {
        return Ok(json!([]));
    }
    let mut stmt = db.prepare_cached(
        "SELECT raw_text FROM history
        WHERE learning_scope=1 AND project_id IS NULL AND failed=0 AND length(raw_text)>0
        ORDER BY created_at DESC,rowid DESC LIMIT 200",
    )?;
    let mut rows = stmt.query([])?;
    let mut hits: HashMap<String, (String, u32)> = HashMap::new();
    while let Some(row) = rows.next()? {
        let raw = row.get_ref(0)?.as_str().map_err(|_| INVALID)?;
        let mut seen = HashSet::new();
        // A capital initial alone is common in German nouns. Prefer distinct technical forms.
        for term in terms(raw)
            .filter(|t| t.contains('-') || t.chars().skip(1).any(char::is_uppercase))
            .filter(|t| seen.insert(normalized(t)))
            .take(24)
        {
            let entry = hits
                .entry(normalized(term))
                .or_insert_with(|| (term.to_owned(), 0));
            entry.1 += 1;
        }
    }
    let mut results = Vec::new();
    if has_corrections(db)? {
        let mut corrections = db.prepare_cached(
            "SELECT term,term_key,prior FROM temp.personal_corrections ORDER BY rowid DESC",
        )?;
        let mut rows = corrections.query([])?;
        while let Some(row) = rows.next()? {
            hits.remove(&row.get::<_, String>(1)?);
            hits.remove(&row.get::<_, String>(2)?);
            results.push(json!({"term":row.get::<_,String>(0)?,"hits":1,"correction":true}));
        }
    }
    let mut existing =
        db.prepare_cached("SELECT 1 FROM dictionary_keys WHERE spelling=?1 LIMIT 1")?;
    let mut ranked = Vec::new();
    for (key, (term, count)) in hits {
        if count >= 2 && !existing.exists([&key])? {
            ranked.push((std::cmp::Reverse(count), term));
        }
    }
    ranked.sort_unstable();
    results.extend(
        ranked
            .into_iter()
            .take(20 - results.len())
            .map(|(count, term)| json!({"term":term,"hits":count.0})),
    );
    Ok(Value::Array(results))
}

fn single_change<'a>(before: &'a str, after: &'a str) -> Option<(&'a str, &'a str)> {
    let mut diff = None;
    let mut left = before.split_whitespace();
    let mut right = after.split_whitespace();
    loop {
        match (left.next(), right.next()) {
            (Some(a), Some(b)) if a == b => (),
            (Some(a), Some(b)) if diff.is_none() => {
                let trim = |c: char| ",.!?:;()[]{}„“”«»\"'".contains(c);
                let a = a.trim_matches(trim);
                let b = b.trim_matches(trim);
                if a == b || !candidate(a) || !candidate(b) {
                    return None;
                }
                // Keep one plausible spelling change, never "Tuesday -> Thursday".
                let a_chars: Vec<char> = normalized(a).chars().collect();
                let b_chars: Vec<char> = normalized(b).chars().collect();
                let mut costs: Vec<usize> = (0..=b_chars.len()).collect();
                for (i, x) in a_chars.iter().enumerate() {
                    let mut prev = costs[0];
                    costs[0] = i + 1;
                    for (j, y) in b_chars.iter().enumerate() {
                        let old = costs[j + 1];
                        costs[j + 1] = (old.min(costs[j]) + 1).min(prev + usize::from(x != y));
                        prev = old;
                    }
                }
                if costs[b_chars.len()] > (a_chars.len().min(b_chars.len()) / 3).clamp(1, 3) {
                    return None;
                }
                diff = Some((a, b));
            }
            (None, None) => return diff,
            _ => return None,
        }
    }
}

fn correct(db: &Connection, v: &Value, s: &Settings, at: i64) -> DbResult<Value> {
    let skipped = json!({"learned":false});
    if !s.learning || s.private_mode || flag(v, "privateMode", false)? {
        return Ok(skipped);
    }
    let global = flag(v, "global", false)?;
    if !flag(v, "learn", !global)? {
        return Ok(skipped);
    }
    let source = id(v)?;
    let pid = project(db, v)?;
    if pid.is_none() != global {
        return Ok(skipped);
    }
    let before = required(v, "before", MAX_TEXT)?;
    let after = required(v, "after", MAX_TEXT)?;
    if global {
        let Some(app) = optional(v, "sourceApp", 512)?.filter(|s| !s.trim().is_empty()) else {
            return Ok(skipped);
        };
        if s.history_days == 0 || before.encode_utf16().count() > 2048 {
            return Ok(skipped);
        }
        // Allow a short delay for insertion and the single five-second comparison.
        let mut recent = db.prepare_cached(
            "SELECT 1 FROM history WHERE id=?1 AND body=?2 AND source_app=?3
             AND NOT failed AND learning_scope=1 AND project_id IS NULL AND created_at BETWEEN ?4 AND ?5",
        )?;
        if !recent.exists(params![source, before, app, at - 30, at])? {
            return Ok(skipped);
        }
    }
    let Some((wrong, term)) = single_change(before, after) else {
        return Ok(skipped);
    };
    if global {
        let exact = before.match_indices(wrong).any(|(i, _)| {
            after
                .strip_prefix(&before[..i])
                .and_then(|s| s.strip_prefix(term))
                == Some(&before[i + wrong.len()..])
        });
        if !exact || !propose(db, source, wrong, term)? {
            return Ok(skipped);
        }
        return Ok(json!({"learned":false,"suggested":true}));
    }
    if db
        .prepare_cached(
            "SELECT 1 FROM history WHERE id=?1 AND
        (failed OR project_id IS NOT ?2 OR learning_scope<>2 OR (body IS NOT NULL AND body<>?3))",
        )?
        .exists(params![source, pid, before])?
    {
        return Ok(skipped);
    }
    if normalized(wrong) != normalized(term) {
        db.execute(
            "DELETE FROM evidence WHERE dictation_id=?1 AND entry_id IN
            (SELECT id FROM knowledge WHERE project_id IS ?2 AND term_key=?3)",
            params![source, pid, normalized(wrong)],
        )?;
        db.execute("DELETE FROM knowledge WHERE project_id IS ?1 AND term_key=?2 AND origin<>'manual' AND NOT blocked
            AND NOT EXISTS(SELECT 1 FROM evidence WHERE entry_id=knowledge.id)",params![pid,normalized(wrong)])?;
    }
    if !remember(db, source, pid, term, true, at)? {
        return Ok(skipped);
    }
    Ok(json!({"learned":true,"term":term}))
}

// Local replacement rules are independent of the smaller cloud hint selection.
fn aliases(db: &Connection, pid: Option<&str>) -> DbResult<Value> {
    let mut result = list(
        db,
        "SELECT a.alias,k.term FROM dictionary_aliases a JOIN knowledge k ON k.id=a.id
         WHERE k.origin='manual' AND NOT k.blocked
           AND (k.project_id IS NULL OR k.project_id IS ?1)
           AND k.id NOT IN (SELECT id FROM dictionary_keys
               WHERE spelling IN (SELECT term_key FROM knowledge WHERE blocked AND (project_id IS NULL OR project_id IS ?1)))
           AND (k.project_id IS NOT NULL OR NOT EXISTS (
               SELECT 1 FROM dictionary_keys p JOIN knowledge w ON w.id=p.id
               WHERE p.project_id=?1 AND w.origin='manual' AND p.spelling=a.alias_key))
         ORDER BY k.project_id IS NOT NULL DESC, length(a.alias) DESC, a.alias_key",
        [pid],
        |r| Ok(json!([r.get::<_, String>(0)?, r.get::<_, String>(1)?])),
    )?;
    // Existing libraries may predate the current credential checks.
    if let Value::Array(entries) = &mut result {
        entries.retain(|pair| {
            !sensitive(pair[0].as_str().unwrap_or("")) && !sensitive(pair[1].as_str().unwrap_or(""))
        });
    }
    Ok(result)
}

fn context(db: &Connection, v: &Value, s: &Settings, at: i64) -> DbResult<Value> {
    if s.private_mode || flag(v, "privateMode", false)? {
        return Ok(json!({"keywords":[],"prompt":""}));
    }
    let pid = project(db, v)?;
    let limit = number(v, "limit", 24, 1, 64)? as usize;
    let text = optional(v, "text", MAX_TEXT)?.unwrap_or("");
    let lookup = normalized(text);
    let learn = s.learning && flag(v, "learn", true)?;
    let mut terms_out = Vec::new();
    let mut details = Vec::new();
    let mut seen = HashSet::new();
    let mut stmt = db.prepare_cached(
        "SELECT id,term,term_key,detail FROM vocabulary k
        WHERE (project_id IS NULL OR project_id IS ?1) AND NOT blocked
        AND NOT EXISTS (SELECT 1 FROM knowledge b WHERE b.blocked AND b.term_key=k.term_key
            AND (b.project_id IS NULL OR b.project_id IS ?1))
        AND NOT EXISTS (SELECT 1 FROM dictionary_aliases a WHERE a.alias_key=k.term_key
            AND (a.project_id IS NULL OR a.project_id IS ?1)
            AND (k.origin<>'manual' OR (k.project_id IS NULL AND a.project_id IS NOT NULL)))
        ORDER BY (instr(?2,term_key)>0) DESC,project_id IS NOT NULL DESC,origin='manual' DESC,
        origin='correction' DESC,uses DESC,updated_at DESC,term_key LIMIT ?3",
    )?;
    let mut items = stmt.query(params![pid, lookup, (limit * 2) as i64])?;
    let mut used = Vec::new();
    while let Some(row) = items.next()? {
        let key: String = row.get(2)?;
        if !seen.insert(key) {
            continue;
        }
        let term: String = row.get(1)?;
        let detail: String = row.get(3)?;
        if sensitive(&term) || sensitive(&detail) {
            continue;
        }
        if !detail.is_empty() {
            details.push(format!(
                "{} – {}",
                term,
                detail.split_whitespace().collect::<Vec<_>>().join(" ")
            ));
        }
        terms_out.push(term);
        if learn {
            used.push(row.get::<_, String>(0)?);
        }
        if terms_out.len() >= limit {
            break;
        }
    }
    if !used.is_empty() {
        db.prepare_cached(
            "UPDATE knowledge SET last_used_at=?1 WHERE id IN (SELECT value FROM json_each(?2))
             AND last_used_at IS NOT ?1",
        )?
        .execute(params![at, serde_json::to_string(&used)?])?;
    }
    let prompt: String = details.join("\n").chars().take(600).collect();
    Ok(json!({"keywords":terms_out,"prompt":prompt,"aliases":aliases(db, pid)?}))
}

pub(super) fn call(db: &Connection, op: &str, v: &Value, s: &Settings, at: i64) -> DbResult<Value> {
    match op {
        "knowledge" if s.private_mode => Ok(json!([])),
        "knowledge" => {
            let pid = project_filter(v)?;
            let query = normalized(optional(v, "query", 512)?.unwrap_or(""));
            let (limit, offset) = page(v)?;
            list(
                db,
                &format!(
                    "{FIELDS} WHERE (?1 IS NULL OR coalesce(project_id,'')=?1)
                AND (?2 = '' OR instr(term_key,?2)>0 OR instr(alias_key,?2)>0 OR wl_contains(detail,?2)
                    OR EXISTS(SELECT 1 FROM dictionary_variants WHERE entry_id=vocabulary.id AND instr(form_key,?2)>0))
                ORDER BY blocked,updated_at DESC,term_key LIMIT ?3 OFFSET ?4"
                ),
                params![pid, query, limit, offset],
                row,
            )
        }
        "saveKnowledge" => {
            // A legacy metadata update must not quietly discard approved variants.
            if db
                .prepare_cached(
                    "SELECT 1 FROM dictionary_variants v JOIN knowledge k ON k.id=v.entry_id
                 WHERE k.id=?1 OR (k.term_key=?2 AND k.project_id IS ?3)",
                )?
                .exists(params![
                    identifier(v, "id")?,
                    normalized(v["term"].as_str().unwrap_or("")),
                    v["projectId"].as_str()
                ])?
            {
                return Err(Error(
                    "Bitte die bestehende Ersetzung im Wörterbuch bearbeiten.",
                ));
            }
            save(db, v, at)
        }
        "deleteKnowledge" => {
            if db.execute("DELETE FROM knowledge WHERE id=?1", [id(v)?])? == 0 {
                return Err(MISSING);
            }
            Ok(ok())
        }
        "clearKnowledge" => {
            let pid = project_filter(v)?;
            if pid.unwrap_or("").is_empty() {
                clear_corrections(db)?;
            }
            db.execute(
                "DELETE FROM knowledge WHERE ?1 IS NULL OR coalesce(project_id,'')=?1",
                [pid],
            )?;
            Ok(ok())
        }
        "blockKnowledge" => {
            let block = flag(v, "blocked", true)?;
            if v.get("term").is_some() {
                let term = required(v, "term", 192)?;
                // Validate and insert in the same transaction. A suggestion is never active in between.
                if !block || v.get("id").is_some() || v.get("projectId").is_some() {
                    return Err(INVALID);
                }
                if !suggestions(db, s)?
                    .as_array()
                    .is_some_and(|items| items.iter().any(|item| item["term"] == term))
                {
                    return Err(Error("Dieser Vorschlag ist nicht mehr verfügbar."));
                }
                db.execute(
                    "INSERT INTO knowledge(term,term_key,detail,origin,blocked,created_at,updated_at)
                    VALUES(?1,?2,'','manual',1,?3,?3)", params![term, normalized(term),at])?;
                return Ok(ok());
            }
            let eid = id(v)?;
            if db.execute(
                "UPDATE knowledge SET blocked=?1,detail='',alias='',alias_key=NULL,updated_at=?2,origin='manual',
                last_used_at=NULL WHERE id=?3 AND blocked<>?1",
                params![block, at, eid],
            )? > 0
            {
                db.execute("DELETE FROM evidence WHERE entry_id=?1", [eid])?;
            } else {
                get(db, eid)?;
            }
            Ok(ok())
        }
        "learnCorrection" => correct(db, v, s, at),
        "suggestions" if flag(v, "discardCorrections", false)? => {
            clear_corrections(db)?;
            Ok(json!([]))
        }
        "suggestions" => suggestions(db, s),
        "context" => context(db, v, s, at),
        _ => Err(INVALID),
    }
}
