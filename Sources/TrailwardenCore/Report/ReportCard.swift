// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import Foundation

/// "What did my agents do this month?" in one screen: how much work, by whom,
/// what changed, and the few things worth a second look.
///
/// It is the first thing a new reader sees after the first scan, so it answers
/// with sentences and a short list rather than a table of counters.
public struct ReportCard: Sendable, Equatable {
    public struct AgentShare: Sendable, Equatable, Identifiable {
        public let agent: Agent
        public let toolCalls: Int
        public let sessions: Int

        public var id: String {
            agent.rawValue
        }
    }

    public struct HotFile: Sendable, Equatable, Identifiable {
        public let path: String
        public let changes: Int
        public let agents: [Agent]

        public var id: String {
            path
        }
    }

    public struct RuleCount: Sendable, Equatable, Identifiable {
        public let ruleId: String
        public let severity: Severity
        public let count: Int

        public var id: String {
            ruleId
        }
    }

    /// One command or file change behind an "outside the project" count; enough
    /// to list it and open its session.
    public struct OutsideRef: Sendable, Equatable, Identifiable {
        public let eventID: String
        public let sessionID: String
        public let agent: Agent
        public let ts: Date
        /// The project folder's name, if the event had a working folder.
        public let project: String?
        /// The command (or path) on one line.
        public let summary: String

        public var id: String {
            eventID
        }
    }

    public struct OutsideCount: Sendable, Equatable, Identifiable {
        public let kind: SideEffectKind
        public let count: Int
        /// The most recent ones, newest first, at most `ReportCard.outsideRefLimit`.
        public var recent: [OutsideRef] = []

        public init(kind: SideEffectKind, count: Int, recent: [OutsideRef] = []) {
            self.kind = kind
            self.count = count
            self.recent = recent
        }

        public var id: String {
            kind.rawValue
        }
    }

    /// How many recent commands each outside-the-project kind keeps.
    public static let outsideRefLimit = 20
    private static let refSummaryLimit = 200

    public let since: Date
    public let until: Date
    /// How many calendar days the card covers, today included.
    public var days: Int
    /// The card covers the whole index, so its title names no number of days.
    public var isAllTime = false
    public var toolCalls = 0
    public var commands = 0
    public var edits = 0
    public var reads = 0
    public var sessions = 0
    public var projects = 0
    public var filesChanged = 0
    public var critical = 0
    public var warnings = 0
    public var infos = 0
    public var agents: [AgentShare] = []
    public var hotFiles: [HotFile] = []
    public var rules: [RuleCount] = []
    /// What sessions did outside their project folder, by kind; kinds with none are left out.
    public var outside: [OutsideCount] = []
    /// Sessions in the period whose transcript named an approval mode.
    public var sessionsWithKnownMode = 0
    /// Of those, the ones that ran unattended.
    public var unattendedSessions = 0
    /// The findings to look at first: critical before warning, newest first.
    public var worthALook: [Event] = []

    /// Share of sessions that ran unattended, in whole percent, among sessions
    /// with a known mode: a session whose transcript never said how it ran is
    /// neither attended nor unattended, so it stays out of the denominator.
    /// `nil` when no session has a known mode.
    public var unattendedPercent: Int? {
        guard sessionsWithKnownMode > 0 else { return nil }
        return Int((Double(unattendedSessions) / Double(sessionsWithKnownMode) * 100).rounded())
    }

    public var isEmpty: Bool {
        toolCalls == 0
    }

    public init(since: Date, until: Date) {
        self.since = since
        self.until = until
        days = max(1, Int((until.timeIntervalSince(since) / 86400).rounded(.up)))
    }

    /// Builds the card from tool calls in `[since, until]`.
    public static func build(
        from store: EventStore,
        days: Int = 30,
        allTime: Bool = false,
        now: Date = Date(),
        findingLimit: Int = 6) throws -> ReportCard
    {
        let since = allTime
            ? Date(timeIntervalSince1970: 0)
            : ReportPeriod.start(days: days, now: now)
        var query = EventQuery(since: since, until: now)
        query.includeRawJSON = false
        query.excludedKinds = Set(EventKind.allCases).subtracting([.toolCall])
        var card = try build(
            from: store.events(matching: query),
            since: since,
            until: now,
            findingLimit: findingLimit,
            modes: Dictionary(
                store.sessions().compactMap { session in session.mode.map { (session.id, $0) } },
                uniquingKeysWith: { first, _ in first }),
            folders: ProjectFolders(store: store))
        card.days = days
        card.isAllTime = allTime
        return card
    }

