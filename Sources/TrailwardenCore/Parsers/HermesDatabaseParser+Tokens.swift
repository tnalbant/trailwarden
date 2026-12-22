// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import Foundation
import SQLite3

/// Token counts: per model, or per session where Hermes kept none per model.
extension HermesDatabaseParser {
    struct SessionRow {
        let cwd: String?
        let started: Date
        /// The session's own total, under the last model it used.
        let usage: TokenCount
    }

    struct ModelRow {
        var usage: TokenCount
        var firstSeen: Date?
        var lastSeen: Date
    }

    /// Every session, not only those started since the last pass: a session that
    /// began yesterday and is still running needs its folder for today's messages
    /// and its growing token count. The table is one row per session.
    func readSessions(
        _ handle: OpaquePointer,
        table: SQLiteTableShape) throws -> [String: SessionRow]
    {
        func column(_ name: String) -> String {
            table.column(name)
        }
        var result: [String: SessionRow] = [:]
        try query(
            handle,
            """
            SELECT id, \(column("cwd")), \(column("started_at")), \(column("input_tokens")),
                   \(column("output_tokens")), \(column("cache_read_tokens")),
                   \(column("cache_write_tokens")), \(column("reasoning_tokens")), \(column("model"))
            FROM sessions
            """) { row in
                guard let id = row.text(0) else { return }
                result[id] = SessionRow(
                    cwd: row.text(1),
                    started: Date(timeIntervalSince1970: row.double(2)),
                    usage: TokenCount(
                        model: row.text(8),
                        input: Int(saturating: row.double(3)),
                        output: Int(saturating: row.double(4)),
                        cacheRead: Int(saturating: row.double(5)),
                        cacheWrite: Int(saturating: row.double(6)),
                        reasoning: Int(saturating: row.double(7))))
            }
        return result
    }

    /// One counter per model, or the session's own total when Hermes kept no
    /// count per model for it.
    static func tokenEvents(of id: String, session: SessionRow?, models: [ModelRow]) -> [Event] {
        guard !models.isEmpty else {
            guard let session, !session.usage.isEmpty else { return [] }
            return [tokenEvent(
                session.usage, id: sessionTokensID(id), sessionID: id, at: session.started, cwd: session.cwd)]
        }
        return models.compactMap { row in
            guard let time = row.firstSeen ?? session?.started else { return nil }
            return tokenEvent(
                row.usage,
                id: sessionTokensID(id) + ":" + (row.usage.model ?? ""),
                sessionID: id,
                at: time,
                cwd: session?.cwd)
        }
    }

    static func sessionTokensID(_ id: String) -> String {
        "hermes:\(id):tokens"
    }

    private static func tokenEvent(
        _ usage: TokenCount,
        id: String,
        sessionID: String,
        at time: Date,
        cwd: String?) -> Event
    {
        Event(
            id: id,
            ts: time,
            agent: .hermes,
            sessionId: sessionID,
            kind: .tokenUsage,
            cwd: cwd,
            preview: usage.preview,
            usage: usage)
    }

    /// Per session, one row for each model it used, its tasks and providers added up.
    func modelUsage(
        _ handle: OpaquePointer,
        table: SQLiteTableShape) throws -> [String: [ModelRow]]
    {
        func sum(_ name: String) -> String {
            "SUM(\(table.column(name, or: "0")))"
        }
        var result: [String: [ModelRow]] = [:]
        try query(
            handle,
            """
            SELECT session_id, model, \(sum("input_tokens")), \(sum("output_tokens")),
                   \(sum("cache_read_tokens")), \(sum("cache_write_tokens")), \(sum("reasoning_tokens")),
                   MIN(\(table.column("first_seen"))), MAX(\(table.column("last_seen")))
            FROM session_model_usage GROUP BY session_id, model ORDER BY session_id, model
            """) { row in
                guard let id = row.text(0) else { return }
                let usage = TokenCount(
                    model: row.text(1).flatMap { $0.isEmpty ? nil : $0 },
                    input: Int(saturating: row.double(2)),
                    output: Int(saturating: row.double(3)),
                    cacheRead: Int(saturating: row.double(4)),
                    cacheWrite: Int(saturating: row.double(5)),
                    reasoning: Int(saturating: row.double(6)))
                guard !usage.isEmpty else { return }
                result[id, default: []].append(ModelRow(
                    usage: usage,
                    firstSeen: row.double(7) > 0 ? Date(timeIntervalSince1970: row.double(7)) : nil,
                    lastSeen: Date(timeIntervalSince1970: row.double(8))))
            }
        return result
    }
}
