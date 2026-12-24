use super::*;
use rusqlite::params;
use std::cell::OnceCell;
use unicode_normalization::{IsNormalized, is_nfc_quick};
use unicode_segmentation::UnicodeSegmentation;

fn drop_empty(db: &Connection) -> DbResult<()> {
    db.execute("DELETE FROM history WHERE body IS NULL AND NOT EXISTS (SELECT 1 FROM audio a WHERE a.id=history.id)",[])?;
    Ok(())
}

fn clear_text(db: &Connection, through: i64) -> DbResult<()> {
    db.execute("UPDATE history SET body=NULL,raw_text=NULL,source_app='',learning_scope=0 WHERE created_at<=?1 AND body IS NOT NULL",[through])?;
    Ok(())
}

pub(super) fn purge(db: &Connection, s: &Settings, at: i64) -> DbResult<()> {
    let days = if s.history_days < 0 {
        7
    } else {
        s.history_days.min(7)
    };
    db.prepare_cached("DELETE FROM diagnostic_log WHERE at<=?1 OR (success AND NOT ?2)")?
        .execute(params![
            if days == 0 { i64::MAX } else { at - days * DAY },
            s.stats
        ])?;
    if s.history_days >= 0 {
        clear_text(
            db,
            if s.history_days == 0 {
                i64::MAX
            } else {
                at - s.history_days * DAY
            },
        )?;
    }
    if s.audio_mode == "off" || s.audio_days == 0 {
        db.execute("DELETE FROM audio", [])?;
    } else {
        if s.audio_days > 0 {
            db.execute(
                "DELETE FROM audio WHERE id IN (SELECT id FROM history WHERE created_at<=?1)",
                [at - s.audio_days * DAY],
            )?;
        }
        if s.audio_mode == "failures" {
            db.execute(
                "DELETE FROM audio WHERE id IN (SELECT id FROM history WHERE failed=0)",
                [],
            )?;
        }
    }
    drop_empty(db)?;
    // Unconfirmed single sightings shouldn't become a second permanent history.
    db.execute(
        "DELETE FROM knowledge WHERE origin='history' AND NOT blocked AND updated_at<?1
        AND (SELECT count(*) FROM evidence WHERE entry_id=knowledge.id)<2",
        [at - 90 * DAY],
    )?;
    Ok(())
}

pub(super) fn audio(db: &Connection, id: &str) -> DbResult<Vec<i16>> {
    let mut stmt = db.prepare_cached("SELECT pcm FROM audio WHERE id=?1")?;
    let mut rows = stmt.query([id])?;
    let row = rows
        .next()?
        .ok_or(Error("Keine gespeicherte Aufnahme verfügbar."))?;
    let bytes = row.get_ref(0)?.as_blob().map_err(|_| INVALID)?;
    let (pairs, rest) = bytes.as_chunks::<2>();
    if !rest.is_empty() {
        return Err(Error("Die Aufnahme ist beschädigt."));
    }
    Ok(pairs.iter().copied().map(i16::from_le_bytes).collect())
}

fn has_audio(db: &Connection, id: &str) -> DbResult<bool> {
    Ok(db
        .prepare_cached("SELECT 1 FROM audio WHERE id=?1")?
        .exists([id])?)
}

fn add_stats(db: &Connection, id: &str, words: i64, duration: i64, at: i64) -> DbResult<bool> {
    if db.execute("INSERT OR IGNORE INTO counted VALUES(?1)", [id])? == 0 {
        return Ok(false);
    }
    db.execute("INSERT INTO totals(day,dictations,words,duration_ms) VALUES(date(?1,'unixepoch','localtime'),1,?2,?3)
        ON CONFLICT(day) DO UPDATE SET dictations=dictations+1,words=words+?2,duration_ms=duration_ms+?3",
        params![at,words,duration])?;
    Ok(true)
}

// Fetch the text only at click time, after enforcing retention. A favorite,
// failed attempt or audio-only row must never shadow the latest usable text.
// Apply eligibility before LIMIT. A string of failed attempts must never
// displace the last usable text or make the two desktop overviews disagree.
const AVAILABLE: &str = "FROM history h LEFT JOIN history_flags f ON f.id=h.id
    WHERE h.failed=0 AND h.body IS NOT NULL AND h.body<>'' AND coalesce(f.archived,0)=0";
