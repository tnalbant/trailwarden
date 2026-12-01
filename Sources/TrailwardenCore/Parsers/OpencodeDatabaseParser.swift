// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import Foundation
import SQLite3

/// opencode keeps its history in `~/.local/share/opencode/opencode.db`:
///
/// - `session_v2(id, directory, title, time_created, tokens_input, tokens_output, …)`
/// - `session_message(id, session_id, type, seq, time_created, time_updated, data)`
/// - `session_part(message_id, session_id, ordinal, type, time_created, time_updated, data)`
///
/// `data` is JSON. A `user` message carries `text`. In older releases an
/// `assistant` message carried `content`, a list of parts — `text`,
/// `reasoning`, and `tool` parts with `name` and `state.input`
/// (`command`/`workdir` for the shell, `path` or `file_path` for reads and
/// edits). In newer ones `content` is empty and each part is a `session_part` row
/// whose `data` is the same JSON; both are read, so history from before and
/// after the change is kept. Times are milliseconds since 1970.
///
/// Only the tables needed for the audit trail are read; `credential`, `account`
/// and the rest are never touched.
public struct OpencodeDatabaseParser: DatabaseAgentParser {
    public init() {}

    public var agent: Agent {
        .opencode
    }

    /// `$XDG_DATA_HOME/opencode/opencode.db`, else `~/.local/share/opencode/opencode.db`.
    public static var defaultURL: URL {
        let base = ProcessInfo.processInfo.environment["XDG_DATA_HOME"]
            .map { URL(fileURLWithPath: $0, isDirectory: true) }
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(
                ".local/share",
                isDirectory: true)
        return base.appendingPathComponent("opencode/opencode.db")
    }

    /// An assistant message is written once and then updated while its tools
    /// run, so a pass re-reads a window before the newest stored event. Event ids
    /// are stable, so re-reading replaces rows instead of adding them.
    static let rereadWindow: TimeInterval = 6 * 3600
    private static let previewLimit = 500

    /// How many of the latest turns that ended by calling tools are checked
    /// for a call the parser could read, and how many unread ones make a gap.
    /// An interrupted turn can end on `tool-calls` with nothing recorded (196
    /// of 12 072 in a real history, 1.6 %); a format the parser does not know
    /// leaves every turn unread.
    static let recentTurns = 20
    private static let unreadForAGap = 3

