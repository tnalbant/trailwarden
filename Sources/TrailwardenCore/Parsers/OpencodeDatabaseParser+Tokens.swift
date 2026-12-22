// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import Foundation
import SQLite3

/// Token counts: per message, or per session where the messages carry none.
extension OpencodeDatabaseParser {
    /// Every session's folder, and the token total of those updated since
    /// `cutoffMillis`: a long session keeps adding tokens.
    static func readSessions(
        _ handle: OpaquePointer,
        table: SQLiteTableShape,
        since cutoffMillis: Double) throws -> (folders: [String: String], totals: [String: Event])
    {
        func column(_ name: String, or fallback: String = "NULL") -> String {
            table.column(name, or: fallback)
        }
        // A session with no update time is refreshed by its start time.
        let updated = column("time_updated", or: column("time_created"))
        var folders: [String: String] = [:]
        var totals: [String: Event] = [:]
        try query(
            handle,
            """
            SELECT id, \(column("directory")), \(column("time_created")), \(column("tokens_input")),
                   \(column("tokens_output")), \(column("tokens_cache_read")), \(updated),
                   \(column("tokens_cache_write")), \(column("tokens_reasoning")), \(column("model"))
            FROM session_v2
            """) { row in
                guard let id = row.text(0) else { return }
                let directory = row.text(1)
                folders[id] = directory
                let created = Date(timeIntervalSince1970: row.double(2) / 1000)
                // Opencode keeps reasoning apart from output and bills it as output.
                let reasoning = Int(saturating: row.double(8))
                let usage = TokenCount(
                    model: modelName(row.text(9)),
                    input: Int(saturating: row.double(3)),
                    output: Int(saturating: row.double(4)).saturatingAdd(reasoning),
                    cacheRead: Int(saturating: row.double(5)),
                    cacheWrite: Int(saturating: row.double(7)),
                    reasoning: reasoning)
                guard row.double(6) >= cutoffMillis, !usage.isEmpty else { return }
                totals[id] = tokenEvent(usage, of: id, sessionID: id, at: created, cwd: directory)
            }
        return (folders, totals)
    }

    static func tokenEventID(_ id: String) -> String {
        "opencode:\(id):tokens"
    }

    /// The token count of a message, or of a whole session: `id` is either's.
    static func tokenEvent(
        _ usage: TokenCount,
        of id: String,
        sessionID: String,
        at time: Date,
        cwd: String?) -> Event
    {
        Event(
            id: tokenEventID(id),
            ts: time,
            agent: .opencode,
            sessionId: sessionID,
            kind: .tokenUsage,
            cwd: cwd,
            preview: usage.preview,
            usage: usage)
    }

    /// `"tokens": {"input", "output", "reasoning", "cache": {"read", "write"}}` of a
    /// message; `nil` when it carries none or they are all zero.
    static func usage(of message: [String: Any]) -> TokenCount? {
        guard let tokens = message["tokens"] as? [String: Any] else { return nil }
        let cache = tokens["cache"] as? [String: Any] ?? [:]
        func count(_ value: Any?) -> Int {
            Int(saturating: (value as? NSNumber)?.doubleValue ?? 0)
        }
        // Opencode keeps reasoning apart from output and bills it as output.
        let reasoning = count(tokens["reasoning"])
        let usage = TokenCount(
            model: (message["model"] as? [String: Any])?["id"] as? String,
            input: count(tokens["input"]),
            output: count(tokens["output"]).saturatingAdd(reasoning),
            cacheRead: count(cache["read"]),
            cacheWrite: count(cache["write"]),
            reasoning: reasoning)
        return usage.isEmpty ? nil : usage
    }

    /// Whether any message of the session carries its own token count, also one
    /// from before the window this pass reads.
    static func countsPerMessage(_ handle: OpaquePointer, session: String) throws -> Bool {
        var found = false
        try query(
            handle,
            """
            SELECT data FROM session_message
            WHERE session_id = ? AND type IN ('assistant', 'compaction') AND data LIKE '%"tokens":%'
            """,
            binds: [.text(session)])
        { row in
            guard !found, let data = row.text(0)?.data(using: .utf8),
                  let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
            else { return }
            found = usage(of: object) != nil
        }
        return found
    }
}
