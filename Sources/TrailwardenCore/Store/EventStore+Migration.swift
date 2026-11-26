// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import Foundation

/// Bringing an index to `schemaVersion`. A current index needs no write lock,
/// so opening one never waits for (or fails on) a running scan. An index that
/// is behind is upgraded inside one write transaction, and the version is read
/// again once the lock is held: two first opens after an upgrade (the app and
/// the MCP server) cannot both run a migration step.
extension EventStore {
    func migrate() throws {
        // Neither pragma can change inside a transaction; both are no-ops on a
        // file already in WAL mode.
        try database.execute("PRAGMA journal_mode = WAL")
        try database.execute("PRAGMA synchronous = NORMAL")
        guard try userVersion() < Self.schemaVersion || needsClaudeShapesReread() else { return }
        try database.transaction {
            if try userVersion() < Self.schemaVersion {
                try createOrUpgradeSchema()
                try database.execute("PRAGMA user_version = \(Self.schemaVersion)")
                // The schema steps already reread every source.
                try setMetaValue("1", for: Self.claudeShapesRereadKey)
            } else if try needsClaudeShapesReread() {
                try requestFullReread()
                try setMetaValue("1", for: Self.claudeShapesRereadKey)
            }
        }
    }

    /// Indexes already at schema 11 were read before the parsers learned
    /// Claude Code's `permissionMode` on user records and `quotaLimits`; this
    /// `meta` key marks the one extra reread that picks those up.
    static let claudeShapesRereadKey = "reread.claude-shapes-0.5"

    func needsClaudeShapesReread() throws -> Bool {
        try metaValue(Self.claudeShapesRereadKey) == nil
    }
}
