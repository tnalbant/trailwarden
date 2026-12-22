// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import Foundation
import SQLite3

/// A source that is a database, not a folder of transcript files.
public struct DatabaseSource: Sendable {
    public let database: URL
    public let parser: any DatabaseAgentParser

    public var agent: Agent {
        parser.agent
    }

    public init(database: URL, parser: any DatabaseAgentParser) {
        self.database = database
        self.parser = parser
    }
}

/// Parsers for agents that keep their history in SQLite.
public protocol DatabaseAgentParser: Sendable {
    var agent: Agent { get }
    func parse(database: URL, since: Date?) throws -> ParseResult
}

/// Hermes Agent writes every turn into `~/.hermes/state.db`:
///
/// - `sessions(id, cwd, model, started_at, input_tokens, output_tokens, …)`
/// - `messages(session_id, role, content, tool_name, tool_calls, timestamp, …)`
/// - `session_model_usage(session_id, model, task, input_tokens, …, first_seen, last_seen)`
///
/// User turns become `.message` events, assistant tool calls become `.toolCall`
/// events with their arguments, and each session contributes one `.tokenUsage`
/// counter per model it used. The counter in `sessions` names the last model only
/// and leaves the background tasks out; it counts for a session without rows of
/// its own in `session_model_usage`. Hermes keeps running totals, no count per
/// message, so a session of several days is counted on its first. Tool results are
/// not stored: they are the bulk of the file and the least useful part of an
/// audit trail.
public struct HermesDatabaseParser: DatabaseAgentParser {
    public init() {}

    public var agent: Agent {
        .hermes
    }

