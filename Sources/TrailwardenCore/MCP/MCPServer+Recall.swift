// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import Foundation

/// The two recall tools: find a past session by what was said or done in it,
/// then read a short account of one. Output is plain text for a model to read;
/// everything in it comes from the index, which stores text already redacted.
extension MCPRouter {
    private static let maxSearchLimit = 50
    private static let maxSummaryFiles = 50

    nonisolated(unsafe) static let recallTools: [[String: Any]] = [
        [
            "name": "search_sessions",
            "description": "Find past sessions by what was said or done in them (\"how did we solve X last week\"). "
                + "One block per session: title, agent, project, last activity, the matching passage "
                +
                "(matches in **bold**) and the command that resumes it. An empty query lists the most recent sessions.",
            "inputSchema": [
                "type": "object",
                "properties": [
                    "query": [
                        "type": "string",
                        "description": "words to find, plus optional agent:, project:, rule: and since: filters "
                            + "(since:7d, since:today, since:2026-11-01)"
                    ],
                    "limit": ["type": "integer", "description": "max sessions, 1-50, default 10"]
                ]
            ]
        ],
        [
            "name": "session_summary",
            "description": "One session in short: agent, project, duration, what the agent did by kind, "
                + "files it changed, findings and how to resume it.",
            "inputSchema": [
                "type": "object",
                "properties": ["session_id": ["type": "string"]],
                "required": ["session_id"]
            ]
        ]
    ]

    func searchSessions(_ arguments: [String: Any], id: Any?) -> String {
        let limit = max(1, min(arguments["limit"] as? Int ?? 10, Self.maxSearchLimit))
        let query = SearchQuery.parse(arguments["query"] as? String ?? "", now: Date(), calendar: .current)
        do {
            let hits = try SessionSearch.search(query, in: store, limit: limit)
            if hits.isEmpty {
                return Self.plainText(id, "No sessions found.")
            }
            return Self.plainText(id, hits.map(Self.block(for:)).joined(separator: "\n\n"))
        } catch {
            return Self.error(id: id, code: -32603, message: "search failed: \(error)")
        }
    }

    func sessionSummary(_ arguments: [String: Any], id: Any?) -> String {
        guard let sessionID = arguments["session_id"] as? String, !sessionID.isEmpty else {
            return Self.error(id: id, code: -32602, message: "session_id is required")
        }
        do {
            guard let session = try store.sessions().first(where: { $0.id == sessionID }) else {
                return Self.error(id: id, code: -32602, message: "no session \(sessionID)")
            }
            var query = EventQuery(sessionIDs: [sessionID])
            query.includeRawJSON = false
            let events = try store.events(matching: query).sorted { $0.ts < $1.ts }
            return try Self.plainText(id, Self.summary(of: session, events: events, store: store))
        } catch {
            return Self.error(id: id, code: -32603, message: "summary failed: \(error)")
        }
    }

    // MARK: - Formatting

    private static func block(for hit: SessionHit) -> String {
        var lines = [hit.title.flatMap { $0.isEmpty ? nil : $0 } ?? "(untitled session)"]
        lines.append("agent: \(hit.agent.rawValue)")
        if let project = projectName(hit.cwd) {
            lines.append("project: \(project)")
        }
        lines.append("last activity: \(iso(hit.lastActivity))")
        lines.append("session: \(hit.id)")
        if !hit.snippet.isEmpty {
            lines.append("passage: \(highlighted(hit))")
        }
        if let resume = hit.resumeCommand {
            lines.append("resume: \(resume)")
        }
        return lines.joined(separator: "\n")
    }

    /// The passage with `**` around each highlight.
    private static func highlighted(_ hit: SessionHit) -> String {
        var text = hit.snippet
        for range in hit.highlights.sorted(by: { $0.lowerBound > $1.lowerBound }) {
            text.insert(contentsOf: "**", at: range.upperBound)
            text.insert(contentsOf: "**", at: range.lowerBound)
        }
        return text.replacingOccurrences(of: "\n", with: " ")
    }

