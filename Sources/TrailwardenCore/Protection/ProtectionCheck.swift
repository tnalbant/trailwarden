// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import Foundation

/// R30, "your protection did not apply": the agent ran something that a deny
/// entry of its own settings forbids.
///
/// A check on events, outside `rules.json` like R29. It reports only what the
/// stored snapshots prove: the entry must have been in a snapshot that was in
/// force at the event's time (`EventStore.snapshot(in:path:)`); today's settings
/// are never applied to yesterday's events. Trailwarden only reads the settings
/// and never writes them.
public enum ProtectionCheck {
    public static let ruleID = "R30"

    static let agents: Set<Agent> = [.claudeCode, .gemini]

    /// R30 hits of one event, judged against the snapshots in `store` and the
    /// event's session as stored there. Never allowed: an allowance is applied by
    /// the rule engine that owns the allowances.
    public static func hits(
        for event: Event,
        store: EventStore,
        home: URL = FileManager.default.homeDirectoryForCurrentUser) throws -> [RiskHit]
    {
        guard isCandidate(event) else { return [] }
        var query = EventQuery()
        query.sessionIDs = [event.sessionId]
        query.includeRawJSON = false
        let session = try store.events(matching: query)
        var judge = Judge(store: store, home: home)
        return try judge.hit(for: event, result: pairResults(in: session)[event.id]).map { [$0] } ?? []
    }

    /// Deny entries that would have stopped what these critical findings did.
    /// Claude: `Bash(<first two words>:*)`; Gemini: `run_shell_command(<first two words>)`.
    /// Codex has no deny list. Deduplicated, in the order first seen. Only text:
    /// Trailwarden never writes it into an agent's settings.
    public static func suggestion(from findings: [Event], agent: Agent) -> [String] {
        guard agent == .claudeCode || agent == .gemini else { return [] }
        var seen = Set<String>()
        var result: [String] = []
        for event in findings
            where event.agent == agent && event.activeRisk.contains(where: isCatalogueCritical)
        {
            guard RuleEngine.canonicalTool(event.tool) == "Bash",
                  let command = event.command else { continue }
            let words = RuleEngine.normalizedCommand(command).split(separator: " ").prefix(2)
            guard !words.isEmpty else { continue }
            let prefix = words.joined(separator: " ")
            let entry = agent == .claudeCode ? "Bash(\(prefix):*)" : "run_shell_command(\(prefix))"
            if seen.insert(entry).inserted {
                result.append(entry)
            }
        }
        return result
    }

    /// A finding of the command rules (R1 to R28), not R29 or R30.
    private static func isCatalogueCritical(_ hit: RiskHit) -> Bool {
        guard hit.severity == .critical, hit.ruleId.hasPrefix("R"),
              let number = Int(hit.ruleId.dropFirst()) else { return false }
        return (1 ... 28).contains(number)
    }

    static func isCandidate(_ event: Event) -> Bool {
        event.kind == .toolCall && agents.contains(event.agent)
    }

    // MARK: - Judging

    /// What one event's deny entries could say, with the lookups kept so a scan
    /// of a long history does not query the store for every command.
    struct Judge {
        let store: EventStore
        let home: URL
        /// Every entry any stored snapshot ever held, per project folder: events
        /// no entry could match are settled without asking the store.
        private var everHeld: [String: [DenyPattern]] = [:]

        init(store: EventStore, home: URL) {
            self.store = store
            self.home = home
        }