const NEWEST: &str = "ORDER BY h.created_at DESC,h.rowid DESC";

fn confirm_handoff(db: &Connection, v: &Value, s: &Settings) -> DbResult<Value> {
    let app = required(v, "app", 16)?;
    if !matches!(app, "ChatGPT" | "Claude" | "Codex") {
        return Err(INVALID);
    }
    let id = id(v)?;
    let wait = number(v, "waitMs", -1, 0, DAY * 1000)?;
    if s.private_mode || !s.stats || s.history_days == 0 {
        return Ok(json!(false));
    }
    let words = db
        .query_row(
            "SELECT coalesce(nullif(raw_text,''),body) FROM history JOIN counted USING(id)
        WHERE id=?1 AND body IS NOT NULL AND failed=0
        AND NOT EXISTS(SELECT 1 FROM dictation_delivery WHERE id=?1 AND initial<>'confirmed')",
            [id],
            |r| Ok(r.get_ref(0)?.as_str()?.unicode_words().count() as i64),
        )
        .optional()?;
    let Some(words) = words else {
        return Ok(json!(false));
    };
    Ok(json!(
        db.execute(
            "INSERT INTO assistant_handoffs(id,app,spoken_words,wait_ms) VALUES(?1,?2,?3,?4)
         ON CONFLICT(id) DO NOTHING",
            params![id, app, words, wait]
        )? == 1
    ))
}

fn record_delivery(db: &Connection, v: &Value, s: &Settings) -> DbResult<Value> {
    let id = id(v)?;
    let status = required(v, "status", 20)?;
    let manual = matches!(status, "manual" | "manualUncertain" | "manualNote");
    if !manual
        && !matches!(
            status,
            "draft" | "prepared" | "uncertain" | "confirmed" | "note"
        )
    {
        return Err(INVALID);
    }
    let wait = v
        .get("waitMs")
        .map(|_| number(v, "waitMs", -1, 0, DAY * 1000))
        .transpose()?;
    let assistant = v.get("app").is_some();
    if (wait.is_some() && status != "confirmed")
        || (assistant && wait.is_none())
        || v.as_object()
            .ok_or(INVALID)?
            .keys()
            .any(|key| !matches!(key.as_str(), "id" | "status" | "waitMs" | "app"))
    {
        return Err(INVALID);
    }
    if s.private_mode || s.history_days == 0 {
        return Ok(json!(false));
    }
    if manual {
        // Saving a note cannot resolve an earlier unconfirmed write in another app.
        return Ok(json!(
            db.execute(
                "UPDATE dictation_delivery SET followup=?2 WHERE id=?1
             AND initial IN ('draft','prepared','uncertain')
             AND (followup IS NULL OR (followup='manualUncertain' AND ?2='manual'))
             AND (?2<>'manualNote' OR (initial<>'uncertain' AND followup IS NULL))",
                params![id, status],
            )? == 1
        ));
    }
    let recorded = db.execute(
        "INSERT INTO dictation_delivery(id,initial,wait_ms)
         SELECT id,?2,CASE WHEN EXISTS(SELECT 1 FROM counted WHERE id=?1) THEN ?3 END
         FROM history WHERE id=?1 AND failed=0 AND body<>''
         AND NOT EXISTS(SELECT 1 FROM assistant_handoffs WHERE id=?1)
         ON CONFLICT(id) DO NOTHING",
        params![id, status, wait.filter(|_| s.stats)],
    )? == 1;
    if recorded && assistant {
        confirm_handoff(db, v, s)?;
    }
    Ok(json!(recorded))
}

