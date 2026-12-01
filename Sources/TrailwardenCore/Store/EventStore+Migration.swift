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
        guard try userVersion() < Self.schemaVersion || needsClaudeShapesReread()
            || needsHarnessTitlesRepair() || needsOpencodePartsReread()
        else { return }
        // Another process may be running this same migration, and on a large
        // index it holds the lock far longer than a scan: schema 9 → 11 took
        // 9 s for 256 000 events on an M1, where the usual 5 s wait ended in
        // "database is locked". Wait for it; once it commits, the version read
        // below is current and this pass does nothing.
        try database.waitingForLock(upTo: Self.migrationLockWaitMilliseconds) {
            try upgrade()
        }
    }

    /// Whether opening the index at `url` would upgrade it first, and so may
    /// wait up to `migrationLockWaitMilliseconds` for another process doing the
    /// same. Reads only; takes no lock, creates nothing. The app opens such an
    /// index off the main thread so the window does not freeze while it waits.
    public static func needsUpgrade(at url: URL) -> Bool {
        guard FileManager.default.fileExists(atPath: url.path),
              let database = try? SQLiteDatabase(path: url.path)
        else { return true }
        do {
            let version = try database.prepare("PRAGMA user_version")
            guard try version.step(), (version.int(0) ?? 0) >= schemaVersion else { return true }
            let keys = [claudeShapesRereadKey, harnessTitlesRepairKey, opencodePartsRereadKey]
            let marks = try database.prepare("SELECT COUNT(*) FROM meta WHERE key IN (?, ?, ?)")
            try marks.bind(keys.map { .text($0) })
            return try !marks.step() || marks.int(0) != keys.count
        } catch {
            return true
        }
    }

    /// Two minutes: room for an index several times the size measured above on
    /// a slower Mac, and still an answer rather than a hang if a writer is stuck.
    static let migrationLockWaitMilliseconds: Int32 = 120_000

    private func upgrade() throws {
        try database.transaction {
            if try userVersion() < Self.schemaVersion {
                try createOrUpgradeSchema()
                try database.execute("PRAGMA user_version = \(Self.schemaVersion)")
                // The schema steps already reread every source.
                try setMetaValue("1", for: Self.claudeShapesRereadKey)
                try setMetaValue("1", for: Self.opencodePartsRereadKey)
            } else if try needsClaudeShapesReread() {
                try requestFullReread()
                try setMetaValue("1", for: Self.claudeShapesRereadKey)
                try setMetaValue("1", for: Self.opencodePartsRereadKey)
            }
            if try needsOpencodePartsReread() {
                try requestReread(agent: .opencode)
                try setMetaValue("1", for: Self.opencodePartsRereadKey)
            }
            if try needsHarnessTitlesRepair() {
                try repairHarnessTitles()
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

    /// Newer opencode keeps a turn's tool calls and replies in `session_part`;
    /// indexes read before the parser knew that table hold only the prompts
    /// since the change. The opencode database is read in full once, past its
    /// watermark; ids are stable, so rows already stored are replaced, not doubled.
    /// Renamed once: the second read also picks up the app's "continue" notes (R36).
    static let opencodePartsRereadKey = "reread.opencode-continue-0.9"

    func needsOpencodePartsReread() throws -> Bool {
        try metaValue(Self.opencodePartsRereadKey) == nil
    }

    /// The next scan reads this agent's database past its watermark, once.
    func requestReread(agent: Agent) throws {
        let reread = try database.prepare("INSERT OR IGNORE INTO rereads (agent) VALUES (?)")
        try reread.bind([.text(agent.rawValue)])
        try reread.step()
    }
}