    public func parse(database url: URL, since: Date?) throws -> ParseResult {
        guard FileManager.default.fileExists(atPath: url.path) else {
            return ParseResult(events: [], skippedLines: 0)
        }
        // Read-only snapshot; opencode keeps writing (WAL) while it runs.
        let handle = try SQLiteSnapshot.open(url)
        defer { sqlite3_close(handle) }

        let cutoffMillis = since.map { ($0.timeIntervalSince1970 - Self.rereadWindow) * 1000 } ?? 0
        var sessions: [String: String] = [:]
        var events: [Event] = []
        var skipped = 0
        var collector = TitleCollector()
        // Assistant turns that say they ended by calling tools, oldest first,
        // and the turns a call was read for.
        var toolTurns: [String] = []
        var turnsWithCalls = Set<String>()

        // Opencode's columns came in over several releases and its tables were
        // renamed once already (`session_v2`). A column the parser can do
        // without reads as NULL (0, no folder); a table without the ids is left
        // out, so sessions alone still give token counts and messages alone
        // still give the calls.
        let sessionTable = try SQLiteTableShape(handle, table: "session_v2")
        let messageTable = try SQLiteTableShape(handle, table: "session_message")
        let readsSessions = sessionTable.has(["id"])
        let readsMessages = messageTable.has(["id", "session_id", "type", "time_created", "data"])
        let partTable = try SQLiteTableShape(handle, table: "session_part")
        let readsParts = partTable.has([
            "message_id",
            "session_id",
            "ordinal",
            "type",
            "time_created",
            "data"
        ])
        let tables = [(sessionTable, readsSessions), (messageTable, readsMessages), (partTable, readsParts)]
        guard try SQLiteTableShape.anythingToRead(tables, in: url) else {
            return ParseResult(events: [], skippedLines: 0)
        }
        func column(_ name: String, or fallback: String = "NULL") -> String {
            sessionTable.column(name, or: fallback)
        }
        // A session with no update time is refreshed by its start time.
        let updated = column("time_updated", or: column("time_created"))
        if readsSessions {
            try Self.query(
                handle,
                """
                SELECT id, \(column("directory")), \(column("time_created")), \(column("tokens_input")),
                       \(column("tokens_output")), \(column("tokens_cache_read")), \(updated),
                       \(column("tokens_cache_write")), \(column("tokens_reasoning")), \(column("model"))
                FROM session_v2
                """) { row in
                    guard let id = row.text(0) else { return }
                    let directory = row.text(1)
                    sessions[id] = directory
                    let created = Date(timeIntervalSince1970: row.double(2) / 1000)
                    // Opencode keeps reasoning apart from output and bills it as output.
                    let reasoning = Int(saturating: row.double(8))
                    let usage = TokenCount(
                        model: Self.modelName(row.text(9)),
                        input: Int(saturating: row.double(3)),
                        output: Int(saturating: row.double(4)) + reasoning,
                        cacheRead: Int(saturating: row.double(5)),
                        cacheWrite: Int(saturating: row.double(7)),
                        reasoning: reasoning)
                    // A long session keeps adding tokens: refresh it while it is still updated.
                    guard row.double(6) >= cutoffMillis, !usage.isEmpty else { return }
                    events.append(Event(
                        id: "opencode:\(id):tokens",
                        ts: created,
                        agent: .opencode,
                        sessionId: id,
                        kind: .tokenUsage,
                        cwd: directory,
                        preview: usage.preview,
                        usage: usage))
                }
        }

        // `seq` orders messages written in the same millisecond.
        let order = messageTable.columns.contains("seq") ? "time_created, seq" : "time_created"
        if readsMessages {
            try Self.query(
                handle,
                """
                SELECT id, session_id, type, time_created, data FROM session_message
                WHERE time_created >= ? AND type IN ('user', 'assistant', 'synthetic')
                ORDER BY \(order)
                """,
                bind: cutoffMillis)
            { row in
                guard let messageID = row.text(0), let sessionID = row.text(1), let type = row.text(2),
                      let json = row.text(4)
                else { return }
                guard let data = json.data(using: .utf8),
                      let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
                else {
                    skipped += 1
                    return
                }
                let ts = Date(timeIntervalSince1970: row.double(3) / 1000)
                if type == "synthetic" {
                    // Only the app's "continue" notes; background results and
                    // subagent reports are the agent's own work, read as parts.
                    if let note = try? Self.continueEvent(
                        handle, messageID: messageID, sessionID: sessionID, at: row.double(3),
                        cwd: sessions[sessionID], data: object, readsParts: readsParts)
                    {
                        events.append(note)
                    }
                    return
                }
                if type == "user" {
                    collector.firstMessage(object["text"] as? String, session: sessionID)
                }
                if type == "assistant", object["finish"] as? String == "tool-calls" {
                    toolTurns.append(messageID)
                }
                let read = Self.events(
                    messageID: messageID,
                    sessionID: sessionID,
                    type: type,
                    ts: ts,
                    cwd: sessions[sessionID],
                    data: object)
                if read.contains(where: { $0.kind == .toolCall }) {
                    turnsWithCalls.insert(messageID)
                }
                events.append(contentsOf: read)
            }
        }

        if readsParts {
            try Self.readParts(
                handle,
                updated: partTable.column("time_updated", or: "time_created"),
                since: cutoffMillis,
                cwds: sessions,
                into: &events,
                skipped: &skipped,
                turnsWithCalls: &turnsWithCalls)
        }
        return ParseResult(
            events: events,
            skippedLines: skipped,
            titles: collector.titles,
            gaps: Self.coverageGap(turns: toolTurns, withCalls: turnsWithCalls).map { [$0] } ?? [])
    }

    /// A part is updated while its tool runs, and a turn resumed long after its
    /// message was written adds parts with new times: the window follows the
    /// part's own update time, never its message's.
    private static func readParts(
        _ handle: OpaquePointer,
        updated: String,
        since cutoffMillis: Double,
        cwds: [String: String],
        into events: inout [Event],
        skipped: inout Int,
        turnsWithCalls: inout Set<String>) throws
    {
        try query(
            handle,
            """
            SELECT message_id, session_id, ordinal, time_created, data FROM session_part
            WHERE \(updated) >= ? AND type IN ('text', 'tool')
            ORDER BY time_created, message_id, ordinal
            """,
            bind: cutoffMillis)
        { row in
            guard let messageID = row.text(0), let sessionID = row.text(1), let json = row.text(4)
            else { return }
            guard let data = json.data(using: .utf8),
                  let part = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
            else {
                skipped += 1
                return
            }
            guard let event = event(
                part: part,
                index: Int(row.double(2)),
                messageID: messageID,
                sessionID: sessionID,
                at: Date(timeIntervalSince1970: row.double(3) / 1000),
                cwd: cwds[sessionID])
            else { return }
            if event.kind == .toolCall {
                turnsWithCalls.insert(messageID)
            }
            events.append(event)
        }
    }

