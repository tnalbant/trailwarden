// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import Foundation

/// The token columns on `events`: what a token event read and wrote, split the
/// way providers bill it, and the model it was billed for.
extension EventStore {
    /// Old token rows carry only a preview line, and some will not come back
    /// under the same id (Codex now logs one row per change, Claude Code one
    /// per response). They are dropped and every source is read again: files by
    /// forgetting their signatures, databases by ignoring their watermark once.
    func forgetOldTokenEvents() throws {
        try requestFullReread()
        let sessions = try database.prepare(
            "SELECT DISTINCT session_id FROM events WHERE kind = 'token_usage'")
        var ids: [String] = []
        while try sessions.step() {
            if let id = sessions.text(0) {
                ids.append(id)
            }
        }
        try database.execute("DELETE FROM events WHERE kind = 'token_usage'")
        for id in ids {
            try refreshSession(id)
        }
    }

    /// The next scan reads every source in full: files by forgetting their
    /// signatures, databases by ignoring their watermark once. Rows of files
    /// already marked missing stay: there is nothing to reread, and dropping
    /// them would make a deleted source look like it never had a file.
    func requestFullReread() throws {
        // Migrations from before schema 9 get here without the column: every row goes.
        let keepMissing = try columnExists("missing_since", in: "scanned_files")
        try database.execute(
            keepMissing ? "DELETE FROM scanned_files WHERE missing_since IS NULL" :
                "DELETE FROM scanned_files")
        let reread = try database.prepare("INSERT OR IGNORE INTO rereads (agent) VALUES (?)")
        for agent in Agent.allCases {
            try reread.bind([.text(agent.rawValue)])
            try reread.step()
        }
    }

    static let usageColumnNames: [(name: String, type: String)] = [
        ("model", "TEXT"), ("tok_input", "INTEGER"), ("tok_output", "INTEGER"),
        ("tok_cache_read", "INTEGER"), ("tok_cache_write", "INTEGER"), ("tok_reasoning", "INTEGER"),
        ("tok_cache_write_hour", "INTEGER")
    ]

    /// The token columns, in the order `event(from:)` reads them after `raw_json`, `role` and `diff`.
    static let usageColumns = usageColumnNames.map { "events.\($0.name)" }.joined(separator: ", ")

    static func usageValues(_ usage: TokenCount?) -> [SQLValue] {
        guard let usage else { return Array(repeating: .null, count: usageColumnNames.count) }
        return [
            usage.model.map { SQLValue.text($0) } ?? .null,
            .int(usage.input), .int(usage.output), .int(usage.cacheRead), .int(usage.cacheWrite),
            .int(usage.reasoning), .int(usage.cacheWriteHour)
        ]
    }

    /// Called after a database source was read in full.
    public func markReread(agent: Agent) throws {
        let statement = try prepareRowStatement("DELETE FROM rereads WHERE agent = ?")
        try statement.bind([.text(agent.rawValue)])
        try statement.step()
    }

    /// The token columns, when the query selected them and the row has any.
    static func usage(from statement: SQLiteStatement) -> TokenCount? {
        guard statement.columnCount >= 22,
              let input = statement.int(16), let output = statement.int(17) else { return nil }
        return TokenCount(
            model: statement.text(15),
            input: input,
            output: output,
            cacheRead: statement.int(18) ?? 0,
            cacheWrite: statement.int(19) ?? 0,
            // Nil on rows read before schema 12.
            cacheWriteHour: statement.int(21) ?? 0,
            reasoning: statement.int(20) ?? 0)
    }
}