    /// The same card from events already loaded; what the tests drive.
    public static func build(
        from events: [Event],
        since: Date,
        until: Date,
        findingLimit: Int = 6,
        modes: [String: SessionMode] = [:],
        folders: ProjectFolders = ProjectFolders()) -> ReportCard
    {
        var card = ReportCard(since: since, until: until)
        var sessionsByAgent: [Agent: Set<String>] = [:]
        var callsByAgent: [Agent: Int] = [:]
        var allSessions = Set<String>()
        var projects = Set<String>()
        var changes: [String: (count: Int, agents: Set<Agent>)] = [:]
        var ruleCounts: [String: (Severity, Int)] = [:]
        var findings: [Event] = []
        var outsideCounts: [SideEffectKind: Int] = [:]
        var outsideRecent: [SideEffectKind: [OutsideRef]] = [:]
        // Reading the commands for what they touch is nearly all of the work, and
        // every event stands alone: on all cores.
        let calls = events.filter { $0.kind == .toolCall }
        let context = SideEffects.Context()
        let effects = ParallelMap.map(calls, chunk: 256) { SideEffects.classify($0, context: context) }

        for (event, outside) in zip(calls, effects) {
            card.toolCalls += 1
            callsByAgent[event.agent, default: 0] += 1
            sessionsByAgent[event.agent, default: []].insert(event.sessionId)
            // A count is events, not effects: one command touching two secret
            // files is one thing to look at, and the list shows it once.
            var kindsOfEvent: [SideEffectKind] = []
            for effect in outside where !kindsOfEvent.contains(effect.kind) {
                kindsOfEvent.append(effect.kind)
                outsideCounts[effect.kind, default: 0] += 1
                keepRecent(effect, of: event, in: &outsideRecent)
            }
            allSessions.insert(event.sessionId)
            if let project = folders.project(session: event.sessionId, cwd: event.cwd) {
                projects.insert(project)
            }

            switch RuleEngine.canonicalTool(event.tool) {
            case "Bash":
                card.commands += 1
            case "Write", "Edit":
                card.edits += 1
                for path in event.paths {
                    let key = absolute(path, cwd: event.cwd)
                    var entry = changes[key] ?? (0, [])
                    entry.count += 1
                    entry.agents.insert(event.agent)
                    changes[key] = entry
                }
            case "Read":
                card.reads += 1
            default:
                break
            }

            guard let worst = event.activeRisk.map(\.severity).max() else { continue }
            switch worst {
            case .critical: card.critical += 1
            case .warn: card.warnings += 1
            case .info: card.infos += 1
            }
            if worst >= .warn {
                findings.append(event)
            }
            for hit in event.activeRisk {
                let current = ruleCounts[hit.ruleId] ?? (hit.severity, 0)
                ruleCounts[hit.ruleId] = (max(current.0, hit.severity), current.1 + 1)
            }
        }

        let order = SideEffectKind.allCases
        card.outside = order.compactMap { kind in
            outsideCounts[kind].map {
                OutsideCount(kind: kind, count: $0, recent: newest(outsideRecent[kind] ?? []))
            }
        }
        .sorted { lhs, rhs in
            if lhs.kind.isUrgent != rhs.kind.isUrgent {
                return lhs.kind.isUrgent
            }
            return lhs.count == rhs.count ? lhs.kind.rawValue < rhs.kind.rawValue : lhs.count > rhs.count
        }
        card.sessions = allSessions.count
        let known = allSessions.compactMap { modes[$0] }
        card.sessionsWithKnownMode = known.count
        card.unattendedSessions = known.filter { $0 == .unattended }.count
        card.projects = projects.count
        card.filesChanged = changes.count
        card.agents = callsByAgent.map { agent, calls in
            AgentShare(agent: agent, toolCalls: calls, sessions: sessionsByAgent[agent]?.count ?? 0)
        }
        card.agents.sort { lhs, rhs in
            lhs.toolCalls == rhs.toolCalls ? lhs.agent.rawValue < rhs.agent.rawValue : lhs.toolCalls > rhs
                .toolCalls
        }
        var files: [HotFile] = changes.map { path, entry in
            HotFile(
                path: path,
                changes: entry.count,
                agents: entry.agents.sorted { $0.rawValue < $1.rawValue })
        }
        files.sort { lhs, rhs in
            lhs.changes == rhs.changes ? lhs.path < rhs.path : lhs.changes > rhs.changes
        }
        card.hotFiles = Array(files.prefix(5))
        card.rules = ruleCounts
            .map { RuleCount(ruleId: $0.key, severity: $0.value.0, count: $0.value.1) }
            .sorted { lhs, rhs in
                if lhs.severity != rhs.severity {
                    return lhs.severity > rhs.severity
                }
                return lhs.count == rhs.count ? lhs.ruleId < rhs.ruleId : lhs.count > rhs.count
            }
        card.worthALook = findings
            .sorted { lhs, rhs in
                let left = lhs.activeRisk.map(\.severity).max() ?? .info
                let right = rhs.activeRisk.map(\.severity).max() ?? .info
                return left == right ? lhs.ts > rhs.ts : left > right
            }
        card.worthALook = Array(card.worthALook.prefix(findingLimit))
        return card
    }