    public static var defaultURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".hermes/state.db")
    }

    private static let previewLimit = 500
    private static let commandKeys = ["command", "cmd", "shell_command"]
    private static let pathKeys = ["path", "file_path", "absolute_path", "target_file", "directory"]

    public func parse(database url: URL, since: Date?) throws -> ParseResult {
        guard FileManager.default.fileExists(atPath: url.path) else {
            return ParseResult(events: [], skippedLines: 0)
        }

        // Read-only snapshot; Hermes keeps writing (WAL) while it runs.
        let handle = try SQLiteSnapshot.open(url)
        defer { sqlite3_close(handle) }

        var events: [Event] = []

        let cutoff = since ?? .distantPast

        // Hermes changes its schema between releases. Every column but the ids
        // may be missing and reads as NULL (0, no model, no folder); a table
        // without the ids is left out, so sessions alone still give token
        // counts and messages alone still give the calls.
        let sessionTable = try SQLiteTableShape(handle, table: "sessions")
        let messageTable = try SQLiteTableShape(handle, table: "messages")
        let modelTable = try SQLiteTableShape(handle, table: "session_model_usage")
        let readsSessions = sessionTable.has(["id"])
        let readsMessages = messageTable.has(["id", "session_id", "role", "timestamp"])
        let tables = [(sessionTable, readsSessions), (messageTable, readsMessages)]
        guard try SQLiteTableShape.anythingToRead(tables, in: url) else {
            return ParseResult(events: [], skippedLines: 0)
        }
        let sessions = readsSessions ? try readSessions(handle, table: sessionTable) : [:]
        let models = modelTable.has(["session_id", "model"])
            ? try modelUsage(handle, table: modelTable) : [:]
        // A background task counts after the last message was written.
        var activeSessions = Set(models.filter { $0.value.contains { $0.lastSeen >= cutoff } }.keys)
        var collector = TitleCollector()

        func message(_ name: String) -> String {
            messageTable.column(name)
        }
        // `active = 0` marks a message Hermes rewound; without the column every
        // message counts.
        let active = messageTable.columns.contains("active") ? "active = 1" : "1"
        if readsMessages {
            try query(
                handle,
                """
                SELECT id, session_id, role, \(message("content")), \(message("tool_name")),
                       \(message("tool_calls")), timestamp FROM messages
                WHERE timestamp >= ? AND \(active) AND role IN ('user', 'assistant')
                ORDER BY timestamp
                """,
                since: cutoff)
            { row in
                guard let sessionId = row.text(1), let role = row.text(2) else { return }
                activeSessions.insert(sessionId)
                let messageId = Int(saturating: row.double(0))
                let ts = Date(timeIntervalSince1970: row.double(6))
                let cwd = sessions[sessionId]?.cwd
                let content = row.text(3)

                if role == "user" {
                    guard let content, !content.isEmpty else { return }
                    collector.firstMessage(content, session: sessionId)
                    events.append(Event(
                        id: "hermes:\(sessionId):\(messageId):u",
                        ts: ts,
                        agent: .hermes,
                        sessionId: sessionId,
                        kind: .message,
                        cwd: cwd,
                        preview: Self.trim(content),
                        risk: [],
                        rawJSON: nil,
                        role: .user))
                    return
                }

                guard let calls = row.text(5), let parsed = Self.toolCalls(from: calls) else { return }
                for (index, call) in parsed.enumerated() {
                    guard let event = Self.event(
                        call: call,
                        id: "hermes:\(sessionId):\(messageId):\(index)",
                        ts: ts,
                        sessionId: sessionId,
                        cwd: cwd)
                    else {
                        // A call with no command and no path (a todo update, a memory
                        // write) is simply not an audit event — not a parse failure.
                        continue
                    }
                    events.append(event)
                }
            }
        }

        // Many Hermes sessions record no cwd. Fall back to the folder of the
        // first file the session touched, so those sessions still group under a
        // project instead of a bare "~".
        var projectBySession: [String: String] = [:]
        for event in events {
            guard projectBySession[event.sessionId] == nil, event.cwd == nil,
                  let path = event.paths.first, path.hasPrefix("/") else { continue }
            projectBySession[event.sessionId] = URL(fileURLWithPath: path).deletingLastPathComponent().path
        }
        // Token counters for sessions that started since the last pass or wrote
        // something in it; the others have not changed.
        let changed = Set(sessions.keys).union(models.keys).filter { id in
            (sessions[id]?.started ?? .distantPast) >= cutoff || activeSessions.contains(id)
        }.sorted()
        let tokenEvents = changed.flatMap { id in
            Self.tokenEvents(of: id, session: sessions[id], models: models[id] ?? [])
        }
        let resolved = (events + tokenEvents).map { event -> Event in
            guard event.cwd == nil, let cwd = projectBySession[event.sessionId] else { return event }
            return event.withCwd(cwd)
        }

        return ParseResult(
            events: resolved,
            skippedLines: 0,
            titles: collector.titles,
            superseded: changed.filter { models[$0] != nil }.map(Self.sessionTokensID))
    }

    // MARK: - Helpers

    private static func event(
        call: [String: Any],
        id: String,
        ts: Date,
        sessionId: String,
        cwd: String?) -> Event?
    {
        // Two shapes in the wild: {"name": …, "arguments": …} and the OpenAI
        // wrapper {"type":"function","function":{"name":…,"arguments":…}}.
        let function = call["function"] as? [String: Any]
        guard let name = (call["name"] as? String) ?? (function?["name"] as? String) else { return nil }
        let rawArguments = call["arguments"] ?? function?["arguments"]
        let arguments = (rawArguments as? String).flatMap { $0.data(using: .utf8) }
            .flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
            ?? rawArguments as? [String: Any]
            ?? [:]

        let command = commandKeys.compactMap { arguments[$0] as? String }.first
        let paths = pathKeys.compactMap { arguments[$0] as? String }
        guard command != nil || !paths.isEmpty else { return nil }

        return Event(
            id: id,
            ts: ts,
            agent: .hermes,
            sessionId: sessionId,
            kind: .toolCall,
            cwd: cwd,
            tool: name,
            command: command,
            paths: paths,
            preview: command ?? paths.first,
            risk: [],
            rawJSON: nil)
    }

    private static func toolCalls(from text: String) -> [[String: Any]]? {
        guard let data = text.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) else { return nil }
        if let array = object as? [[String: Any]] {
            return array
        }
        if let wrapper = object as? [String: Any],
           let array = wrapper["tool_calls"] as? [[String: Any]]
        {
            return array
        }
        return nil
    }

    private static func trim(_ text: String) -> String {
        let flat = text.replacingOccurrences(of: "\n", with: " ")
        return flat.count > previewLimit ? String(flat.prefix(previewLimit)) + "…" : flat
    }

    func query(
        _ handle: OpaquePointer,
        _ sql: String,
        since: Date? = nil,
        row: (Row) -> Void) throws
    {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
            throw TranscriptError.unreadable(sqlite3_errmsg(handle).map { String(cString: $0) } ?? "sql")
        }
        defer { sqlite3_finalize(statement) }
        if sql.contains("?") {
            sqlite3_bind_double(statement, 1, (since ?? .distantPast).timeIntervalSince1970)
        }
        var status = sqlite3_step(statement)
        while status == SQLITE_ROW {
            row(Row(statement: statement))
            status = sqlite3_step(statement)
        }
        // A busy or locked database ends the loop too; storing half a result as
        // if it were whole would hide the rest until the next change.
        guard status == SQLITE_DONE else {
            throw TranscriptError.unreadable(sqlite3_errmsg(handle).map { String(cString: $0) } ?? "step")
        }
    }

    struct Row {
        let statement: OpaquePointer

        func text(_ index: Int32) -> String? {
            guard sqlite3_column_type(statement, index) != SQLITE_NULL,
                  let cString = sqlite3_column_text(statement, index) else { return nil }
            return String(cString: cString)
        }

        func double(_ index: Int32) -> Double {
            sqlite3_column_double(statement, index)
        }
    }
}
