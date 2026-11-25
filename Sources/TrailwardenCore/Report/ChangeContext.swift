// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import Foundation

/// The "why" behind an edit: the request that led to it and what the agent said
/// it would do. Both come from the same session, before the edit.
public struct ChangeContext: Sendable, Equatable {
    /// Longest text shown for either part.
    public static let displayLimit = 600

    /// The last user message before the edit.
    public let prompt: String?
    /// The last assistant message between that prompt and the edit.
    public let explanation: String?

    public init(prompt: String?, explanation: String?) {
        self.prompt = prompt
        self.explanation = explanation
    }

    public static func load(for event: Event, in store: EventStore) throws -> ChangeContext {
        let until = event.ts.timeIntervalSince1970
        guard let prompt = try lastMessage(
            role: .user, session: event.sessionId, from: nil, until: until, in: store)
        else { return ChangeContext(prompt: nil, explanation: nil) }
        let explanation = try lastMessage(
            role: .assistant, session: event.sessionId, from: prompt.ts, until: until, in: store)
        return ChangeContext(prompt: capped(prompt.text), explanation: explanation.map { capped($0.text) })
    }

    private static func lastMessage(
        role: MessageRole,
        session: String,
        from: Double?,
        until: Double,
        in store: EventStore) throws -> (text: String, ts: Double)?
    {
        var sql = """
        SELECT preview, ts FROM events
        WHERE session_id = ? AND kind = 'message' AND role = ?
          AND preview IS NOT NULL AND TRIM(preview) != '' AND ts <= ?
        """
        var values: [SQLValue] = [.text(session), .text(role.rawValue), .double(until)]
        if let from {
            sql += " AND ts >= ?"
            values.append(.double(from))
        }
        sql += " ORDER BY ts DESC, id DESC LIMIT 1"
        let statement = try store.prepareRowStatement(sql)
        try statement.bind(values)
        guard try statement.step(), let text = statement.text(0) else { return nil }
        return (text, statement.double(1) ?? 0)
    }

    static func capped(_ text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count > displayLimit else { return trimmed }
        return String(trimmed.prefix(displayLimit - 1)) + "…"
    }
}

/// One file a session changed.
public struct ChangedFile: Sendable, Identifiable {
    public let id: String
    public let displayPath: DisplayPath
    public let edits: Int
    public let lastEventID: String
}

public extension ChangeContext {
    /// Files the session edited or wrote, newest change first.
    static func changedFiles(sessionID: String, in store: EventStore) throws -> [ChangedFile] {
        let statement = try store.prepareRowStatement("""
        SELECT \(EventStore.eventColumnsWithoutRaw) FROM events
        WHERE session_id = ? AND kind IN ('tool_call', 'file_change') AND paths != '[]'
        ORDER BY ts DESC, id ASC
        """)
        try statement.bind([.text(sessionID)])
        var order: [String] = []
        var counts: [String: Int] = [:]
        var last: [String: Event] = [:]
        while try statement.step() {
            guard let event = EventStore.event(from: statement), isEdit(event) else { continue }
            for path in event.paths where !path.isEmpty {
                if last[path] == nil {
                    order.append(path)
                    last[path] = event
                }
                counts[path, default: 0] += 1
            }
        }
        return order.compactMap { path in
            guard let event = last[path] else { return nil }
            return ChangedFile(
                id: path,
                displayPath: EventPresentation.displayPath(path, cwd: event.cwd),
                edits: counts[path] ?? 0,
                lastEventID: event.id)
        }
    }

    /// An edit, write or file change: the events that carry a diff and a "why".
    static func isEdit(_ event: Event) -> Bool {
        if event.kind == .fileChange {
            return true
        }
        let verb = EventPresentation.verb(for: event)
        return verb == .edited || verb == .wrote
    }
}
