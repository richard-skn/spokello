-- Additive to schema 4. Older clients keep working and delete flags by cascade.
CREATE TABLE IF NOT EXISTS history_flags (
  id TEXT PRIMARY KEY REFERENCES history(id) ON DELETE CASCADE,
  favorite INTEGER NOT NULL DEFAULT 0 CHECK(favorite IN (0,1)),
  archived INTEGER NOT NULL DEFAULT 0 CHECK(archived IN (0,1))
) STRICT, WITHOUT ROWID;
CREATE TABLE IF NOT EXISTS note_favorites (
  id TEXT PRIMARY KEY REFERENCES notes(id) ON DELETE CASCADE
) STRICT, WITHOUT ROWID;

-- Use the same direction for created_at and the implicit rowid. Both the
-- first history page and quick copy can then stop at the requested row,
-- including failures in history and skipping them for quick copy.
CREATE INDEX IF NOT EXISTS history_chronological ON history(created_at);

-- A confirmed AI destination belongs to both the retained text and its statistic.
CREATE TABLE IF NOT EXISTS assistant_handoffs (
  id TEXT PRIMARY KEY REFERENCES history(id) ON DELETE CASCADE REFERENCES counted(id) ON DELETE CASCADE,
  app TEXT NOT NULL CHECK(app IN ('ChatGPT','Claude','Codex')),
  spoken_words INTEGER NOT NULL CHECK(spoken_words >= 0),
  wait_ms INTEGER NOT NULL CHECK(wait_ms BETWEEN 0 AND 86400000)
) STRICT, WITHOUT ROWID;
CREATE TRIGGER IF NOT EXISTS expire_assistant_handoff AFTER UPDATE OF body ON history
WHEN NEW.body IS NULL BEGIN
  DELETE FROM assistant_handoffs WHERE id=NEW.id;
END;

-- Only the explicitly included total per confirmed assistant handoff.
CREATE TABLE IF NOT EXISTS assistant_edits (
  id TEXT PRIMARY KEY REFERENCES assistant_handoffs(id) ON DELETE CASCADE,
  edit_ms INTEGER NOT NULL CHECK(edit_ms BETWEEN 1 AND 86400000)
) STRICT, WITHOUT ROWID;

-- Keep only a public category for new failures. No provider error payload or path.
CREATE TABLE IF NOT EXISTS dictation_failures (
  id TEXT PRIMARY KEY REFERENCES history(id) ON DELETE CASCADE,
  -- An older client can still write its own category after a rollback.
  code TEXT NOT NULL CHECK(length(code) BETWEEN 8 AND 22 AND
    (code GLOB 'SP-[A-Z]*-[0-9][0-9]' OR code GLOB 'WL-[A-Z]*-[0-9][0-9]'))
) STRICT, WITHOUT ROWID;
CREATE TRIGGER IF NOT EXISTS clear_dictation_failure AFTER UPDATE OF failed,body ON history
WHEN NEW.failed = 0 OR NEW.body IS NULL BEGIN
  DELETE FROM dictation_failures WHERE id=NEW.id;
END;

-- A later, explicit choice of destination must not rewrite the automatic outcome.
CREATE TABLE IF NOT EXISTS dictation_delivery (
  id TEXT PRIMARY KEY REFERENCES history(id) ON DELETE CASCADE,
  initial TEXT NOT NULL CHECK(initial IN ('confirmed','uncertain','draft','prepared','note','retry')),
  followup TEXT CHECK(followup IN ('manual','manualUncertain','manualNote')),
  wait_ms INTEGER CHECK(wait_ms IS NULL OR (initial='confirmed' AND wait_ms BETWEEN 0 AND 86400000))
) STRICT, WITHOUT ROWID;
CREATE TRIGGER IF NOT EXISTS expire_delivery AFTER UPDATE OF failed,body ON history
WHEN NEW.failed OR NEW.body IS NULL BEGIN
  DELETE FROM dictation_delivery WHERE id=NEW.id;
END;
CREATE TRIGGER IF NOT EXISTS expire_delivery_wait AFTER DELETE ON counted BEGIN
  UPDATE dictation_delivery SET wait_ms=NULL WHERE id=OLD.id AND wait_ms IS NOT NULL;
END;

-- One high-water mark for the visible desktop app. Background jobs and the CLI never advance it.
CREATE TABLE IF NOT EXISTS desktop_release (
  singleton INTEGER PRIMARY KEY CHECK(singleton=1),
  build INTEGER NOT NULL CHECK(build>0)
) STRICT;

-- No link to a person, recording, window or provider request. Never exported with history.
CREATE TABLE IF NOT EXISTS diagnostic_log (
  sequence INTEGER PRIMARY KEY,
  at INTEGER NOT NULL,
  success INTEGER NOT NULL CHECK(success IN (0,1)),
  detail TEXT NOT NULL CHECK(length(detail) BETWEEN 1 AND 1536)
) STRICT;
CREATE TRIGGER IF NOT EXISTS cap_diagnostic_log AFTER INSERT ON diagnostic_log BEGIN
  DELETE FROM diagnostic_log WHERE sequence <= NEW.sequence - 50;
END;