    /// The app's "continue" note as a `.harness` message, marked by how long
    /// the reader had been away and whether the agent's last question before
    /// it was dismissed (`AutoContinue`).
    private static func continueEvent(
        _ handle: OpaquePointer,
        messageID: String,
        sessionID: String,
        at millis: Double,
        cwd: String?,
        data: [String: Any],
        readsParts: Bool) throws -> Event?
    {
        guard let text = data["text"] as? String, AutoContinue.isContinueText(text) else { return nil }
        var lastUser: Double?
        try query(
            handle,
            """
            SELECT max(time_created) FROM session_message
            WHERE session_id = ? AND type = 'user' AND time_created < ?
            """,
            binds: [.text(sessionID), .double(millis)])
        { row in
            lastUser = row.text(0) == nil ? nil : row.double(0)
        }
        var dismissed = false
        if readsParts {
            // The agent's last question since the reader last wrote.
            try query(
                handle,
                """
                SELECT data FROM session_part
                WHERE session_id = ? AND type = 'tool' AND time_created > ? AND time_created < ?
                  AND data LIKE '%"question"%'
                ORDER BY time_created DESC
                """,
                binds: [.text(sessionID), .double(lastUser ?? 0), .double(millis)])
            { row in
                guard !dismissed, let json = row.text(0)?.data(using: .utf8),
                      let part = try? JSONSerialization.jsonObject(with: json) as? [String: Any],
                      part["name"] as? String == "question"
                else { return }
                dismissed = Self.wasDismissed(part)
            }
        }
        let mark = AutoContinue.mark(gap: lastUser.map { (millis - $0) / 1000 }, dismissed: dismissed)
        return Event(
            id: "opencode:\(messageID):0",
            ts: Date(timeIntervalSince1970: millis / 1000),
            agent: .opencode,
            sessionId: sessionID,
            kind: .message,
            cwd: cwd,
            tool: mark.rawValue,
            preview: String(text.prefix(previewLimit)),
            role: .harness)
    }

    /// A question tool part the reader closed without answering, or declined.
    static func wasDismissed(_ part: [String: Any]) -> Bool {
        let state = part["state"] as? [String: Any] ?? [:]
        guard state["status"] as? String == "error" else { return false }
        let error = state["error"]
        let message = (error as? [String: Any])?["message"] as? String ?? error as? String ?? ""
        return message.localizedCaseInsensitiveContains("dismissed")
            || message.localizedCaseInsensitiveContains("rejected")
    }

    /// A gap when most of the latest turns that called tools show no call.
    /// Only the latest count: a long readable history must not hide that the
    /// newest turns are unreadable.
    static func coverageGap(turns: [String], withCalls: Set<String>) -> CoverageGap? {
        let recent = turns.suffix(recentTurns)
        let unread = recent.filter { !withCalls.contains($0) }.count
        guard unread >= unreadForAGap, unread * 2 > recent.count else { return nil }
        return CoverageGap(agent: .opencode, unread: unread, expected: recent.count)
    }

    // MARK: - Mapping

    static func events(
        messageID: String,
        sessionID: String,
        type: String,
        ts: Date,
        cwd: String?,
        data: [String: Any]) -> [Event]
    {
        if type == "user" {
            guard let text = data["text"] as? String, !text.isEmpty else { return [] }
            return [Event(
                id: "opencode:\(messageID):0",
                ts: ts,
                agent: .opencode,
                sessionId: sessionID,
                kind: .message,
                cwd: cwd,
                preview: String(text.prefix(previewLimit)),
                role: .user)]
        }

        // Newer opencode leaves this empty and keeps the parts in `session_part`.
        let parts = data["content"] as? [[String: Any]] ?? []
        return parts.enumerated().compactMap { index, part in
            let partTime = (part["time"] as? [String: Any])?["start"] as? Double
            return event(
                part: part,
                index: index,
                messageID: messageID,
                sessionID: sessionID,
                at: partTime.map { Date(timeIntervalSince1970: $0 / 1000) } ?? ts,
                cwd: cwd)
        }
    }

