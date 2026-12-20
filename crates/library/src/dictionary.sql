-- A row is consent for this spelling only. Existing knowledge, suggestions and
-- learned terms start inactive. Edits by an older client invalidate that consent.
CREATE TABLE IF NOT EXISTS dictionary_words (
  id TEXT PRIMARY KEY REFERENCES knowledge(id) ON DELETE CASCADE
) STRICT, WITHOUT ROWID;
CREATE TRIGGER IF NOT EXISTS dictionary_changed
AFTER UPDATE OF term, term_key, alias, alias_key, project_id, blocked, origin ON knowledge
BEGIN
  DELETE FROM dictionary_words WHERE id = OLD.id;
END;
-- Keep older clients with strict JSON readers able to reopen the library.
CREATE TABLE IF NOT EXISTS writing_options (
  singleton INTEGER PRIMARY KEY CHECK(singleton = 1),
  dictionary_enabled INTEGER NOT NULL DEFAULT 1 CHECK(dictionary_enabled IN (0, 1)),
  review_corrections INTEGER NOT NULL DEFAULT 0 CHECK(review_corrections IN (0, 1))
) STRICT;

-- Keep the first spoken form in knowledge so earlier versions can still open
-- the library. Never split a pre-existing, free-form alias on a comma.
CREATE TABLE IF NOT EXISTS dictionary_variants (
  entry_id TEXT NOT NULL REFERENCES knowledge(id) ON DELETE CASCADE,
  position INTEGER NOT NULL CHECK(position BETWEEN 1 AND 7),
  form TEXT NOT NULL,
  form_key TEXT NOT NULL,
  PRIMARY KEY(entry_id, position)
) STRICT, WITHOUT ROWID;
CREATE INDEX IF NOT EXISTS variant_by_form ON dictionary_variants(form_key);

CREATE TRIGGER IF NOT EXISTS dictionary_variants_changed
AFTER UPDATE OF term, term_key, alias, alias_key, project_id, blocked, origin ON knowledge
BEGIN
  DELETE FROM dictionary_variants WHERE entry_id = OLD.id;
END;

CREATE VIEW IF NOT EXISTS dictionary_entries AS
  SELECT k.*, k.alias || coalesce((
    SELECT ', ' || group_concat(form, ', ' ORDER BY position)
    FROM dictionary_variants WHERE entry_id=k.id
  ), '') AS forms FROM knowledge k;
CREATE VIEW IF NOT EXISTS dictionary_aliases AS
  SELECT id,project_id,alias,alias_key FROM knowledge WHERE alias_key IS NOT NULL
  UNION ALL
  SELECT k.id,k.project_id,v.form,v.form_key
  FROM dictionary_variants v JOIN knowledge k ON k.id=v.entry_id;
CREATE VIEW IF NOT EXISTS dictionary_keys AS
  SELECT id,project_id,term_key AS spelling FROM knowledge
  UNION ALL
  SELECT id,project_id,alias_key FROM dictionary_aliases;

-- An older client only knows about the first form. Reject conflicting edits
-- there too, including while a rule is paused.
CREATE TRIGGER IF NOT EXISTS variant_insert_guard
BEFORE INSERT ON knowledge WHEN NEW.origin='manual'
BEGIN
  SELECT RAISE(ABORT, 'variant already assigned') FROM dictionary_variants v
  JOIN knowledge k ON k.id=v.entry_id WHERE k.project_id IS NEW.project_id
    AND v.form_key IN (NEW.alias_key, NEW.term_key);
END;
CREATE TRIGGER IF NOT EXISTS variant_update_guard
BEFORE UPDATE OF term_key, alias_key, project_id, origin ON knowledge WHEN NEW.origin='manual'
BEGIN
  SELECT RAISE(ABORT, 'variant already assigned') FROM dictionary_variants v
  JOIN knowledge k ON k.id=v.entry_id WHERE k.project_id IS NEW.project_id
    AND k.id<>OLD.id AND v.form_key IN (NEW.alias_key, NEW.term_key);
END;