        mutating func hit(for event: Event, result: Event?) throws -> RiskHit? {
            guard ProtectionCheck.isCandidate(event), ProtectionCheck.executed(event, result: result)
            else { return nil }
            let keys = ProtectionReader.pathKeys(forCwd: event.cwd ?? "", home: home)
            let cwdKey = event.cwd ?? ""
            if everHeld[cwdKey] == nil {
                var all: [DenyPattern] = []
                for key in keys {
                    for (_, snapshot) in try store.snapshots(path: key) where snapshot.agent == event.agent {
                        all += snapshot.deny.compactMap(pattern(snapshot.agent, event.cwd))
                    }
                }
                everHeld[cwdKey] = all
            }
            guard ProtectionCheck.matches(everHeld[cwdKey] ?? [], event) else { return nil }

            // Something once forbade it: was that entry in force at this moment?
            var inForce: [DenyPattern] = []
            for key in keys {
                guard let snapshot = try store.snapshot(in: event.ts, path: key),
                      snapshot.present, snapshot.agent == event.agent else { continue }
                inForce += snapshot.deny.compactMap(pattern(snapshot.agent, event.cwd))
            }
            guard ProtectionCheck.matches(inForce, event) else { return nil }
            return RiskHit(
                ruleId: ProtectionCheck.ruleID,
                severity: .critical,
                message: "An entry in your deny list forbids this, and it ran anyway")
        }

        private func pattern(_ agent: Agent, _ cwd: String?) -> (String) -> DenyPattern? {
            { DenyPattern($0, agent: agent, cwd: cwd, home: home.path) }
        }
    }

    /// Whether any entry forbids what the event did.
    static func matches(_ patterns: [DenyPattern], _ event: Event) -> Bool {
        guard !patterns.isEmpty else { return false }
        let tool = event.tool ?? ""
        let canonical = RuleEngine.canonicalTool(event.tool)
        var targets: [String] = []
        if canonical == "Bash" {
            targets = [event.command ?? event.preview ?? ""]
        } else {
            targets = event.paths
        }
        if targets.isEmpty {
            targets = [""]
        }
        return patterns.contains { pattern in
            targets.contains { pattern.matches(tool: tool, target: $0) }
        }
    }

    // MARK: - Executed

    /// The agent ran it: its result came back and is not a refusal. Gemini keeps
    /// no separate results, so a call it recorded counts as run.
    static func executed(_ call: Event, result: Event?) -> Bool {
        guard let result else { return call.agent == .gemini }
        return !isDenial(result.preview)
    }

    private static let denialPhrases = [
        "has been denied", "doesn't want to proceed", "tool use was rejected", "hook blocking error"
    ]

    /// What an agent writes back instead of output when it refuses a tool call.
    static func isDenial(_ text: String?) -> Bool {
        guard let text = text?.lowercased() else { return false }
        return denialPhrases.contains { text.contains($0) }
    }

    /// Call id to its result, pairing in order per tool within a session: the
    /// first result of a tool answers the oldest unanswered call of that tool.
    static func pairResults(in events: [Event]) -> [String: Event] {
        let relevant = events.enumerated()
            .filter { $0.element.kind == .toolCall || $0.element.kind == .toolResult }
        let ordered = relevant.sorted { lhs, rhs in
            if lhs.element.ts != rhs.element.ts {
                return lhs.element.ts < rhs.element.ts
            }
            let leftRank = lhs.element.kind == .toolCall ? 0 : 1
            let rightRank = rhs.element.kind == .toolCall ? 0 : 1
            return leftRank == rightRank ? lhs.offset < rhs.offset : leftRank < rightRank
        }
        var waiting: [String: [Event]] = [:]
        var pairs: [String: Event] = [:]
        for (_, event) in ordered {
            let key = event.sessionId + "|" + (RuleEngine.canonicalTool(event.tool) ?? "")
            if event.kind == .toolCall {
                waiting[key, default: []].append(event)
            } else if var queue = waiting[key], !queue.isEmpty {
                pairs[queue.removeFirst().id] = event
                waiting[key] = queue
            } else if RuleEngine.canonicalTool(event.tool) == nil {
                // A result that names no tool answers the oldest open call of its session.
                let open = waiting.filter { $0.key.hasPrefix(event.sessionId + "|") && !$0.value.isEmpty }
                if let oldest = open.min(by: { $0.value[0].ts < $1.value[0].ts }) {
                    var queue = oldest.value
                    pairs[queue.removeFirst().id] = event
                    waiting[oldest.key] = queue
                }
            }
        }
        return pairs
    }
}
