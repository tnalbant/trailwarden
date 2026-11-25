// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import Foundation

/// The schema 10 migration step, called from `migrate()`. Later 0.4 work that
/// must happen once at the 9 to 10 upgrade belongs in this function.
extension EventStore {
    func migrateToTen() throws {
        // Nullable and unused until the parsers fill them: who said it
        // (`user` or `assistant`) and the redacted unified diff of an edit.
        if try !columnExists("role", in: "events") {
            try database.execute("ALTER TABLE events ADD COLUMN role TEXT")
        }
        if try !columnExists("diff", in: "events") {
            try database.execute("ALTER TABLE events ADD COLUMN diff TEXT")
        }
        // `window` is `primary`, `secondary` or `limit`; `source` is
        // `codexRateLimits` or `claudeLimitMessage`.
        try database.execute("""
        CREATE TABLE IF NOT EXISTS quota_samples (
            agent TEXT NOT NULL,
            session_id TEXT,
            ts REAL NOT NULL,
            window TEXT NOT NULL,
            used_percent REAL,
            window_minutes INTEGER,
            resets_at REAL,
            source TEXT NOT NULL,
            PRIMARY KEY (agent, ts, window)
        )
        """)
        try database.execute("CREATE INDEX IF NOT EXISTS quota_samples_ts ON quota_samples(ts)")
        try rebuildSearchIndexWithPaths()
        // Existing sessions have no role or diff yet: every source is read once
        // more. Event ids are stable, so rows are replaced in place and the
        // reread keeps the rows of sources that no longer exist.
        try requestFullReread()
    }

    /// The search index gains a `paths` column, fed from the JSON array text of
    /// `events.paths`. Same external-content layout as before; the triggers are
    /// recreated for the four columns and the index is rebuilt from `events`.
    private func rebuildSearchIndexWithPaths() throws {
        for trigger in ["events_ai", "events_ad", "events_au"] {
            try database.execute("DROP TRIGGER IF EXISTS \(trigger)")
        }
        try database.execute("DROP TABLE IF EXISTS events_fts")
        try database.execute("""
        CREATE VIRTUAL TABLE events_fts USING fts5(
            preview, command, tool, paths,
            content = 'events', content_rowid = 'rowid', tokenize = 'unicode61'
        )
        """)
        try database.execute("""
        CREATE TRIGGER events_ai AFTER INSERT ON events BEGIN
            INSERT INTO events_fts(rowid, preview, command, tool, paths)
            VALUES (new.rowid, new.preview, new.command, new.tool, new.paths);
        END
        """)
        try database.execute("""
        CREATE TRIGGER events_ad AFTER DELETE ON events BEGIN
            INSERT INTO events_fts(events_fts, rowid, preview, command, tool, paths)
            VALUES ('delete', old.rowid, old.preview, old.command, old.tool, old.paths);
        END
        """)
        try database.execute("""
        CREATE TRIGGER events_au AFTER UPDATE ON events BEGIN
            INSERT INTO events_fts(events_fts, rowid, preview, command, tool, paths)
            VALUES ('delete', old.rowid, old.preview, old.command, old.tool, old.paths);
            INSERT INTO events_fts(rowid, preview, command, tool, paths)
            VALUES (new.rowid, new.preview, new.command, new.tool, new.paths);
        END
        """)
        try database.execute("INSERT INTO events_fts(events_fts) VALUES('rebuild')")
    }
}
