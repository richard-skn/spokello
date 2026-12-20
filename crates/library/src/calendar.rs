//! A reviewed, local iCalendar event. No accounts, invitations or network.
//! Reuse the bundled SQLite UTC formatter, independently of the host locale.
use super::*;

fn property(file: &mut String, name: &str, text: &str) -> DbResult<()> {
    let mut line = String::from(name);
    line.push(':');
    let mut chars = text.chars().peekable();
    while let Some(ch) = chars.next() {
        match ch {
            '\r' | '\n' => {
                if ch == '\r' {
                    chars.next_if_eq(&'\n');
                }
                line.push_str("\\n");
            }
            '\\' | ';' | ',' => {
                line.push('\\');
                line.push(ch);
            }
            '\t' => line.push(' '),
            c if c.is_control() => return Err(INVALID),
            c => line.push(c),
        }
    }
    // RFC 5545 section 3.1 uses octets, including the continuation space.
    let mut width = 0;
    for c in line.chars() {
        if width + c.len_utf8() > 75 {
            file.push_str("\r\n ");
            width = 1;
        }
        file.push(c);
        width += c.len_utf8();
    }
    file.push_str("\r\n");
    Ok(())
}

pub(super) fn event(db: &Connection, v: &Value, at: i64) -> DbResult<Value> {
    let title = required(v, "title", 1024)?.trim();
    let description = optional(v, "description", 96 * 1024)?.unwrap_or("").trim();
    if [title, description].iter().any(|s| {
        s.chars().any(|c| {
            (c.is_control() && !matches!(c, '\t' | '\r' | '\n'))
                || matches!(c, '\u{202a}'..='\u{202e}' | '\u{2066}'..='\u{2069}')
        })
    }) {
        return Err(INVALID);
    }
    // The same reviewed export must work as an iCalendar summary and as a
    // single-line subject in a subsequent provider draft. Keep the body intact.
    let single_line;
    let title = if title.contains(['\r', '\n', '\t', '\u{2028}', '\u{2029}']) {
        single_line = title.split_whitespace().collect::<Vec<_>>().join(" ");
        single_line.as_str()
    } else {
        title
    };
    if [title, description]
        .iter()
        .any(|s| whisperless_credentials::sensitive_for_transfer(s))
    {
        return Err(Error(
            "Mögliche Zugangsdaten erkannt. Der Text bleibt auf diesem Gerät.",
        ));
    }
    let start = number(v, "start", 0, at + 1, 253402214399)?;
    let minutes = number(v, "minutes", 0, 5, 1440)?;
    let end = start + minutes * 60;
    let (uid, stamp, from, to): (String, String, String, String) = db.query_row(
        "SELECT lower(hex(randomblob(16))),strftime('%Y%m%dT%H%M%SZ',?1,'unixepoch'),
          strftime('%Y%m%dT%H%M%SZ',?2,'unixepoch'),strftime('%Y%m%dT%H%M%SZ',?3,'unixepoch')",
        [at, start, end],
        |row| Ok((row.get(0)?, row.get(1)?, row.get(2)?, row.get(3)?)),
    )?;
    match optional(v, "format", 12)?.unwrap_or("ics") {
        "json" => {
            // strftime above returns fixed-width, ASCII UTC values.
            let iso = |s: &str| {
                format!(
                    "{}-{}-{}T{}:{}:{}Z",
                    &s[..4],
                    &s[4..6],
                    &s[6..8],
                    &s[9..11],
                    &s[11..13],
                    &s[13..15]
                )
            };
            return Ok(Value::String(serde_json::to_string_pretty(&json!({
                "whisperless":"appointment/1","uid":uid,"title":title,"summary":description,
                "startUtc":iso(&from),"endUtc":iso(&to)
            }))?));
        }
        "ics" => (),
        _ => return Err(INVALID),
    }
    let mut file = format!(
        "BEGIN:VCALENDAR\r\nVERSION:2.0\r\nPRODID:-//Spokello//Meetings//EN\r\nCALSCALE:GREGORIAN\r\n\
         BEGIN:VEVENT\r\nUID:{uid}@spokello.local\r\nDTSTAMP:{stamp}\r\nDTSTART:{from}\r\nDTEND:{to}\r\n"
    );
    property(&mut file, "SUMMARY", title)?;
    if !description.is_empty() {
        property(&mut file, "DESCRIPTION", description)?;
    }
    file.push_str("CLASS:PRIVATE\r\nEND:VEVENT\r\nEND:VCALENDAR\r\n");
    Ok(Value::String(file))
}
