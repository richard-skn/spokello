PRAGMA application_id = 1464619842;
PRAGMA user_version = 4;

CREATE TABLE settings (
    singleton INTEGER PRIMARY KEY CHECK(singleton = 1),
    value TEXT NOT NULL
) STRICT;

CREATE TABLE projects (
    id TEXT PRIMARY KEY DEFAULT (lower(hex(randomblob(16)))),
    name TEXT NOT NULL,
    name_key TEXT NOT NULL UNIQUE
) STRICT;

-- The independent note survives expiration of the source transcript.
CREATE TABLE notes (
    n INTEGER PRIMARY KEY,
    id TEXT NOT NULL UNIQUE DEFAULT (lower(hex(randomblob(16)))),
    title TEXT NOT NULL,
    body TEXT NOT NULL,
    project_id TEXT REFERENCES projects(id) ON DELETE SET NULL,
    origin TEXT NOT NULL,
    source_id TEXT,
    created_at INTEGER NOT NULL,
    updated_at INTEGER NOT NULL
) STRICT;
CREATE INDEX notes_by_date ON notes(updated_at DESC, n DESC);
CREATE INDEX notes_by_dictation ON notes(source_id) WHERE origin = 'dictation';
CREATE VIRTUAL TABLE note_search USING fts5(
    title, body, content = 'notes', content_rowid = 'n', tokenize = 'unicode61 remove_diacritics 2'
);
INSERT INTO note_search(note_search,rank) VALUES('secure-delete',1);
CREATE TRIGGER note_added AFTER INSERT ON notes BEGIN
    INSERT INTO note_search(rowid,title,body) VALUES(new.n,new.title,new.body);
END;
CREATE TRIGGER note_removed AFTER DELETE ON notes BEGIN
    INSERT INTO note_search(note_search,rowid,title,body) VALUES('delete',old.n,old.title,old.body);
END;
CREATE TRIGGER note_changed AFTER UPDATE OF title, body ON notes BEGIN
    INSERT INTO note_search(note_search,rowid,title,body) VALUES('delete',old.n,old.title,old.body);
    INSERT INTO note_search(rowid,title,body) VALUES(new.n,new.title,new.body);
END;

CREATE TABLE history (
    id TEXT PRIMARY KEY,
    created_at INTEGER NOT NULL,
    mode TEXT NOT NULL,
    body TEXT,
    raw_text TEXT,
    duration_ms INTEGER NOT NULL,
    model TEXT NOT NULL,
    source_app TEXT NOT NULL,
    project_id TEXT REFERENCES projects(id) ON DELETE SET NULL,
    failed INTEGER NOT NULL,
    sample_rate INTEGER NOT NULL,
    learning_scope INTEGER NOT NULL DEFAULT 0
) STRICT;
CREATE INDEX history_by_date ON history(created_at DESC);
CREATE INDEX history_without_text ON history(id) WHERE body IS NULL;
-- Listing the history never needs to fetch or decode a recording.
CREATE TABLE audio (
    id TEXT PRIMARY KEY REFERENCES history(id) ON DELETE CASCADE,
    pcm BLOB NOT NULL
) STRICT;

CREATE TABLE totals (
    day TEXT PRIMARY KEY,
    dictations INTEGER NOT NULL,
    words INTEGER NOT NULL,
    duration_ms INTEGER NOT NULL
) STRICT;
-- Opaque recording IDs only, never the transcript or the project.
CREATE TABLE counted (id TEXT PRIMARY KEY) STRICT, WITHOUT ROWID;

CREATE TABLE knowledge (
    id TEXT PRIMARY KEY DEFAULT (lower(hex(randomblob(16)))),
    project_id TEXT REFERENCES projects(id) ON DELETE CASCADE,
    term TEXT NOT NULL,
    term_key TEXT NOT NULL,
    detail TEXT NOT NULL,
    origin TEXT NOT NULL,
    blocked INTEGER NOT NULL DEFAULT 0,
    created_at INTEGER NOT NULL,
    updated_at INTEGER NOT NULL,
    last_used_at INTEGER,
    alias TEXT NOT NULL DEFAULT '',
    alias_key TEXT CHECK (
        (alias='' AND alias_key IS NULL) OR
        (alias<>'' AND alias_key IS NOT NULL AND origin='manual' AND NOT blocked)
    )
) STRICT;
CREATE UNIQUE INDEX term_in_project ON knowledge(coalesce(project_id,''),term_key);
CREATE UNIQUE INDEX alias_in_project ON knowledge(alias_key,coalesce(project_id,'')) WHERE alias_key IS NOT NULL;
CREATE INDEX knowledge_by_project ON knowledge(project_id, term_key);
CREATE INDEX knowledge_by_term ON knowledge(term_key, project_id);

-- One independent observation per term and dictation. Never store the source sentence.
CREATE TABLE evidence (
    entry_id TEXT NOT NULL REFERENCES knowledge(id) ON DELETE CASCADE,
    dictation_id TEXT NOT NULL,
    corrected INTEGER NOT NULL,
    PRIMARY KEY (entry_id,dictation_id)
) STRICT, WITHOUT ROWID;
CREATE INDEX evidence_by_dictation ON evidence(dictation_id);

CREATE VIEW vocabulary AS
    SELECT k.*, (SELECT count(*) FROM evidence e WHERE entry_id = k.id) AS uses
    FROM knowledge k
    WHERE k.origin <> 'history' OR k.blocked OR uses >= 2;
