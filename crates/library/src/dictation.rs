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

fn stats(db: &Connection, s: &Settings, at: i64) -> DbResult<Value> {
    let read = |r: &Row<'_>| -> rusqlite::Result<Value> {
        let words: i64 = r.get(1)?;
        let duration: i64 = r.get(2)?;
        let saved = ((words * 60000 / s.typing_wpm - duration).max(0) + 500) / 1000;
        Ok(
            json!({"dictations":r.get::<_,i64>(0)?,"words":words,"durationMs":duration,"savedSeconds":saved}),
        )
    };
    let sql = "SELECT coalesce(sum(dictations),0),coalesce(sum(words),0),coalesce(sum(duration_ms),0) FROM totals";
    let mut result = db.query_row(sql, [], read)?;
    result["typingWpm"] = json!(s.typing_wpm);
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
    if test || (s.private_mode && failed) || (!s.private_mode && retry && !has_audio(db, id)?) {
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
                project_id=excluded.project_id,failed=excluded.failed,learning_scope=excluded.learning_scope,
                sample_rate=CASE WHEN ?12 THEN excluded.sample_rate ELSE history.sample_rate END",
                params![id,at,mode,save_text.then_some(text),save_text.then_some(raw),duration,model,
                    if save_text{source}else{""},project,failed,rate,!pcm.is_empty(),learning_scope,retry])?;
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

fn history(db: &Connection, v: &Value, months: bool) -> DbResult<Value> {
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
    let filter = "FROM history h LEFT JOIN history_flags f ON f.id=h.id
        WHERE (?1 IS NULL OR coalesce(h.project_id,'')=?1)
        AND coalesce(f.archived,0)=?3 AND matched_original IS NOT NULL";
    let matched = "CASE WHEN ?2='' THEN 0 ELSE wl_history_match(?2,body,raw_text,source_app) END";
    if months {
        // Count across all matches so jumping years never requires reading all intervening texts.
        return list(
            db,
            &format!(
                "SELECT bucket, count(*), max(created_at) FROM (
            SELECT CASE WHEN f.favorite=1 AND ?4 THEN 'favorites'
                ELSE strftime('%Y-%m',created_at,'unixepoch','localtime') END AS bucket,
                created_at, {matched} AS matched_original {filter})
            GROUP BY bucket ORDER BY bucket='favorites' DESC,bucket {direction}"
            ),
            params![project, query, archived, pins],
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
    list(db,&format!("SELECT h.id,created_at,mode,coalesce(body,''),coalesce(raw_text,''),
        duration_ms,model,source_app,project_id,failed,EXISTS(SELECT 1 FROM audio WHERE audio.id=h.id),sample_rate,
        {matched} AS matched_original,coalesce(f.favorite,0),coalesce(f.archived,0)
        {filter} ORDER BY {priority} created_at {direction},h.rowid {direction} LIMIT ?4 OFFSET ?5"),
        params![project,query,archived,limit,offset], |r| {
        let mut item = json!({"id":r.get::<_,String>(0)?,"createdAt":r.get::<_,i64>(1)?,
            "mode":r.get::<_,String>(2)?,"text":r.get::<_,String>(3)?,"rawText":r.get::<_,String>(4)?,"durationMs":r.get::<_,i64>(5)?,
            "model":r.get::<_,String>(6)?,"sourceApp":r.get::<_,String>(7)?,"projectId":r.get::<_,Option<String>>(8)?,
            "failed":r.get::<_,bool>(9)?,"hasAudio":r.get::<_,bool>(10)?,"sampleRate":r.get::<_,i64>(11)?,
            "favorite":r.get::<_,bool>(13)?, "archived":r.get::<_,bool>(14)?});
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

fn edit(db: &Connection, v: &Value) -> DbResult<()> {
    let new_text = required(v, "text", MAX_TEXT)?;
    let old_text = required(v, "previous", MAX_TEXT)?;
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
    Ok(())
}

pub(super) fn call(db: &Connection, op: &str, v: &Value, s: &Settings, at: i64) -> DbResult<Value> {
    match op {
        "history" | "historyMonths" => return history(db, v, op == "historyMonths"),
        "markHistory" => mark(db, v)?,
        "editHistory" => edit(db, v)?,

        "stats" => return stats(db, s, at),
        "resetStats" => db.execute_batch("DELETE FROM totals; DELETE FROM counted;")?,
        "clearAudio" => {
            db.execute("DELETE FROM audio", [])?;
            drop_empty(db)?;
        }
        "clearText" => {
            clear_text(db, i64::MAX)?;
            drop_empty(db)?;
        }
        "clearHistory" => {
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
