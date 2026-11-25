// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import Foundation

/// The best match of one session for a search.
public struct SessionHit: Sendable, Identifiable {
    /// The session id.
    public let id: String
    public let title: String?
    public let agent: Agent
    public let cwd: String?
    /// Plain text; `highlights` index into it.
    public let snippet: String
    public let highlights: [Range<String.Index>]
    public let lastActivity: Date
    public let resumeCommand: String?
    /// The event the snippet was taken from.
    public let eventID: String
}

public enum SessionSearch {
    private static let open = "\u{2}"
    private static let close = "\u{3}"

    /// Sessions that match, best match first, one hit each.
    ///
    /// Words are searched as quoted prefix tokens, so nothing typed reaches the
    /// FTS syntax. With no words at all the filters alone choose the sessions
    /// and the newest matching event is the passage. Token counters and session
    /// markers never carry a passage.
    public static func search(
        _ query: SearchQuery,
        in store: EventStore,
        limit: Int = 50) throws -> [SessionHit]
    {
        guard limit > 0 else { return [] }
        var eventQuery = query.eventQuery(limit: limit)
        eventQuery.limit = nil
        eventQuery.excludedKinds = [.tokenUsage, .sessionStart]
        let phrase = eventQuery.ftsPhrase

        var (sql, values) = try store.timelineSQL(
            eventQuery,
            columns: "events.rowid, events.id, events.session_id, events.agent, events.cwd, events.ts")
        sql += phrase == nil
            ? "\nORDER BY events.ts DESC, events.id ASC"
            : "\nORDER BY events_fts.rank, events.ts DESC, events.id ASC"
        let statement = try store.prepareRowStatement(sql)
        try statement.bind(values)

        struct Best {
            let rowid: Int
            let eventID: String
            let sessionID: String
            let agent: Agent
            let cwd: String?
            let ts: Date
        }
        var best: [Best] = []
        var seen = Set<String>()
        while best.count < limit, try statement.step() {
            guard let eventID = statement.text(1), let sessionID = statement.text(2),
                  let agent = statement.text(3).flatMap(Agent.init(rawValue:)),
                  seen.insert(sessionID).inserted
            else { continue }
            best.append(Best(
                rowid: statement.int(0) ?? 0,
                eventID: eventID,
                sessionID: sessionID,
                agent: agent,
                cwd: statement.text(4),
                ts: Date(timeIntervalSince1970: statement.double(5) ?? 0)))
        }

        let summaries = try Dictionary(
            store.sessions().map { ($0.id, $0) },
            uniquingKeysWith: { first, _ in first })
        return try best.map { match in
            let marked = try passage(rowid: match.rowid, phrase: phrase, in: store)
            let (snippet, highlights) = split(marked)
            let summary = summaries[match.sessionID]
            let cwd = summary?.cwd ?? match.cwd
            return SessionHit(
                id: match.sessionID,
                title: summary?.title,
                agent: match.agent,
                cwd: cwd,
                snippet: snippet,
                highlights: highlights,
                lastActivity: summary?.endedAt ?? match.ts,
                resumeCommand: ResumeCommand.command(
                    agent: match.agent,
                    sessionId: match.sessionID,
                    cwd: cwd),
                eventID: match.eventID)
        }
    }

    // MARK: - Passages

    /// The passage with markers around the matched words.
    ///
    /// The index covers preview, command, tool and paths. The paths column holds
    /// the raw JSON array of every path, so a word like `users` matches nearly
    /// every edit; its snippet is only used when no readable column matched, and
    /// then with the JSON punctuation removed. With no match in any column (a
    /// filter-only search) the event's own preview or command is the passage.
    private static func passage(rowid: Int, phrase: String?, in store: EventStore) throws -> String {
        if let phrase {
            let columns = (0 ..< 4)
                .map { "snippet(events_fts, \($0), ?, ?, '…', 12)" }
                .joined(separator: ", ")
            let statement = try store.prepareRowStatement(
                "SELECT \(columns) FROM events_fts WHERE events_fts MATCH ? AND rowid = ?")
            try statement.bind(
                (0 ..< 4).flatMap { _ in [SQLValue.text(open), .text(close)] } + [.text(phrase), .int(rowid)])
            if try statement.step() {
                let snippets = (0 ..< 4).map { statement.text(Int32($0)) ?? "" }
                if let readable = snippets.prefix(3).first(where: { $0.contains(open) }) {
                    return readable
                }
                if snippets[3].contains(open) {
                    return snippets[3]
                        .replacingOccurrences(of: "\\/", with: "/")
                        .filter { $0 != "[" && $0 != "]" && $0 != "\"" }
                }
            }
        }
        let statement = try store.prepareRowStatement(
            "SELECT COALESCE(NULLIF(preview, ''), command, tool, '') FROM events WHERE rowid = ?")
        try statement.bind([.int(rowid)])
        guard try statement.step() else { return "" }
        let text = statement.text(0) ?? ""
        // Raw text may itself contain the marker bytes; they would read as highlights.
        return String(text.prefix(160)).replacingOccurrences(of: open, with: "").replacingOccurrences(
            of: close,
            with: "")
    }

    /// Strips the markers and returns the ranges they enclosed.
    static func split(_ marked: String) -> (String, [Range<String.Index>]) {
        var plain = String.UnicodeScalarView()
        var spans: [Range<Int>] = []
        var start: Int?
        for scalar in marked.unicodeScalars {
            switch String(scalar) {
            case open:
                start = plain.count
            case close:
                if let begin = start, begin < plain.count {
                    spans.append(begin ..< plain.count)
                }
                start = nil
            default:
                plain.append(scalar)
            }
        }
        let text = String(plain)
        let view = text.unicodeScalars
        let ranges = spans.map { span in
            view.index(view.startIndex, offsetBy: span.lowerBound) ..< view.index(
                view.startIndex,
                offsetBy: span.upperBound)
        }
        return (text, ranges)
    }
}
