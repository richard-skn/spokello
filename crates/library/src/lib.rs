//! Local storage for Spokello. This crate never opens a network connection.
mod agreements;
mod calendar;
mod changes;
pub use changes::compare as correction_changes;
mod dictation;
mod dictionary;
mod knowledge;
mod notes;
mod typing;
#[cfg(windows)]
pub mod windows;
pub mod wordlist;

use rusqlite::functions::FunctionFlags;
use rusqlite::{Connection, OpenFlags, OptionalExtension, Params, Row, TransactionBehavior};
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};
use spokello_credentials::sensitive;
use std::fs::OpenOptions;
use std::io::Read;
#[cfg(unix)]
use std::os::unix::fs::{DirBuilderExt, MetadataExt, OpenOptionsExt, PermissionsExt};
#[cfg(windows)]
use std::os::windows::fs::OpenOptionsExt;
use std::path::Path;
use std::time::{Duration, SystemTime, UNIX_EPOCH};
use unicode_normalization::UnicodeNormalization;

/// All SQL and validation errors cross the application boundary as fixed text.
#[derive(Debug)]
struct Error(&'static str);
type DbResult<T> = Result<T, Error>;

impl From<rusqlite::Error> for Error {
    fn from(_: rusqlite::Error) -> Self {
        Self("Lokale Daten konnten nicht verarbeitet werden. Speicherplatz und Zugriff prüfen.")
    }
}
impl From<std::io::Error> for Error {
    fn from(_: std::io::Error) -> Self {
        Self("Die lokale Datenbank ist nicht sicher zugänglich.")
    }
}
impl From<serde_json::Error> for Error {
    fn from(_: serde_json::Error) -> Self {
        INVALID
    }
}

const INVALID: Error = Error("Ungültige oder unvollständige Eingabe.");
const MISSING: Error = Error("Der Eintrag ist nicht mehr vorhanden.");
const FILE_ERROR: Error = Error("Bitte einen privaten, beschreibbaren Speicherort wählen.");
const MAX_TEXT: usize = 512 * 1024;
const DB_ID: i64 = 1464619842;
const DAY: i64 = 86400;

fn public<T>(result: DbResult<T>) -> Result<T, String> {
    result.map_err(|e| e.0.to_owned())
}

fn now() -> i64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap_or_default()
        .as_secs() as i64
}

fn normalized(s: &str) -> String {
    s.trim().nfc().collect::<String>().to_lowercase()
}

fn checked(s: &str, max: usize) -> DbResult<&str> {
    if s.len() > max || s.contains('\0') {
        return Err(INVALID);
    }
    if sensitive(s) {
        return Err(Error(
            "Mögliche Zugangsdaten erkannt. Der Inhalt wird nicht gespeichert.",
        ));
    }
    Ok(s)
}

fn optional<'a>(v: &'a Value, key: &str, max: usize) -> DbResult<Option<&'a str>> {
    match &v[key] {
        Value::Null => Ok(None),
        Value::String(s) => Ok(Some(checked(s, max)?)),
        _ => Err(INVALID),
    }
}

fn required<'a>(v: &'a Value, key: &str, max: usize) -> DbResult<&'a str> {
    optional(v, key, max)?
        .filter(|s| !s.trim().is_empty())
        .ok_or(INVALID)
}

fn identifier<'a>(v: &'a Value, key: &str) -> DbResult<Option<&'a str>> {
    let id = optional(v, key, 128)?;
    if id.is_some_and(|s| {
        s.is_empty()
            || !s
                .bytes()
                .all(|b| b.is_ascii_alphanumeric() || b"-_.:".contains(&b))
    }) {
        return Err(INVALID);
    }
    Ok(id)
}

fn id(v: &Value) -> DbResult<&str> {
    identifier(v, "id")?.ok_or(INVALID)
}

fn flag(v: &Value, key: &str, default: bool) -> DbResult<bool> {
    match v.get(key) {
        Some(Value::Bool(b)) => Ok(*b),
        None | Some(Value::Null) => Ok(default),
        _ => Err(INVALID),
    }
}

fn number(v: &Value, key: &str, default: i64, min: i64, max: i64) -> DbResult<i64> {
    let n = match v.get(key) {
        None | Some(Value::Null) => default,
        Some(x) => x.as_i64().ok_or(INVALID)?,
    };
    if !(min..=max).contains(&n) {
        return Err(INVALID);
    }
    Ok(n)
}

