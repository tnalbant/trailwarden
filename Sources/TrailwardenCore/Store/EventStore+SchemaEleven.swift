// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import Foundation

/// The schema 11 migration step, called from `createOrUpgradeSchema()` inside
/// the write transaction `migrate()` holds, so nothing here opens its own.
extension EventStore {
    func migrateToEleven() throws {
        // `unattended`, `sandbox`, `auto`, `default` or NULL when the transcript
        // does not say. Nullable on purpose: an older build that still writes
        // into an upgraded index inserts session rows without it.
        if try !columnExists("mode", in: "sessions") {
            try database.execute("ALTER TABLE sessions ADD COLUMN mode TEXT")
        }
        // What an agent's protection settings said when Trailwarden last looked,
        // one row per change. `snapshot` is the redacted JSON of a
        // `ProtectionSnapshot`. No older code path reads this table.
        try database.execute("""
        CREATE TABLE IF NOT EXISTS protection_snapshots (
            path TEXT NOT NULL,
            agent TEXT NOT NULL,
            captured_at REAL NOT NULL,
            digest TEXT NOT NULL,
            snapshot TEXT NOT NULL,
            confirmed_at REAL,
            PRIMARY KEY (path, captured_at)
        )
        """)
        // The last time the file still said the same thing; NULL means `captured_at`.
        if try !columnExists("confirmed_at", in: "protection_snapshots") {
            try database.execute("ALTER TABLE protection_snapshots ADD COLUMN confirmed_at REAL")
        }
        // Existing sessions have no mode yet: every source is read once more.
        // Rows of sources that no longer exist are kept.
        try requestFullReread()
    }
}