fn delivery_stats(db: &Connection, s: &Settings) -> DbResult<Value> {
    if s.private_mode || !s.stats || s.history_days == 0 {
        return Ok(json!([]));
    }
    // An assistant name exists only for successes. Using it to group unknown
    // starting apps would give those destinations a misleading 100% success rate.
    list(
        db,
        "SELECT h.source_app,count(*),
                sum(d.initial='confirmed'),sum(d.initial='uncertain'),sum(d.initial='draft'),
                CAST(round(avg(d.wait_ms)) AS INTEGER)
         FROM dictation_delivery d JOIN history h USING(id) JOIN counted USING(id)
         WHERE h.failed=0 AND h.body IS NOT NULL AND d.initial IN ('confirmed','uncertain','draft')
         GROUP BY 1 ORDER BY 2 DESC,1 COLLATE NOCASE",
        [],
        |r| {
            Ok(
                json!({"app":r.get::<_,String>(0)?,"total":r.get::<_,i64>(1)?,
            "confirmed":r.get::<_,i64>(2)?,"uncertain":r.get::<_,i64>(3)?,
            "draft":r.get::<_,i64>(4)?,"avgWaitMs":r.get::<_,Option<i64>>(5)?}),
            )
        },
    )
}

fn stats(db: &Connection, s: &Settings, at: i64) -> DbResult<Value> {
    let summary = |dictations: i64, words: i64, duration: i64| {
        let saved = ((words * 60000 / s.typing_wpm - duration).max(0) + 500) / 1000;
        json!({"dictations":dictations,"words":words,"durationMs":duration,"savedSeconds":saved})
    };
    // Both overviews consume this shape. Hide earlier activity without resetting it.
    if s.private_mode {
        let empty = summary(0, 0, 0);
        let mut hidden = empty.clone();
        hidden["today"] = empty;
        hidden["daily"] = json!([]);
        hidden["typingWpm"] = json!(s.typing_wpm);
        hidden["hasLatest"] = json!(false);
        return Ok(hidden);
    }
    let read = |r: &Row<'_>| Ok(summary(r.get(0)?, r.get(1)?, r.get(2)?));
    let sql = "SELECT coalesce(sum(dictations),0),coalesce(sum(words),0),coalesce(sum(duration_ms),0) FROM totals";
    let mut result = db.query_row(sql, [], read)?;
    result["typingWpm"] = json!(s.typing_wpm);
    let lookup = format!("SELECT 1 {AVAILABLE} {NEWEST} LIMIT 1");
    result["hasLatest"] = json!(s.history_days != 0 && db.prepare_cached(&lookup)?.exists([])?);
    if s.stats && s.history_days != 0 {
        let mut editing_ms = 0;
        result["assistants"] = list(
            db,
            "SELECT app,count(*),sum(spoken_words),sum(duration_ms),sum(wait_ms),coalesce(sum(edit_ms),0)
             FROM assistant_handoffs JOIN history USING(id)
             LEFT JOIN assistant_edits USING(id) WHERE body IS NOT NULL
             GROUP BY app ORDER BY count(*) DESC,app",
            [],
            |row| {
                let words = row.get::<_, i64>(2)?;
                let audio = row.get::<_, i64>(3)?;
                let wait = row.get::<_, i64>(4)?;
                let edits = row.get::<_, i64>(5)?;
                editing_ms += edits;
                let saved = ((words * 60000 / s.typing_wpm - audio - wait - edits).max(0) + 500) / 1000;
                Ok(
                    json!({"app":row.get::<_,String>(0)?,"dictations":row.get::<_,i64>(1)?,
                    "words":words,"durationMs":audio,"waitMs":wait,"savedSeconds":saved}),
                )
            },
        )?;
        // Keep the editing total local. The usage/1 export includes only the
        // updated estimate and its existing fields.
        if editing_ms > 0 {
            result["assistantEditMs"] = json!(editing_ms);
        }
    }
    result["today"] = db.query_row(
        &format!("{sql} WHERE day=date(?1,'unixepoch','localtime')"),
        [at],
        read,
    )?;
    result["daily"] = list(
        db,
        "SELECT day,dictations,words,duration_ms FROM totals
        WHERE day >=date(?1,'unixepoch','localtime','-29 days') ORDER BY day",
        [at],
        |r| {
            Ok(
                json!({"date":r.get::<_,String>(0)?,"dictations":r.get::<_,i64>(1)?,
            "words":r.get::<_,i64>(2)?,"durationMs":r.get::<_,i64>(3)?}),
            )
        },
    )?;
    Ok(result)
}