fn page(v: &Value) -> DbResult<(i64, i64)> {
    Ok((
        number(v, "limit", 100, 1, 500)?,
        number(v, "offset", 0, 0, i32::MAX.into())?,
    ))
}

// A missing project filter means all. Explicit null selects unassigned entries.
fn project_filter(v: &Value) -> DbResult<Option<&str>> {
    if v.get("projectId").is_none() {
        return Ok(None);
    }
    Ok(Some(identifier(v, "projectId")?.unwrap_or("")))
}

fn project<'a>(db: &Connection, v: &'a Value) -> DbResult<Option<&'a str>> {
    let project = identifier(v, "projectId")?;
    if let Some(pid) = project
        && !db
            .prepare_cached("SELECT 1 FROM projects WHERE id=?1")?
            .exists([pid])?
    {
        return Err(Error("Projekt nicht gefunden. Bitte erneut auswählen."));
    }
    Ok(project)
}

fn list(
    db: &Connection,
    sql: &str,
    params: impl Params,
    read: impl FnMut(&Row<'_>) -> rusqlite::Result<Value>,
) -> DbResult<Value> {
    let mut stmt = db.prepare_cached(sql)?;
    let results = stmt
        .query_map(params, read)?
        .collect::<rusqlite::Result<Vec<_>>>()?;
    Ok(Value::Array(results))
}

fn ok() -> Value {
    json!({"ok":true})
}

#[derive(Clone, Debug, Serialize, Deserialize)]
#[serde(rename_all = "camelCase", deny_unknown_fields)]
struct Settings {
    history_days: i64,
    audio_mode: String,
    audio_days: i64,
    learning: bool,
    stats: bool,
    typing_wpm: i64,
    private_mode: bool,
}

impl Default for Settings {
    fn default() -> Self {
        Self {
            history_days: 30,
            audio_mode: "off".into(),
            audio_days: 1,
            learning: true,
            stats: true,
            typing_wpm: 45,
            private_mode: false,
        }
    }
}

impl Settings {
    fn validate(&self) -> DbResult<()> {
        if !(-1..=36500).contains(&self.history_days)
            || !(-1..=36500).contains(&self.audio_days)
            || !(1..=500).contains(&self.typing_wpm)
            || !matches!(self.audio_mode.as_str(), "off" | "failures" | "all")
        {
            return Err(INVALID);
        }
        Ok(())
    }

    fn read(db: &Connection) -> DbResult<Self> {
        let value: Option<String> = db
            .query_row("SELECT value FROM settings WHERE singleton=1", [], |r| {
                r.get(0)
            })
            .optional()?;
        let settings: Self = match value {
            Some(s) => serde_json::from_str(&s)?,
            None => Self::default(),
        };
        settings.validate()?;
        Ok(settings)
    }

    fn snapshot(&self, db: &Connection) -> DbResult<Value> {
        let mut value = serde_json::to_value(self)?;
        value["reviewCorrections"] = json!(
            db.prepare_cached("SELECT 1 FROM writing_options WHERE review_corrections=1")?
                .exists([])?
        );
        Ok(value)
    }

    fn update(self, db: &Connection, patch: &Value, at: i64) -> DbResult<Value> {
        let mut value = serde_json::to_value(self)?;
        value
            .as_object_mut()
            .ok_or(INVALID)?
            .extend(patch.as_object().ok_or(INVALID)?.clone());
        // Rollback must work even with review enabled. Earlier settings and
        // desktop preference readers reject unknown fields in persisted JSON.
        if let Some(option) = value
            .as_object_mut()
            .ok_or(INVALID)?
            .remove("reviewCorrections")
        {
            db.execute(
                "INSERT INTO writing_options(singleton,review_corrections) VALUES(1,?1)
                 ON CONFLICT(singleton) DO UPDATE SET review_corrections=excluded.review_corrections",
                [option.as_bool().ok_or(INVALID)?],
            )?;
        }
        let next: Self = serde_json::from_value(value.clone())?;
        next.validate()?;
        db.execute("INSERT INTO settings VALUES(1,?1) ON CONFLICT(singleton) DO UPDATE SET value=excluded.value",[value.to_string()])?;
        dictation::purge(db, &next, at)?;
        next.snapshot(db)
    }
}

/// One connection per app. Share it on the worker queue or behind a mutex.
pub struct Library {
    db: Connection,
    // Keep SQLite's directory pinned through the last journal operation and connection close.
    #[cfg(windows)]
    _directory: Option<std::fs::File>,
}

impl Library {
    pub fn open(path: &Path) -> Result<Self, String> {
        public(Self::open_local(path))
    }

    fn open_local(path: &Path) -> DbResult<Self> {
        let name = path.file_name().ok_or(FILE_ERROR)?;
        if name == ":memory:" {
            return Err(FILE_ERROR);
        }
        let parent = path
            .parent()
            .filter(|d| !d.as_os_str().is_empty())
            .unwrap_or(Path::new("."));
        #[cfg(unix)]
        let (path, uid) = {
            std::fs::DirBuilder::new()
                .recursive(true)
                .mode(0o700)
                .create(parent)?;
            if parent.is_symlink() {
                return Err(FILE_ERROR);
            }
            let dir = parent.canonicalize()?;
            let meta = dir.metadata()?;
            // SAFETY: geteuid takes no parameters and returns the process's effective user ID.
            let uid = unsafe { libc::geteuid() };
            if meta.uid() != uid || meta.mode() & 0o022 != 0 {
                return Err(FILE_ERROR);
            }
            (dir.join(name), uid)
        };
        #[cfg(windows)]
        if !windows::plain_name(name) {
            return Err(FILE_ERROR);
        }
        #[cfg(windows)]
        let directory = windows::open_directory(parent, true)?;
        for suffix in ["", "-journal", "-wal", "-shm"] {
            let mut file_name = path.as_os_str().to_owned();
            file_name.push(suffix);
            let mut options = OpenOptions::new();
            options.read(true).write(true).create(suffix.is_empty());
            #[cfg(unix)]
            options
                .mode(0o600)
                .custom_flags(libc::O_NOFOLLOW | libc::O_NONBLOCK);
            #[cfg(windows)]
            options.custom_flags(
                windows_sys::Win32::Storage::FileSystem::FILE_FLAG_OPEN_REPARSE_POINT,
            );
            let mut file = match options.open(&file_name) {
                Ok(file) => file,
                Err(e) if e.kind() == std::io::ErrorKind::NotFound && !suffix.is_empty() => {
                    continue;
                }
                Err(e) => return Err(e.into()),
            };
            let meta = file.metadata()?;
            #[cfg(unix)]
            if !meta.is_file() || meta.nlink() != 1 || meta.uid() != uid {
                return Err(FILE_ERROR);
            }
            #[cfg(windows)]
            if windows::file_info(&file)?.nNumberOfLinks != 1 {
                return Err(FILE_ERROR);
            }
            if suffix.is_empty() && meta.len() != 0 {
                // Check SQLite's file signature and application_id before touching permissions.
                let mut header = [0; 72];
                file.read_exact(&mut header)?;
                if &header[..16] != b"SQLite format 3\0"
                    || header[68..72] != (DB_ID as u32).to_be_bytes()
                {
                    return Err(Error("Diese Datei ist keine Spokello-Datenbank."));
                }
            }
            #[cfg(unix)]
            if meta.mode() & 0o7777 != 0o600 {
                file.set_permissions(std::fs::Permissions::from_mode(0o600))?;
            }
        }
        let mut db = Connection::open_with_flags(
            path,
            OpenFlags::SQLITE_OPEN_READ_WRITE
                | OpenFlags::SQLITE_OPEN_NOFOLLOW
                | OpenFlags::SQLITE_OPEN_NO_MUTEX,
        )?;
        db.busy_timeout(Duration::from_secs(3))?;
        db.execute_batch("PRAGMA foreign_keys=ON; PRAGMA trusted_schema=OFF; PRAGMA temp_store=MEMORY; PRAGMA secure_delete=ON;")?;
        let search_flags = FunctionFlags::SQLITE_UTF8
            | FunctionFlags::SQLITE_DETERMINISTIC
            | FunctionFlags::SQLITE_DIRECTONLY;
        db.create_scalar_function("sp_contains", 2, search_flags, |args| {
            let needle = args.get_raw(1).as_str()?;
            Ok(args
                .get_raw(0)
                .as_str_or_null()?
                .is_some_and(|s| normalized(s).contains(needle)))
        })?;
        db.create_scalar_function(
            "sp_history_match",
            4,
            search_flags,
            dictation::history_match,
        )?;
        let tx = db.transaction_with_behavior(TransactionBehavior::Immediate)?;
        let app: i64 = tx.query_row("PRAGMA application_id", [], |r| r.get(0))?;
        let version: i64 = tx.query_row("PRAGMA user_version", [], |r| r.get(0))?;
        match (app, version) {
            (0, 0) if !tx.prepare("SELECT 1 FROM sqlite_schema")?.exists([])? => {
                tx.execute_batch(include_str!("schema.sql"))?
            }
            // Previously stored entries have no trustworthy learning permission.
            (DB_ID, 1) => tx.execute_batch(
                "ALTER TABLE history ADD COLUMN learning_scope INTEGER NOT NULL DEFAULT 0;
                CREATE INDEX IF NOT EXISTS history_without_text ON history(id) WHERE body IS NULL;
                CREATE INDEX IF NOT EXISTS knowledge_by_term ON knowledge(term_key,project_id);
                PRAGMA user_version=2;",
            )?,
            (DB_ID, 2..=4) => (),
            _ => {
                return Err(Error(
                    "Diese Datenbank ist unbekannt oder benötigt eine andere App-Version.",
                ));
            }
        }
        if app == DB_ID && version < 3 {
            // A corrected revision can keep the same provenance as the original.
            tx.execute_batch(
                "DROP INDEX IF EXISTS note_per_dictation;
                 CREATE INDEX IF NOT EXISTS notes_by_dictation ON notes(source_id) WHERE origin='dictation';
                 PRAGMA user_version=3;",
            )?;
        }
        if app == DB_ID && version < 4 {
            tx.execute_batch(
                "ALTER TABLE knowledge ADD COLUMN alias TEXT NOT NULL DEFAULT '';
                 ALTER TABLE knowledge ADD COLUMN alias_key TEXT CHECK (
                     (alias='' AND alias_key IS NULL) OR
                     (alias<>'' AND alias_key IS NOT NULL AND origin='manual' AND NOT blocked));
                 CREATE UNIQUE INDEX alias_in_project ON knowledge(alias_key,coalesce(project_id,''))
                     WHERE alias_key IS NOT NULL;
                 PRAGMA user_version=4;",
            )?;
        }
        // The old schema checked the literal prefix. Rebuild just this category
        // table and its cleanup trigger in the existing startup transaction.
        let legacy_failures = tx
            .prepare(
                "SELECT 1 FROM sqlite_schema WHERE type='table' AND name='dictation_failures'
                 AND instr(sql,'WL-')>0 AND instr(sql,'SP-')=0",
            )?
            .exists([])?;
        if legacy_failures {
            tx.execute_batch(
                "DROP TRIGGER IF EXISTS clear_dictation_failure;
                 ALTER TABLE dictation_failures RENAME TO legacy_dictation_failures;",
            )?;
        }
        tx.execute_batch(include_str!("flags.sql"))?;
        if legacy_failures {
            tx.execute_batch(
                "INSERT INTO dictation_failures(id, code)
                 SELECT id, 'SP-' || substr(code,4) FROM legacy_dictation_failures;
                 DROP TABLE legacy_dictation_failures;",
            )?;
        }
        tx.execute_batch(include_str!("dictionary.sql"))?;
        dictation::purge(&tx, &Settings::read(&tx)?, now())?;
        tx.commit()?;
        Ok(Self {
            db,
            #[cfg(windows)]
            _directory: Some(directory),
        })
    }

    fn with_data<T>(
        &mut self,
        work: impl FnOnce(&Connection, Settings, i64) -> DbResult<T>,
    ) -> DbResult<T> {
        let mut tx = self
            .db
            .transaction_with_behavior(TransactionBehavior::Immediate)?;
        let settings = Settings::read(&tx)?;
        let at = now();
        dictation::purge(&tx, &settings, at)?;
        // A failed read of expired audio must not roll back its scheduled deletion.
        let action = tx.savepoint()?;
        let result = work(&action, settings, at);
        if result.is_ok() {
            action.commit()?;
        } else {
            action.finish()?;
        }
        tx.commit()?;
        result
    }

    /// Read only the privacy setting, without triggering a purge or a write transaction.
    pub fn private_mode(&self) -> Result<bool, String> {
        public(Settings::read(&self.db)).map(|settings| settings.private_mode)
    }

    /// There is deliberately no bridge operation accepting arbitrary log text.
    /// A failed diagnostic write must never turn a valid dictation into an error.
    pub fn log_diagnostic(&self, detail: &str, success: bool) {
        if let Ok(settings) = Settings::read(&self.db)
            && !settings.private_mode
            && settings.history_days != 0
            && (!success || settings.stats)
        {
            let _ = self.db.execute(
                "INSERT INTO diagnostic_log(at,success,detail) VALUES(?1,?2,?3)",
                rusqlite::params![now(), success, detail],
            );
        }
    }

    /// Claim this build once, even if two windows open together. Never go backwards on rollback.
    pub fn first_desktop_launch(&self, build: u32) -> Result<bool, String> {
        public(
            self.db
                .execute(
                    "INSERT INTO desktop_release VALUES(1,?1)
             ON CONFLICT(singleton) DO UPDATE SET build=excluded.build WHERE build<excluded.build",
                    [build],
                )
                .map_err(Error::from),
        )
        .map(|n| n == 1)
    }

    pub fn call(&mut self, operation: &str, data: Value) -> Result<Value, String> {
        if !data.is_object() && !data.is_null() {
            return Err(INVALID.0.into());
        }
        if operation == "typingRate" {
            return if self.private_mode()? {
                Err(INVALID.0.into())
            } else {
                public(typing::rate(&data))
            };
        }
        public(self.with_data(|db, s, at| match operation {
            "meetingAgreements" if !s.private_mode => agreements::find(&data),
            "meetingAgreements" => Err(INVALID),
            "calendarDraft" if !s.private_mode => calendar::event(db, &data, at),
            "calendarDraft" => Err(INVALID),
            "settings" => s.snapshot(db),
            "diagnosticLog" if !s.private_mode => list(
                db,
                "SELECT at,detail FROM diagnostic_log ORDER BY sequence DESC LIMIT 50",
                [],
                |row| Ok(json!({"at":row.get::<_,i64>(0)?, "detail":row.get::<_,String>(1)?})),
            ),
            "clearDiagnosticLog" if !s.private_mode => {
                db.execute("DELETE FROM diagnostic_log", [])?;
                Ok(ok())
            }
            "setSettings" => s.update(db, &data, at),
            "purge" => Ok(ok()),
            "projects" | "saveProject" | "deleteProject" | "notes" | "note" | "saveNote"
            | "markNote" | "deleteNote" | "noteMonths" | "meetings" => {
                notes::call(db, operation, &data, at)
            }
            "latestDictation" | "recentDictations" | "dictationText" | "recoveryPending"
            | "confirmHandoff" | "recordDelivery" | "deliveryStats" | "usageReport" | "history"
            | "historyMonths" | "editHistory" | "markHistory" | "deleteHistory"
            | "clearHistory" | "clearAudio" | "clearText" | "stats" | "resetStats" => {
                dictation::call(db, operation, &data, &s, at)
            }
            "dictionaryInfo"
            | "setDictionaryEnabled"
            | "saveDictionaryWord"
            | "setDictionaryWord"
            | "dictionaryPreview"
            | "dictionaryApply"
            | "dictionaryExport" => dictionary::call(db, operation, &data, &s, at),
            "knowledge" | "saveKnowledge" | "deleteKnowledge" | "blockKnowledge"
            | "clearKnowledge" | "learnCorrection" | "context" | "suggestions" => {
                knowledge::call(db, operation, &data, &s, at)
            }
            _ => Err(Error("Unbekannte Datenaktion.")),
        }))
    }

    pub fn record(&mut self, data: Value, pcm: &[i16]) -> Result<Value, String> {
        public(self.with_data(|db, s, at| dictation::record(db, &data, pcm, &s, at)))
    }

    /// Complete a successful private dictation. Only an explicit note carries text and project.
    pub fn finish_private(
        &mut self,
        id: &str,
        retry: bool,
        note: Option<(&str, Option<&str>)>,
    ) -> Result<Option<String>, String> {
        public(self.with_data(|db, s, at| dictation::finish_private(db, &s, at, id, retry, note)))
    }

    pub fn audio(&mut self, id: &str) -> Result<Vec<i16>, String> {
        public(self.with_data(|db, _, _| dictation::audio(db, id)))
    }
}