    /// One part of an assistant turn, inline in `content` or a `session_part`
    /// row. The id is the part's place in its message, so the same part read
    /// either way is the same event.
    static func event(
        part: [String: Any],
        index: Int,
        messageID: String,
        sessionID: String,
        at time: Date,
        cwd: String?) -> Event?
    {
        func make(
            _ kind: EventKind,
            tool: String? = nil,
            command: String? = nil,
            paths: [String] = [],
            preview: String?,
            role: MessageRole? = nil,
            diff: String? = nil) -> Event
        {
            Event(
                id: "opencode:\(messageID):\(index)",
                ts: time,
                agent: .opencode,
                sessionId: sessionID,
                kind: kind,
                cwd: cwd,
                tool: tool,
                command: command,
                paths: paths,
                preview: preview.map { String($0.prefix(previewLimit)) },
                role: role,
                diff: diff)
        }

        switch part["type"] as? String {
        case "text":
            guard let text = part["text"] as? String, !text.isEmpty else { return nil }
            return make(.message, preview: text, role: .assistant)
        case "tool":
            guard let name = part["name"] as? String else { return nil }
            let input = (part["state"] as? [String: Any])?["input"] as? [String: Any] ?? [:]
            let call = toolCall(name: name, input: input)
            return make(
                .toolCall, tool: name, command: call.command, paths: call.paths,
                preview: call.preview,
                diff: ["edit", "write"].contains(name)
                    ? EditDiff.fromToolInput(input, path: call.paths.first) : nil)
        default:
            return nil
        }
    }

    /// What a tool call did, in the event's terms. Only the shell gets a
    /// `command`: a grep pattern or a web query is not something that ran, and
    /// rules written for shell commands must not read it as one.
    static func toolCall(
        name: String,
        input: [String: Any]) -> (command: String?, paths: [String], preview: String?)
    {
        let path = (input["file_path"] as? String) ?? (input["path"] as? String)
        switch name {
        case "shell", "bash":
            let command = input["command"] as? String
            return (command, [], command)
        case "read", "write", "edit":
            return (nil, path.map { [$0] } ?? [], path)
        case "grep", "glob":
            let pattern = input["pattern"] as? String ?? ""
            return (
                nil,
                path.map { [$0] } ?? [],
                [name, pattern, path ?? ""].filter { !$0.isEmpty }
                    .joined(separator: " "))
        case "webfetch":
            return (nil, [], input["url"] as? String)
        case "websearch":
            return (nil, [], input["query"] as? String)
        case "execute":
            let code = input["code"] as? String
            return (nil, [], code)
        case "subagent":
            return (nil, [], (input["description"] as? String) ?? (input["prompt"] as? String))
        default:
            return (nil, path.map { [$0] } ?? [], path ?? input["description"] as? String)
        }
    }

    // MARK: - SQLite

    /// The model column is JSON (`{"id": …, "providerID": …}`) in current
    /// releases and a plain id in older ones.
    static func modelName(_ value: String?) -> String? {
        guard let value, !value.isEmpty else { return nil }
        if let data = value.data(using: .utf8),
           let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        {
            return object["id"] as? String ?? object["modelID"] as? String
        }
        return value
    }

    private static func query(
        _ handle: OpaquePointer,
        _ sql: String,
        bind value: Double? = nil,
        row: (Row) -> Void) throws
    {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
            throw TranscriptError.unreadable(sqlite3_errmsg(handle).map { String(cString: $0) } ?? "sql")
        }
        defer { sqlite3_finalize(statement) }
        if let value {
            sqlite3_bind_double(statement, 1, value)
        }
        var status = sqlite3_step(statement)
        while status == SQLITE_ROW {
            row(Row(statement: statement))
            status = sqlite3_step(statement)
        }
        // A busy database also ends the loop; half a result is not a result.
        guard status == SQLITE_DONE else {
            throw TranscriptError.unreadable(sqlite3_errmsg(handle).map { String(cString: $0) } ?? "step")
        }
    }

    private enum Bind {
        case text(String)
        case double(Double)
    }

    private static func query(
        _ handle: OpaquePointer,
        _ sql: String,
        binds: [Bind],
        row: (Row) -> Void) throws
    {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
            throw TranscriptError.unreadable(sqlite3_errmsg(handle).map { String(cString: $0) } ?? "sql")
        }
        defer { sqlite3_finalize(statement) }
        let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        for (offset, value) in binds.enumerated() {
            let index = Int32(offset + 1)
            switch value {
            case let .text(text): sqlite3_bind_text(statement, index, text, -1, transient)
            case let .double(number): sqlite3_bind_double(statement, index, number)
            }
        }
        while sqlite3_step(statement) == SQLITE_ROW {
            row(Row(statement: statement))
        }
    }

    private struct Row {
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