pub(super) fn finish_private(
    db: &Connection,
    s: &Settings,
    at: i64,
    id: &str,
    retry: bool,
    note: Option<(&str, Option<&str>)>,
) -> DbResult<Option<String>> {
    if retry {
        if !has_audio(db, id)? {
            return Ok(None);
        }
        if s.audio_mode == "failures" {
            // The audio cascades with its failed history row. A failed note rolls both back.
            db.execute("DELETE FROM history WHERE id=?1 AND failed=1", [id])?;
        }
    }
    note.map(|(text, project)| notes::from_record(db, id, text, project, at))
        .transpose()
}

/// A RAM-only retry may fill an existing failed text slot, never revive
/// deleted, expired or already completed history or replace saved audio.
fn recovery_pending(db: &Connection, id: &str, s: &Settings) -> DbResult<bool> {
    Ok(!s.private_mode
        && s.history_days != 0
        && db
            .prepare_cached(
                "SELECT 1 FROM history WHERE id=?1 AND failed=1 AND body IS NOT NULL
         AND NOT EXISTS(SELECT 1 FROM audio WHERE id=?1)",
            )?
            .exists([id])?)
}

pub(super) fn record(
    db: &Connection,
    v: &Value,
    pcm: &[i16],
    s: &Settings,
    at: i64,
) -> DbResult<Value> {
    let id = id(v)?;
    let failed = flag(v, "failed", false)?;
    let test = flag(v, "test", false)?;
    let retry = flag(v, "retry", false)?;
    let note = flag(v, "note", false)?
        && !failed
        && !test
        && !(s.private_mode && flag(v, "automatic", false)?);
    let text = optional(v, "text", MAX_TEXT)?.unwrap_or("");
    let raw = optional(v, "rawText", MAX_TEXT)?.unwrap_or("");
    if !failed && text.trim().is_empty() {
        return Err(Error("Es fehlt ein fertiges Diktat."));
    }
    let words = if failed {
        0
    } else {
        text.unicode_words().count() as i64
    };
    // The source can expire or be deleted while transcription is in flight.
    // Check after purge, under the same write transaction as all side effects.
    let recover_live = retry && flag(v, "recoverLive", false)?;
    let retry_available = !retry
        || if recover_live {
            recovery_pending(db, id, s)?
        } else {
            s.private_mode || has_audio(db, id)?
        };
    if test || (s.private_mode && failed) || !retry_available {
        return Ok(json!({"id":id,"words":words,"counted":false,"hasAudio":false,"noteId":null}));
    }
    if s.private_mode {
        let note = if note {
            Some((text, identifier(v, "projectId")?))
        } else {
            None
        };
        let note_id = finish_private(db, s, at, id, retry, note)?;
        return Ok(json!({"id":id,"words":words,"counted":false,
            "hasAudio":retry && has_audio(db,id)?,"noteId":note_id}));
    }
    let project = project(db, v)?;
    let note_id = if note {
        Some(notes::from_record(db, id, text, project, at)?)
    } else {
        None
    };
    let finished=db.prepare_cached("SELECT 1 FROM history WHERE id=?1 AND failed=0 UNION ALL SELECT 1 FROM counted WHERE id=?1")?.exists([id])?;
    let mut counted = false;
    if !finished {
        let mode = optional(v, "mode", 64)?.unwrap_or("raw");
        let duration = number(v, "durationMs", 0, 0, DAY * 1000)?;
        let rate = number(v, "sampleRate", 24000, 8000, 192000)?;
        let model = optional(v, "model", 160)?.unwrap_or("");
        let source = optional(v, "sourceApp", 512)?.unwrap_or("");
        // A retry may update an existing text slot, never restore it or replace the audio.
        let pcm = if retry { &[] } else { pcm };
        let save_text = s.history_days != 0
            && (!retry
                || db
                    .prepare_cached("SELECT 1 FROM history WHERE id=?1 AND body IS NOT NULL")?
                    .exists([id])?);
        // Keep the original scope, even if a project is removed or a retry uses new settings.
        let mut learning_scope = match (!retry && s.learning && flag(v, "learn", true)?, project) {
            (false, _) => 0,
            (true, None) => 1,
            (true, Some(_)) => 2,
        };
        if db.prepare_cached("SELECT 1 FROM history WHERE id=?1 AND (learning_scope<>?2 OR project_id IS NOT ?3)")?
            .exists(params![id,learning_scope,project])? {
            learning_scope=0;
        }
        let save_audio =
            s.audio_days != 0 && (s.audio_mode == "all" || (failed && s.audio_mode == "failures"));
        if !save_audio {
            db.execute("DELETE FROM audio WHERE id=?1", [id])?;
        }
        if save_text || (save_audio && (!pcm.is_empty() || has_audio(db, id)?)) {
            db.execute("INSERT INTO history(id,created_at,mode,body,raw_text,duration_ms,model,source_app,project_id,failed,sample_rate,learning_scope)
                VALUES(?1,?2,?3,?4,?5,?6,?7,?8,?9,?10,?11,?13)
                ON CONFLICT(id) DO UPDATE SET mode=excluded.mode,body=excluded.body,raw_text=excluded.raw_text,
                duration_ms=excluded.duration_ms,model=excluded.model,
                source_app=CASE WHEN ?14 AND excluded.body IS NOT NULL THEN history.source_app ELSE excluded.source_app END,
                project_id=CASE WHEN ?15 AND excluded.body IS NOT NULL THEN history.project_id ELSE excluded.project_id END,
                failed=excluded.failed,learning_scope=excluded.learning_scope,
                sample_rate=CASE WHEN ?12 THEN excluded.sample_rate ELSE history.sample_rate END",
                params![id,at,mode,save_text.then_some(text),save_text.then_some(raw),duration,model,
                    if save_text{source}else{""},project,failed,rate,!pcm.is_empty(),learning_scope,retry,recover_live])?;
            if !failed && save_text && (retry || note_id.is_some()) {
                db.execute(
                    "INSERT INTO dictation_delivery(id,initial) VALUES(?1,?2)",
                    params![id, if retry { "retry" } else { "note" }],
                )?;
            }
            if failed
                && save_text
                && let Some(code) = optional(v, "failureCode", 22)?
            {
                if !code.starts_with("SP-")
                    || !code
                        .bytes()
                        .all(|b| b.is_ascii_uppercase() || b.is_ascii_digit() || b == b'-')
                {
                    return Err(INVALID);
                }
                db.execute(
                    "INSERT OR REPLACE INTO dictation_failures(id,code) VALUES(?1,?2)",
                    params![id, code],
                )?;
            }
            if save_audio && !pcm.is_empty() {
                if pcm.len() > 64 * 1024 * 1024 {
                    return Err(Error("Aufnahme ist für die lokale Ablage zu groß."));
                }
                let bytes: Vec<u8> = pcm.iter().flat_map(|x| x.to_le_bytes()).collect();
                db.execute("INSERT INTO audio(id,pcm) VALUES (?1,?2) ON CONFLICT(id) DO UPDATE SET pcm=excluded.pcm",params![id,bytes])?;
            }
        } else {
            db.execute("DELETE FROM history WHERE id=?1", [id])?;
        }
        if !failed {
            if s.stats {
                counted = add_stats(db, id, words, duration, at)?;
            }
            if learning_scope == 2
                && let Some(project) = project
            {
                knowledge::observe(db, id, project, raw, at)?;
            }
        }
    }
    Ok(
        json!({"id":id,"words":words,"counted":counted,"hasAudio":has_audio(db,id)?,"noteId":note_id}),
    )
}

