// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import Foundation

/// The schema 12 migration step, called from `createOrUpgradeSchema()` inside
/// the write transaction `migrate()` holds, so nothing here opens its own.
extension EventStore {
    func migrateToTwelve() throws {
        // The search index follows an update only when a searchable column
        // changed. Re-running the rules rewrites the hits of thousands of rows,
        // and each used to be taken out of the search index and put back.
        try database.execute("DROP TRIGGER IF EXISTS events_au")
        try database.execute("""
        CREATE TRIGGER events_au AFTER UPDATE OF preview, command, tool, paths ON events
        WHEN (old.preview, old.command, old.tool, old.paths) IS NOT (new.preview, new.command, new.tool, new.paths)
        BEGIN
            INSERT INTO events_fts(events_fts, rowid, preview, command, tool, paths)
            VALUES ('delete', old.rowid, old.preview, old.command, old.tool, old.paths);
            INSERT INTO events_fts(rowid, preview, command, tool, paths)
            VALUES (new.rowid, new.preview, new.command, new.tool, new.paths);
        END
        """)
        // `tok_cache_write_hour` is empty on the rows so far: Claude Code's files
        // are read once more. An index that still owes an earlier reread gets it
        // here, because `upgrade()` marks those as done after the schema steps.
        if try needsClaudeShapesReread() {
            try requestFullReread()
        } else {
            let files = try database
                .prepare("DELETE FROM scanned_files WHERE agent = ? AND missing_since IS NULL")
            try files.bind([.text(Agent.claudeCode.rawValue)])
            try files.step()
            if try needsOpencodePartsReread() {
                try requestReread(agent: .opencode)
            }
        }
        // One event in several hundred has a hit; an allowance looks at those only.
        try database.execute(
            "CREATE INDEX IF NOT EXISTS idx_events_hits ON events(ts) WHERE risk <> '[]'")
        // An index without events holds nothing that was masked by older shapes.
        let any = try database.prepare("SELECT 1 FROM events LIMIT 1")
        if try !any.step() {
            try setMetaValue(Redactor.fingerprint, for: Self.maskingKey)
        }
    }
}
