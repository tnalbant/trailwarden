// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import Foundation

/// What a person typed into the search box, split into words and filters.
///
/// `agent:` `project:` `rule:` `since:` are filters; any other `key:value`, and a
/// filter whose value makes no sense (`since:abc`, `agent:unknown`), stays an
/// ordinary word. A quoted run of words is one term.
public struct SearchQuery: Equatable, Sendable {
    public var text: [String] = []
    public var agents: [Agent] = []
    /// A last path component (`api`) or a path prefix (`/Users/demo/dev`).
    public var projects: [String] = []
    public var ruleIDs: [String] = []
    public var since: Date?

    public init(
        text: [String] = [],
        agents: [Agent] = [],
        projects: [String] = [],
        ruleIDs: [String] = [],
        since: Date? = nil)
    {
        self.text = text
        self.agents = agents
        self.projects = projects
        self.ruleIDs = ruleIDs
        self.since = since
    }

    /// `home` turns `project:~/dev/api` into the folder's absolute path, the
    /// form the index stores.
    public static func parse(
        _ input: String,
        now: Date,
        calendar: Calendar,
        home: URL = FileManager.default.homeDirectoryForCurrentUser) -> SearchQuery
    {
        var query = SearchQuery()
        for token in tokens(in: input) {
            if token.quoted {
                query.text.append(token.value)
            } else if !query.apply(filter: token.value, now: now, calendar: calendar, home: home) {
                query.text.append(token.value)
            }
        }
        return query
    }

    /// The query as a timeline filter. Text terms stay separate so a quoted
    /// phrase reaches the index as one phrase.
    public func eventQuery(limit: Int) -> EventQuery {
        var query = EventQuery(
            since: since,
            agents: agents.isEmpty ? nil : Set(agents),
            limit: limit)
        query.searchTerms = text.isEmpty ? nil : text
        query.projectFilters = projects.isEmpty ? nil : projects
        query.ruleIDs = ruleIDs.isEmpty ? nil : ruleIDs
        return query
    }

    // MARK: - Parsing

    private struct Token {
        var value: String
        var quoted: Bool
    }

    /// Splits on whitespace outside quotes. An unbalanced quote runs to the end.
    /// `key:"two words"` keeps its value together.
    private static func tokens(in input: String) -> [Token] {
        var result: [Token] = []
        var current = ""
        var inQuote = false
        var wholeTokenQuoted = false
        func flush() {
            let value = current.trimmingCharacters(in: .whitespacesAndNewlines)
            if !value.isEmpty {
                result.append(Token(value: value, quoted: wholeTokenQuoted))
            }
            current = ""
            wholeTokenQuoted = false
        }
        for character in input {
            if character == "\"" {
                if !inQuote, current.isEmpty {
                    wholeTokenQuoted = true
                }
                inQuote.toggle()
            } else if character.isWhitespace, !inQuote {
                flush()
            } else {
                current.append(character)
            }
        }
        flush()
        return result
    }

    private mutating func apply(filter token: String, now: Date, calendar: Calendar, home: URL) -> Bool {
        guard let colon = token.firstIndex(of: ":") else { return false }
        let key = token[..<colon].lowercased()
        let value = String(token[token.index(after: colon)...])
        guard !value.isEmpty else { return false }
        switch key {
        case "agent":
            guard let agent = Self.agent(named: value) else { return false }
            if !agents.contains(agent) {
                agents.append(agent)
            }
        case "project":
            projects.append(Self.expandingHome(value, home: home))
        case "rule":
            ruleIDs.append(value.uppercased())
        case "since":
            guard let date = Self.date(since: value, now: now, calendar: calendar) else { return false }
            since = since.map { max($0, date) } ?? date
        default:
            return false
        }
        return true
    }

    private static func expandingHome(_ value: String, home: URL) -> String {
        if value == "~" {
            return home.path
        }
        if value.hasPrefix("~/") {
            return home.path + value.dropFirst()
        }
        return value
    }

    private static func agent(named name: String) -> Agent? {
        let wanted = name.lowercased()
        return Agent.allCases.first { agent in
            [agent.rawValue, agent.displayName, agent.displayName.replacingOccurrences(of: " ", with: "-")]
                .contains { $0.lowercased() == wanted }
        }
    }

    private static func date(since value: String, now: Date, calendar: Calendar) -> Date? {
        switch value.lowercased() {
        case "today":
            return calendar.startOfDay(for: now)
        case "yesterday":
            return calendar.date(byAdding: .day, value: -1, to: calendar.startOfDay(for: now))
        default:
            break
        }
        if let unit = value.last, let count = Int(value.dropLast()), (1 ... 36500).contains(count) {
            switch unit.lowercased() {
            case "h": return now.addingTimeInterval(-Double(count) * 3600)
            case "d": return calendar.date(byAdding: .day, value: -count, to: now)
            case "w": return calendar.date(byAdding: .day, value: -7 * count, to: now)
            default: return nil
            }
        }
        return isoDate(value, calendar: calendar)
    }

    private static func isoDate(_ value: String, calendar: Calendar) -> Date? {
        let parts = value.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 3, parts[0].count == 4, parts[1].count == 2, parts[2].count == 2,
              let year = Int(parts[0]), let month = Int(parts[1]), let day = Int(parts[2])
        else { return nil }
        let components = DateComponents(year: year, month: month, day: day)
        guard let date = calendar.date(from: components),
              calendar.dateComponents([.year, .month, .day], from: date) == components
        else { return nil }
        return date
    }
}