struct SearchText {
    plain: String,
    expanded: Option<String>,
}

impl SearchText {
    fn new(text: &str) -> Self {
        if text.is_ascii() {
            return Self {
                plain: text.to_ascii_lowercase(),
                expanded: None,
            };
        }
        let lower = if is_nfc_quick(text.chars()) == IsNormalized::Yes {
            text.to_lowercase()
        } else {
            normalized(text)
        };
        // Keep both spellings of Müller (Muller, Mueller) without rewriting literal "ue".
        let mut plain = String::with_capacity(text.len());
        let mut expanded = String::with_capacity(text.len());
        for c in lower.chars() {
            let base = match c {
                'ä' => 'a',
                'ö' => 'o',
                'ü' => 'u',
                'ß' => {
                    plain.push_str("ss");
                    expanded.push_str("ss");
                    continue;
                }
                _ => c,
            };
            plain.push(base);
            expanded.push(base);
            if base != c {
                expanded.push('e');
            }
        }
        Self {
            plain,
            expanded: Some(expanded),
        }
    }

    fn contains(&self, term: &Self) -> bool {
        self.plain.contains(&term.plain)
            || (self.expanded.is_some() || term.expanded.is_some())
                && self
                    .expanded
                    .as_ref()
                    .unwrap_or(&self.plain)
                    .contains(term.expanded.as_ref().unwrap_or(&term.plain))
    }
}