    /// Remembers an effect's event while the pass goes by. The list is trimmed
    /// to the newest few only when it grows to twice the limit, so the cost
    /// stays flat however many effects there are.
    private static func keepRecent(
        _ effect: SideEffect,
        of event: Event,
        in recent: inout [SideEffectKind: [OutsideRef]])
    {
        var refs = recent[effect.kind] ?? []
        if refs.count >= outsideRefLimit * 2 {
            refs = newest(refs)
        }
        // Cut first: a huge heredoc must not cost a pass over all of it.
        let raw = (event.command ?? effect.display).prefix(refSummaryLimit + 1)
        let text = String(raw).replacingOccurrences(of: "\n", with: " ⏎ ")
        refs.append(OutsideRef(
            eventID: event.id,
            sessionID: event.sessionId,
            agent: event.agent,
            ts: event.ts,
            project: ActivityDigest.project(from: event.cwd),
            summary: raw.count > refSummaryLimit ? String(text.prefix(refSummaryLimit - 1)) + "…" : text))
        recent[effect.kind] = refs
    }

    /// Newest first, at most the limit; ties by id so the result is stable.
    private static func newest(_ refs: [OutsideRef]) -> [OutsideRef] {
        Array(refs.sorted { $0.ts == $1.ts ? $0.eventID < $1.eventID : $0.ts > $1.ts }
            .prefix(outsideRefLimit))
    }

    private static func absolute(_ path: String, cwd: String?) -> String {
        guard !path.hasPrefix("/"), !path.hasPrefix("~"), let cwd else { return path }
        return (cwd as NSString).appendingPathComponent(path)
    }

    /// "12 tool calls in 3 sessions across 1 project": each count picks its own
    /// singular, so one session reads as one.
    public func workSummary(localizer: Localizer) -> String {
        localizer.format(
            .reportWork,
            localizer.format(.countToolCalls, toolCalls),
            localizer.format(.countSessions, sessions),
            localizer.format(.countProjects, projects))
    }

    /// A summary safe to paste anywhere: counts, agent names and rule titles —
    /// no command, no path, no project name.
    public func shareableSummary(localizer: Localizer) -> String {
        var lines: [String] = []
        lines.append(isAllTime
            ? localizer.text(.reportShareTitleAll)
            : localizer.format(.reportShareTitle, days))
        lines.append("- " + workSummary(localizer: localizer))
        if !agents.isEmpty {
            lines
                .append("- " + agents.map { "\($0.agent.displayName) \($0.toolCalls)" }
                    .joined(separator: " · "))
        }
        lines.append("- " + localizer.format(.reportShareFiles, filesChanged))
        if rules.isEmpty {
            lines.append("- " + localizer.text(.reportNoFindings))
        } else {
            let named = rules.prefix(4).map { count in
                let title = RuleLocalization.text(forRule: count.ruleId, language: localizer.language)?.title
                    ?? count.ruleId
                return "\(title) ×\(count.count)"
            }
            let counts = localizer.format(
                .reportShareFindings,
                localizer.format(.sessionCritical, critical),
                localizer.format(.sessionEndedWarnings, warnings))
            lines.append("- " + counts + ": "
                + named.joined(separator: ", "))
        }
        lines.append("")
        lines.append(localizer.text(.reportShareFooter))
        return lines.joined(separator: "\n")
    }
}