    private static func summary(
        of session: SessionSummary,
        events: [Event],
        store: EventStore) throws -> String
    {
        var lines = [session.title.flatMap { $0.isEmpty ? nil : $0 } ?? "(untitled session)"]
        lines.append("agent: \(session.agent.rawValue)")
        if let project = projectName(session.cwd) {
            lines.append("project: \(project)")
        }
        lines.append("started: \(iso(session.startedAt))")
        lines.append("ended: \(iso(session.endedAt))")
        lines.append("duration: \(duration(from: session.startedAt, to: session.endedAt))")

        let activity = events.filter { ![.tokenUsage, .sessionStart, .permission].contains($0.kind) }
        var counts: [ActionVerb: Int] = [:]
        for event in activity where event.kind != .toolResult {
            counts[EventPresentation.verb(for: event), default: 0] += 1
        }
        let did = ActionVerb.allCases.compactMap { verb in
            counts[verb].map { "\(verb.rawValue) \($0)" }
        }
        lines.append("activity: " + (did.isEmpty ? "none" : did.joined(separator: ", ")))

        var files: [String] = []
        for event in activity where [.edited, .wrote].contains(EventPresentation.verb(for: event)) {
            for path in event.paths {
                let shown = EventPresentation.displayPath(path, cwd: session.cwd ?? event.cwd).text
                if !files.contains(shown) {
                    files.append(shown)
                }
            }
        }
        if !files.isEmpty {
            lines.append("changed files (\(min(files.count, maxSummaryFiles)) of \(files.count)):")
            lines += files.prefix(maxSummaryFiles).map { "  \($0)" }
        }

        let findings = try findingLines(events, store: store)
        if !findings.isEmpty {
            lines.append("findings:")
            lines += findings.map { "  \($0)" }
        }
        if let resume = ResumeCommand.command(agent: session.agent, sessionId: session.id, cwd: session.cwd) {
            lines.append("resume: \(resume)")
        }
        return lines.joined(separator: "\n")
    }

    /// Rule title and count of the hits no allowance covers; rules with an
    /// unreviewed hit first, then by count.
    private static func findingLines(_ events: [Event], store: EventStore) throws -> [String] {
        var total: [String: Int] = [:]
        var keys: [String: [String]] = [:]
        for event in events {
            for hit in event.risk where !hit.allowed {
                total[hit.ruleId, default: 0] += 1
                keys[hit.ruleId, default: []].append(FindingKey.event(event.id, rule: hit.ruleId))
            }
        }
        let states = try store.reviewStates(for: keys.values.flatMap(\.self))
        let unreviewed = keys.mapValues { $0.filter { states[$0] ?? .new == .new }.count }
        return total.keys
            .sorted {
                let (left, right) = (unreviewed[$0] ?? 0 > 0, unreviewed[$1] ?? 0 > 0)
                if left != right {
                    return left
                }
                if total[$0] != total[$1] {
                    return total[$0] ?? 0 > total[$1] ?? 0
                }
                return $0 < $1
            }
            .map { rule in
                let title = RuleLocalization.text(forRule: rule, language: .english)?.title ?? rule
                let pending = unreviewed[rule] ?? 0
                return "\(rule) \(title): \(total[rule] ?? 0)" +
                    (pending > 0 ? " (\(pending) unreviewed)" : "")
            }
    }

    private static func projectName(_ cwd: String?) -> String? {
        guard let cwd, !cwd.isEmpty else { return nil }
        let name = (cwd as NSString).lastPathComponent
        return name.isEmpty ? nil : name
    }

    private static func iso(_ date: Date) -> String {
        ISO8601DateFormatter().string(from: date)
    }

    private static func duration(from start: Date, to end: Date) -> String {
        let minutes = Int((end.timeIntervalSince(start) / 60).rounded())
        if minutes < 1 {
            return "under 1 min"
        }
        return minutes < 60 ? "\(minutes) min" : "\(minutes / 60) h \(minutes % 60) min"
    }

    private static func plainText(_ id: Any?, _ body: String) -> String {
        result(id, ["content": [["type": "text", "text": body]]])
    }
}