// NULL means no match. A matching row reports whether the original was necessary.
pub(super) fn history_match(
    args: &mut rusqlite::functions::Context<'_>,
) -> rusqlite::Result<Option<bool>> {
    let terms = args.get_or_create_aux(0, |query| {
        Ok::<_, rusqlite::Error>(
            query
                .as_str()?
                .split_whitespace()
                .map(SearchText::new)
                .collect::<Vec<_>>(),
        )
    })?;
    let text = args.get_raw(1).as_str_or_null()?.unwrap_or("");
    let original = args.get_raw(2).as_str_or_null()?.unwrap_or("");
    let app = args.get_raw(3).as_str()?;
    let body = SearchText::new(text);
    let source = OnceCell::new();
    let raw = OnceCell::new();
    for term in terms.iter() {
        if body.contains(term) || source.get_or_init(|| SearchText::new(app)).contains(term) {
            continue;
        }
        if original == text || !raw.get_or_init(|| SearchText::new(original)).contains(term) {
            return Ok(None);
        }
    }
    Ok(Some(raw.get().is_some()))
}

fn history(db: &Connection, v: &Value, months: bool, s: &Settings) -> DbResult<Value> {
    let (limit, offset) = page(v)?;
    let query = optional(v, "query", 512)?.unwrap_or("").trim();
    let project = project_filter(v)?;
    let archived = flag(v, "archived", false)?;
    let direction = if flag(v, "oldest", false)? {
        "ASC"
    } else {
        "DESC"
    };
    let pins = flag(v, "favoritesFirst", true)?;
    let assistant = optional(v, "assistant", 16)?;
    if assistant.is_some_and(|app| !matches!(app, "ChatGPT" | "Claude" | "Codex")) {
        return Err(INVALID);
    }
    let filter = "FROM history h LEFT JOIN history_flags f ON f.id=h.id
        LEFT JOIN assistant_handoffs a ON a.id=h.id
        WHERE (?1 IS NULL OR coalesce(h.project_id,'')=?1)
        AND coalesce(f.archived,0)=?3 AND (?4 IS NULL OR a.app=?4) AND matched_original IS NOT NULL";
    let matched = "CASE WHEN ?2='' THEN 0 ELSE sp_history_match(?2,body,raw_text,source_app || ' ' || coalesce(a.app,'')) END";
    if months {
        // Count across all matches so jumping years never requires reading all intervening texts.
        return list(
            db,
            &format!(
                "SELECT bucket, count(*), max(created_at) FROM (
            SELECT CASE WHEN f.favorite=1 AND ?5 THEN 'favorites'
                ELSE strftime('%Y-%m',created_at,'unixepoch','localtime') END AS bucket,
                created_at, {matched} AS matched_original {filter})
            GROUP BY bucket ORDER BY bucket='favorites' DESC,bucket {direction}"
            ),
            params![project, query, archived, assistant, pins],
            |row| {
                Ok(json!({
                    "id":row.get::<_,String>(0)?, "count":row.get::<_,i64>(1)?, "createdAt":row.get::<_,i64>(2)?
                }))
            },
        );
    }
    let priority = if pins {
        "coalesce(f.favorite,0) DESC,"
    } else {
        ""
    };
    // The unfiltered first page is reloaded after every dictation. Pins can
    // only displace rows from the chronological page, so sorting those two
    // sets is sufficient. IN also de-duplicates pins already on that page.
    let candidates = if pins
        && offset == 0
        && !archived
        && query.is_empty()
        && project.is_none()
        && assistant.is_none()
    {
        format!(
            " AND h.id IN (
                SELECT id FROM history_flags WHERE favorite=1 AND archived=0
                UNION ALL
                SELECT id FROM (
                    SELECT c.id FROM history c LEFT JOIN history_flags cf ON cf.id=c.id
                    WHERE coalesce(cf.archived,0)=0
                    ORDER BY c.created_at {direction},c.rowid {direction} LIMIT ?5
                )
            )"
        )
    } else {
        String::new()
    };
    list(db,&format!("SELECT h.id,created_at,mode,coalesce(body,''),coalesce(raw_text,''),
        duration_ms,model,source_app,project_id,failed,EXISTS(SELECT 1 FROM audio WHERE audio.id=h.id),sample_rate,
        {matched} AS matched_original,coalesce(f.favorite,0),coalesce(f.archived,0),coalesce(a.app,''),
        CASE WHEN failed=1 THEN (SELECT code FROM dictation_failures WHERE id=h.id) END,
        CASE WHEN ?7 AND failed=0 AND body IS NOT NULL THEN coalesce(
          (SELECT coalesce(followup,initial) FROM dictation_delivery WHERE id=h.id),
          CASE WHEN a.app IS NOT NULL THEN 'confirmed' END) END
        {filter}{candidates} ORDER BY {priority} created_at {direction},h.rowid {direction} LIMIT ?5 OFFSET ?6"),
        params![project,query,archived,assistant,limit,offset,!s.private_mode && s.history_days != 0], |r| {
        let mut item = json!({"id":r.get::<_,String>(0)?,"createdAt":r.get::<_,i64>(1)?,
            "mode":r.get::<_,String>(2)?,"text":r.get::<_,String>(3)?,"rawText":r.get::<_,String>(4)?,"durationMs":r.get::<_,i64>(5)?,
            "model":r.get::<_,String>(6)?,"sourceApp":r.get::<_,String>(7)?,"projectId":r.get::<_,Option<String>>(8)?,
            "failed":r.get::<_,bool>(9)?,"hasAudio":r.get::<_,bool>(10)?,"sampleRate":r.get::<_,i64>(11)?,
            "favorite":r.get::<_,bool>(13)?, "archived":r.get::<_,bool>(14)?,"assistant":r.get::<_,String>(15)?});
        if let Some(mut code)=r.get::<_,Option<String>>(16)? {
            // Earlier clients may have written a category since the upgrade.
            if code.starts_with("WL-") {
                code.replace_range(..2, "SP");
            }
            item["failureCode"]=json!(code);
        }
        if let Some(status)=r.get::<_,Option<String>>(17)? {
            item["delivery"]=json!(status);
        }
        if r.get::<_, bool>(12)? {
            item["matchedOriginal"] = json!(true);
        }
        Ok(item)
    })
}

