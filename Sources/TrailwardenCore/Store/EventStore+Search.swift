// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import Foundation

public extension EventStore {
    /// Full-text search over preview, command and tool name. The query is wrapped
    /// as an FTS5 phrase, so user text can never inject FTS syntax.
    func search(_ query: String, limit: Int = 50) throws -> [Event] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        let phrase = "\"\(trimmed.replacingOccurrences(of: "\"", with: "\"\""))\""

        let statement = try database.prepare("""
        SELECT events.id
        FROM events_fts JOIN events ON events.rowid = events_fts.rowid
        WHERE events_fts MATCH ?
        ORDER BY events.ts DESC
        LIMIT ?
        """)
        try statement.bind([.text(phrase), .int(limit)])
        var ids: [String] = []
        while try statement.step() {
            if let id = statement.text(0) {
                ids.append(id)
            }
        }
        return try events(ids: ids)
    }

    func events(ids: [String]) throws -> [Event] {
        guard !ids.isEmpty else { return [] }
        let statement = try database.prepare("""
        SELECT id, ts, agent, session_id, kind, cwd, git_branch, tool, command,
               paths, preview, risk, raw_json, role, diff
        FROM events WHERE id = ?
        """)
        var result: [Event] = []
        for id in ids {
            try statement.bind([.text(id)])
            guard try statement.step() else { continue }
            if let event = Self.event(from: statement) {
                result.append(event)
            }
        }
        return result.sorted { $0.ts > $1.ts }
    }
}
