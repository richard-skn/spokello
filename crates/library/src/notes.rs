use super::*;
use rusqlite::params;
use unicode_segmentation::UnicodeSegmentation;

const FIELDS: &str =
    "SELECT id,title,body,project_id,origin,source_id,created_at,updated_at FROM notes";

fn note_row(r: &Row<'_>) -> rusqlite::Result<Value> {
    Ok(
        json!({"id":r.get::<_,String>(0)?, "title":r.get::<_,String>(1)?,
        "text":r.get::<_,String>(2)?, "projectId":r.get::<_,Option<String>>(3)?,
        "origin":r.get::<_,String>(4)?, "sourceId":r.get::<_,Option<String>>(5)?,
        "createdAt":r.get::<_,i64>(6)?, "updatedAt":r.get::<_,i64>(7)?}),
    )
}

fn note(db: &Connection, id: &str) -> DbResult<Value> {
    db.query_row(&format!("{FIELDS} WHERE id=?1"), [id], note_row)
        .optional()?
        .ok_or(MISSING)
}

fn search(db: &Connection, v: &Value, op: &str) -> DbResult<Value> {
    let (limit, offset) = page(v)?;
    let project = project_filter(v)?;
    let query = optional(v, "query", 512)?.unwrap_or("").trim();
    // Bind only quoted terms. Pasted text must never become an FTS expression.
    let terms = query
        .unicode_words()
        .take(20)
        .map(|word| format!(r#""{}"*"#, word.replace('"', "\"\"")))
        .collect::<Vec<_>>()
        .join(" AND ");
    let predicates = if query.is_empty() {
        "?1 = ''"
    } else if terms.is_empty() {
        "(instr(title, ?1) > 0 OR instr(body, ?1) > 0)"
    } else {
        "n IN (SELECT rowid FROM note_search WHERE note_search MATCH ?1)"
    };
    let term = if terms.is_empty() {
        query
    } else {
        terms.as_str()
    };
    let direction = if flag(v, "oldest", false)? {
        "ASC"
    } else {
        "DESC"
    };
    let filters = format!("WHERE {predicates} AND (?2 IS NULL OR coalesce(project_id,'')=?2)");
    let bucket = "strftime('%Y-%m',updated_at,'unixepoch','localtime')";
    if op == "noteMonths" {
        return list(
            db,
            &format!(
                "SELECT {bucket},max(updated_at) FROM notes {filters}
            GROUP BY 1 ORDER BY 1 {direction}"
            ),
            params![term, project],
            |r| Ok(json!({"id":r.get::<_,String>(0)?, "updatedAt":r.get::<_,i64>(1)?})),
        );
    }
    let month = optional(v, "month", 7)?;
    let kind = if op == "meetings" {
        " AND origin='meeting'"
    } else {
        ""
    };
    // Search the whole note, but avoid copying long transcripts into every list row.
    let fields = if flag(v, "brief", false)? {
        "SELECT id,title,substr(body,1,220),project_id,origin,source_id,created_at,updated_at FROM notes"
    } else {
        FIELDS
    };
    list(
        db,
        &format!(
            "{fields} {filters} {kind} AND (?3 IS NULL OR {bucket}=?3)
        ORDER BY updated_at {direction},n {direction} LIMIT ?4 OFFSET ?5"
        ),
        params![term, project, month, limit, offset],
        note_row,
    )
}

pub(super) fn from_record(
    db: &Connection,
    source: &str,
    text: &str,
    project: Option<&str>,
    at: i64,
) -> DbResult<String> {
    let saved = save(
        db,
        &json!({"text":text,"projectId":project,"origin":"dictation","sourceId":source}),
        at,
    )?;
    Ok(id(&saved)?.to_owned())
}

fn save(db: &Connection, v: &Value, at: i64) -> DbResult<Value> {
    let existing = identifier(v, "id")?.map(|nid| note(db, nid)).transpose()?;
    let old = existing.as_ref().unwrap_or(&Value::Null);
    let read = |key, max| optional(if v.get(key).is_some() { v } else { old }, key, max);
    let text = read("text", MAX_TEXT)?.ok_or(INVALID)?;
    let title = read("title", 512)?
        .map(str::trim)
        .filter(|t| !t.is_empty())
        .map(str::to_owned)
        .unwrap_or_else(|| {
            text.trim()
                .lines()
                .next()
                .unwrap_or("")
                .grapheme_indices(true)
                .take(72)
                .take_while(|(i, g)| i + g.len() <= 512)
                .map(|(_, g)| g)
                .collect()
        });
    if title.contains(['\n', '\r']) || (title.is_empty() && text.trim().is_empty()) {
        return Err(INVALID);
    }
    let pid = project(db, if v.get("projectId").is_some() { v } else { old })?;
    if let Some(old) = existing.as_ref() {
        let nid = id(old)?;
        db.execute(
            "UPDATE notes SET title=?1,body=?2,project_id=?3,updated_at=?4 WHERE id=?5",
            params![title, text, pid, at, nid],
        )?;
        return note(db, nid);
    }
    let origin = optional(v, "origin", 20)?.unwrap_or("manual");
    if !matches!(
        origin,
        "manual" | "dictation" | "summary" | "prompt" | "meeting"
    ) {
        return Err(INVALID);
    }
    let source = identifier(v, "sourceId")?;
    if origin == "dictation"
        && let Some(source) = source
        && let Some(nid) = db
            .query_row(
                "SELECT id FROM notes WHERE origin='dictation' AND source_id=?1
                 AND body=?2 AND project_id IS ?3 ORDER BY n DESC LIMIT 1",
                params![source, text, pid],
                |r| r.get::<_, String>(0),
            )
            .optional()?
    {
        return note(db, &nid);
    }
    let nid: String = db.query_row(
        "INSERT INTO notes(title,body,project_id,origin,source_id,created_at,updated_at)
        VALUES(?1,?2,?3,?4,?5,?6,?6) RETURNING id",
        params![title, text, pid, origin, source, at],
        |r| r.get(0),
    )?;
    note(db, &nid)
}

fn save_project(db: &Connection, v: &Value) -> DbResult<Value> {
    let name = required(v, "name", 192)?.trim();
    if name.chars().any(char::is_control) {
        return Err(INVALID);
    }
    let norm = normalized(name);
    let pid = identifier(v, "id")?;
    if db
        .prepare_cached("SELECT 1 FROM projects WHERE name_key=?1 AND id IS NOT ?2")?
        .exists(params![norm, pid])?
    {
        return Err(Error("Es gibt bereits ein Projekt mit diesem Namen."));
    }
    let pid = if let Some(pid) = pid {
        if db.execute(
            "UPDATE projects SET name=?1,name_key=?2 WHERE id=?3",
            params![name, norm, pid],
        )? == 0
        {
            return Err(MISSING);
        }
        pid.to_owned()
    } else {
        db.query_row(
            "INSERT INTO projects(name,name_key) VALUES (?1,?2) RETURNING id",
            params![name, norm],
            |r| r.get(0),
        )?
    };
    Ok(json!({"id":pid,"name":name}))
}

pub(super) fn call(db: &Connection, op: &str, v: &Value, at: i64) -> DbResult<Value> {
    match op {
        "projects" => list(
            db,
            "SELECT id,name FROM projects ORDER BY name_key",
            [],
            |r| Ok(json!({"id":r.get::<_,String>(0)?,"name":r.get::<_,String>(1)?})),
        ),
        "saveProject" => save_project(db, v),
        "notes" | "noteMonths" | "meetings" => search(db, v, op),
        "note" => note(db, id(v)?),
        "saveNote" => save(db, v, at),
        "deleteNote" | "deleteProject" => {
            let sql = if op == "deleteNote" {
                "DELETE FROM notes WHERE id=?1"
            } else {
                "DELETE FROM projects WHERE id=?1"
            };
            if db.execute(sql, [id(v)?])? == 0 {
                return Err(MISSING);
            }
            Ok(ok())
        }
        _ => Err(INVALID),
    }
}