fn mark(db: &Connection, v: &Value) -> DbResult<()> {
    let column = match required(v, "field", 16)? {
        "favorite" => "favorite",
        "archived" => "archived",
        _ => return Err(INVALID),
    };
    let enabled = v["enabled"].as_bool().ok_or(INVALID)?;
    let source = id(v)?;
    if db.execute(
        &format!(
            "INSERT INTO history_flags (id,{column}) SELECT id,?2 FROM history WHERE id=?1
         ON CONFLICT(id) DO UPDATE SET {column}=?2"
        ),
        params![source, enabled],
    )? == 0
    {
        return Err(MISSING);
    }
    db.execute(
        "DELETE FROM history_flags WHERE id=?1 AND NOT favorite AND NOT archived",
        [source],
    )?;
    Ok(())
}

fn edit(db: &Connection, v: &Value, s: &Settings) -> DbResult<()> {
    let new_text = required(v, "text", MAX_TEXT)?;
    let old_text = required(v, "previous", MAX_TEXT)?;
    let elapsed = number(v, "editMs", 0, 0, DAY * 1000)?;
    if s.private_mode && elapsed > 0 {
        return Err(INVALID);
    }
    // Don't revive expired text or overwrite a concurrent edit. Raw transcription and totals stay intact.
    if db.execute(
        "UPDATE history SET body=?1 WHERE id=?2 AND body=?3 AND failed=0",
        params![new_text, id(v)?, old_text],
    )? != 1
    {
        return Err(Error(
            "Das Diktat wurde geändert oder gelöscht. Prüfe den Verlauf.",
        ));
    }
    // In the same transaction, only after a real change and a successful
    // previous-text check. Stale saves cannot count the same session again.
    if elapsed > 0 && new_text != old_text && s.stats && s.history_days != 0 {
        db.execute(
            "INSERT INTO assistant_edits(id,edit_ms)
             SELECT id,?2 FROM assistant_handoffs WHERE id=?1
             ON CONFLICT(id) DO UPDATE SET edit_ms=min(86400000,edit_ms+excluded.edit_ms)",
            params![id(v)?, elapsed],
        )?;
    }
    Ok(())
}

