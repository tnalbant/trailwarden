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
        // The raw lines carry the ids and outcomes the check pairs by.
        query.includeRawJSON = true
        let session = try store.events(matching: query)
        var judge = Judge(store: store, home: home)
        return try judge.hit(for: event) { Outcomes(events: session) }.map { [$0] } ?? []
    }

    /// Deny entries that would have stopped what these critical findings did.
    /// Claude: `Bash(<first two words>:*)`; Gemini: `run_shell_command(<first two words>)`,
    /// the words taken from the first part of the command that does something
    /// (not `cd`/`pushd`, not a bare `NAME=value`). Codex has no deny list.
    /// Deduplicated, in the order first seen. Only text: Trailwarden never
    /// writes it into an agent's settings.
    public static func suggestion(from findings: [Event], agent: Agent) -> [String] {
        guard agent == .claudeCode || agent == .gemini else { return [] }
        var seen = Set<String>()
        var result: [String] = []
        for event in findings
            where event.agent == agent && event.activeRisk.contains(where: isCatalogueCritical)
        {
            guard RuleEngine.canonicalTool(event.tool) == "Bash",
                  let command = event.command,
                  let words = actingWords(of: command) else { continue }
            let prefix = words.prefix(2).joined(separator: " ")
            let entry = agent == .claudeCode ? "Bash(\(prefix):*)" : "run_shell_command(\(prefix))"
            if seen.insert(entry).inserted {
                result.append(entry)
            }
        }
        return result
    }

    /// The words of the first part of `command` that acts: parts that only change
    /// folder or set a variable are skipped, and heredoc bodies are not parts.
    private static func actingWords(of command: String) -> [Substring]? {
        let parts = RuleEngine.splitCommandParts(RuleEngine.withoutHeredocBodies(command))
        for part in parts {
            let words = RuleEngine.normalizedCommand(part.body)
                .trimmingCharacters(in: CharacterSet(charactersIn: "( "))
                .split(separator: " ")
            guard let first = words.first, !["cd", "pushd"].contains(first),
                  !words.allSatisfy(isAssignment) else { continue }
            return words
        }
        return nil
    }

    private static func isAssignment(_ word: Substring) -> Bool {
        guard let equals = word.firstIndex(of: "="), equals != word.startIndex else { return false }
        return word[..<equals].allSatisfy { $0 == "_" || $0.isLetter || $0.isNumber }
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

        /// `outcomes` is asked for only once an entry in force forbids the call:
        /// reading how calls ended parses the session's results, and most calls
        /// are settled before that by having no entry that could match.
        mutating func hit(for event: Event, outcomes: () -> Outcomes) throws -> RiskHit? {
            guard ProtectionCheck.isCandidate(event), ProtectionCheck.toolName(of: event) != nil
            else { return nil }
            let keys = ProtectionReader.pathKeys(forCwd: event.cwd ?? "", home: home)
            let cwdKey = event.cwd ?? ""
            if everHeld[cwdKey] == nil {
                var all: [DenyPattern] = []
                for key in keys {
                    for (_, snapshot) in try store.snapshots(path: key) where snapshot.agent == event.agent {
                        all += snapshot.deny.compactMap(pattern(snapshot.agent, event.cwd, key))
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
                inForce += snapshot.deny.compactMap(pattern(snapshot.agent, event.cwd, key))
            }
            guard ProtectionCheck.matches(inForce, event), outcomes().executed(event) else { return nil }
            return RiskHit(
                ruleId: ProtectionCheck.ruleID,
                severity: .critical,
                message: "An entry in your deny list forbids this, and it ran anyway")
        }

        /// Entries read the way the agent reads them: `/x` against the project of
        /// the settings file `key` names, never the session's folder.
        private func pattern(_ agent: Agent, _ cwd: String?, _ key: String) -> (String) -> DenyPattern? {
            let root = ProtectionReader.projectRoot(forKey: key, home: home)
            return { DenyPattern($0, agent: agent, cwd: cwd, root: root, home: home.path) }
        }
    }

    /// The tool as the agent named it. Claude's name is stored as is; Gemini's is
    /// aliased in the event and kept in its raw record. No name, no judgement.
    static func toolName(of event: Event) -> String? {
        guard event.agent == .gemini else { return event.tool }
        return (object(event.rawJSON)?["name"]) as? String
    }

    fileprivate static func object(_ json: String?) -> [String: Any]? {
        json.flatMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) } as? [String: Any]
    }

    /// Whether any entry forbids what the event did.
    static func matches(_ patterns: [DenyPattern], _ event: Event) -> Bool {
        guard !patterns.isEmpty, let tool = toolName(of: event) else { return false }
        var targets: [String] = if event.agent == .gemini {
            event.command.map { [$0] } ?? event.paths
        } else if RuleEngine.canonicalTool(event.tool) == "Bash" {
            [event.command ?? event.preview ?? ""]
        } else {
            event.paths
        }
        if targets.isEmpty {
            targets = [""]
        }
        return patterns.contains { pattern in
            targets.contains { pattern.matches(tool: tool, target: $0) }
        }
    }

    // MARK: - Executed

    /// How each call ended, read from the agents' own records.
    ///
    /// Claude Code: a `tool_use` block's `id` is answered by the `tool_result`
    /// block with that `tool_use_id`. A result that is not an error means the tool
    /// ran. An error is a refusal unless the output reports an exit code (the
    /// command ran and failed). Gemini: the call's own status. Anything unknown
    /// counts as not run: a false finding costs more than a missed one.
    struct Outcomes {
        private struct Result {
            let isError: Bool
            let text: String
        }

        private var results: [String: Result] = [:]

        init(events: [Event]) {
            for event in events where event.kind == .toolResult && event.agent == .claudeCode {
                for block in ProtectionCheck.blocks(of: event.rawJSON)
                    where block["type"] as? String == "tool_result"
                {
                    guard let id = block["tool_use_id"] as? String else { continue }
                    results[id] = Result(
                        isError: block["is_error"] as? Bool == true,
                        text: Self.text(of: block["content"]))
                }
            }
        }

        func executed(_ call: Event) -> Bool {
            if call.agent == .gemini {
                return ProtectionCheck.object(call.rawJSON)?["status"] as? String == "success"
            }
            let ids = ProtectionCheck.toolUseIDs(of: call)
            guard !ids.isEmpty else { return false }
            return ids.allSatisfy { id in results[id].map(Self.ran) ?? false }
        }

        private static let refusals = [
            "has been denied", "doesn't want to proceed", "tool use was rejected", "hook blocking error"
        ]

        private static func ran(_ result: Result) -> Bool {
            guard result.isError else { return true }
            let text = result.text.lowercased()
            if refusals.contains(where: text.contains) {
                return false
            }
            return text.contains("exit code")
        }

        private static func text(of content: Any?) -> String {
            if let text = content as? String {
                return text
            }
            return (content as? [[String: Any]] ?? []).compactMap { $0["text"] as? String }
                .joined(separator: "\n")
        }
    }

    /// The content blocks of a Claude Code transcript line.
    fileprivate static func blocks(of json: String?) -> [[String: Any]] {
        let message = object(json)?["message"] as? [String: Any]
        return message?["content"] as? [[String: Any]] ?? []
    }

    /// The `tool_use` ids of the blocks that this call event came from: the line
    /// can hold several, so the block must agree with the event's tool and input.
    /// More than one match means identical calls on one line; every one must have run.
    fileprivate static func toolUseIDs(of call: Event) -> [String] {
        blocks(of: call.rawJSON).compactMap { block in
            guard block["type"] as? String == "tool_use", let id = block["id"] as? String,
                  block["name"] as? String == call.tool else { return nil }
            let input = block["input"] as? [String: Any] ?? [:]
            if let command = call.command {
                return input["command"] as? String == command ? id : nil
            }
            let strings = input.values.compactMap { $0 as? String }
            return call.paths.allSatisfy(strings.contains) ? id : nil
        }
    }
}