pub(super) fn call(db: &Connection, op: &str, v: &Value, s: &Settings, at: i64) -> DbResult<Value> {
    match op {
        "recoveryPending" => return Ok(json!(recovery_pending(db, id(v)?, s)?)),
        "recentDictations" => {
            if s.private_mode || s.history_days == 0 {
                return Ok(json!([]));
            }
            // Keep only a short preview in each view. Recheck the selected
            // row and fetch the full current text on an explicit copy.
            return list(
                db,
                &format!(
                    "SELECT h.id,h.created_at,substr(h.body,1,220) {AVAILABLE} {NEWEST} LIMIT 3"
                ),
                [],
                |r| {
                    Ok(
                        json!({"id":r.get::<_,String>(0)?,"createdAt":r.get::<_,i64>(1)?,"text":r.get::<_,String>(2)?}),
                    )
                },
            );
        }
        "latestDictation" | "dictationText" => {
            if s.private_mode || s.history_days == 0 {
                return Ok(Value::Null);
            }
            let read = |row: &Row<'_>| row.get::<_, String>(0);
            let text = if op == "latestDictation" {
                db.prepare_cached(&format!("SELECT h.body {AVAILABLE} {NEWEST} LIMIT 1"))?
                    .query_row([], read)
            } else {
                db.prepare_cached(
                    "SELECT h.body FROM history h LEFT JOIN history_flags f ON f.id=h.id
                 WHERE h.id=?1 AND h.failed=0 AND h.body<>'' AND coalesce(f.archived,0)=?2",
                )?
                .query_row(params![id(v)?, flag(v, "archived", false)?], read)
            }
            .optional()?;
            return Ok(json!(text));
        }
        "confirmHandoff" => return confirm_handoff(db, v, s),
        "recordDelivery" => return record_delivery(db, v, s),
        "deliveryStats" if v.is_null() || v.as_object().is_some_and(|args| args.is_empty()) => {
            return delivery_stats(db, s);
        }
        "history" | "historyMonths" => return history(db, v, op == "historyMonths", s),
        "markHistory" => mark(db, v)?,
        "editHistory" => edit(db, v, s)?,

        "usageReport" => {
            let usage = stats(db, s, at)?;
            let rows = usage["assistants"]
                .as_array()
                .filter(|r| !r.is_empty())
                .ok_or(INVALID)?;
            return Ok(Value::String(serde_json::to_string_pretty(&json!({
                "spokello":"usage/1","typingWpm":s.typing_wpm,"assistants":rows
            }))?));
        }
        "stats" => return stats(db, s, at),
        "resetStats" => db.execute_batch(
            "DELETE FROM totals; DELETE FROM counted; DELETE FROM diagnostic_log WHERE success;",
        )?,
        "clearAudio" => {
            db.execute("DELETE FROM audio", [])?;
            drop_empty(db)?;
        }
        "clearText" => {
            db.execute("DELETE FROM diagnostic_log", [])?;
            clear_text(db, i64::MAX)?;
            drop_empty(db)?;
        }
        "clearHistory" => {
            db.execute("DELETE FROM diagnostic_log", [])?;
            db.execute("DELETE FROM history", [])?;
        }
        "deleteHistory" => {
            let source = id(v)?;
            if flag(v, "forget", false)? {
                knowledge::forget_source(db, source)?;
            }
            db.execute("DELETE FROM history WHERE id=?1", [source])?;
        }
        _ => return Err(INVALID),
    }
    Ok(ok())
}
