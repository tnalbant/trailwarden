// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import CryptoKit
import Foundation

/// Applies the rule set to events.
///
/// Semantics, in order:
/// 1. a rule with a `tool` only applies to that tool, one with a `toolRegex` to
///    the tools whose names it matches;
/// 2. a rule with a `commandRegex` must match the command or preview text;
/// 3. a rule with `pathGlobs` must match one of the event's paths or one of the
///    path-like tokens of its command;
/// 4. both conditions, when present, must hold (R1 is "rm -rf *and* a dangerous
///    target", not "any rm -rf");
/// 5. when one match has both, they must hold for the same command of a command
///    line: a path among that command's tokens, and the pattern matching the
///    text from that command's start (so `\A` anchors at the command). In
///    `ls ~/.ssh && git status` the path belongs to `ls`, not to `git`.
///
/// Hits are de-duplicated per `(rule, session, normalized command)`, so the
/// timeline shows one entry per situation. A hit an allowance covers is kept and
/// marked `allowed`.
public struct RuleEngine: Sendable {
    /// One `RuleMatch`, compiled. Alternatives are compiled the same way, so an
    /// `anyOf` entry has exactly the semantics of a top-level match.
    private struct CompiledMatch: @unchecked Sendable {
        let tools: [String]
        let toolRegex: NSRegularExpression?
        let commandRegex: NSRegularExpression?
        let globs: [NSRegularExpression]
        let excludes: [NSRegularExpression]
        let anyOf: [CompiledMatch]
        /// What the text must hold before `commandRegex` can match, and before a
        /// glob can; `nil` when nothing can be ruled out without trying.
        let commandWords: NeededWords?
        let pathWords: NeededWords?

        /// A match with no condition at all would flag every event; such a rule
        /// is skipped instead.
        var isEmpty: Bool {
            toolRegex == nil && commandRegex == nil && globs.isEmpty && anyOf.isEmpty
        }
    }

    private struct CompiledRule: @unchecked Sendable {
        let id: String
        let severity: Severity
        let message: String
        let match: CompiledMatch
    }

    public let rules: [Rule]
    public let allowances: [Allowance]
    private let compiled: [CompiledRule]
    /// Looks for every rule's words in one pass, so that an expression only runs
    /// on the few commands it could match.
    private let scanner: LiteralScanner
    /// Names this build of the engine; its copies share it. What was judged under
    /// another name was judged by other rules or allowances.
    let buildID = UUID()

    public init(rules: [Rule], allowances: [Allowance] = []) throws {
        try self.init(rules: rules, allowances: allowances, skipsHopelessRules: true)
    }

    /// `skipsHopelessRules: false` runs every expression on every event. The
    /// answers are the same; the tests hold the engine to that.
    init(rules: [Rule], allowances: [Allowance] = [], skipsHopelessRules: Bool) throws {
        self.rules = rules
        self.allowances = allowances

        var compiled: [CompiledRule] = []
        var words = WordList(isUsed: skipsHopelessRules)
        for rule in rules where rule.isEnabled {
            let match = try Self.compile(rule.match, ruleId: rule.id, words: &words)
            if match.isEmpty {
                continue
            }
            compiled.append(
                CompiledRule(
                    id: rule.id,
                    severity: rule.severity,
                    message: rule.message,
                    match: match))
        }
        self.compiled = compiled
        scanner = LiteralScanner(words.all)
    }

    /// `RequiredWords` with each word replaced by its number in `scanner`.
    private indirect enum NeededWords {
        case word(Int)
        case all([NeededWords])
        case any([NeededWords])

        func hold(in found: LiteralScanner.Found) -> Bool {
            switch self {
            case let .word(index): found.contains(index)
            case let .all(parts): parts.allSatisfy { $0.hold(in: found) }
            case let .any(parts): parts.contains { $0.hold(in: found) }
            }
        }
    }

    /// Numbers the words of all rules, each word once.
    private struct WordList {
        let isUsed: Bool
        private(set) var all: [String] = []
        private var indexes: [String: Int] = [:]

        init(isUsed: Bool) {
            self.isUsed = isUsed
        }

        mutating func number(_ words: RequiredWords?) -> NeededWords? {
            guard isUsed, let words else { return nil }
            return numbered(words)
        }

        private mutating func numbered(_ words: RequiredWords) -> NeededWords {
            switch words {
            case let .word(word):
                if let known = indexes[word] {
                    return .word(known)
                }
                indexes[word] = all.count
                all.append(word)
                return .word(all.count - 1)
            case let .all(parts):
                return .all(parts.map { numbered($0) })
            case let .any(parts):
                return .any(parts.map { numbered($0) })
            }
        }
    }

    /// The words a match of any of `globs` needs. A command that ran `cd` into a
    /// secret folder counts whatever its own words say, so with a command
    /// pattern those folders' names are enough.
    private static func words(ofGlobs globs: [String], hasCommandRegex: Bool) -> RequiredWords? {
        let globs = globs + (hasCommandRegex ? secretDirectoryGlobs : [])
        let words = globs.compactMap { RequiredWords.ofGlob(normalizeGlob($0)) }
        return words.count == globs.count ? .any(words) : nil
    }

    private static func compile(
        _ match: RuleMatch,
        ruleId: String,
        words: inout WordList) throws -> CompiledMatch
    {
        func regex(_ pattern: String?) throws -> NSRegularExpression? {
            guard let pattern else { return nil }
            guard let expression = try? NSRegularExpression(
                pattern: pattern,
                // `^` matches at every line: a multi-line script is a list of
                // commands, and the second line runs just like the first.
                options: [.caseInsensitive, .anchorsMatchLines])
            else {
                throw RuleError.invalidPattern(ruleId)
            }
            return expression
        }
        func globs(_ patterns: [String]?) throws -> [NSRegularExpression] {
            try (patterns ?? []).map { pattern in
                guard let expression = Glob.regex(for: normalizeGlob(pattern)) else {
                    throw RuleError.invalidGlob(ruleId: ruleId, pattern: pattern)
                }
                return expression
            }
        }
        return try CompiledMatch(
            tools: match.tool.map { $0.split(separator: "|").map(String.init) } ?? [],
            toolRegex: regex(match.toolRegex),
            commandRegex: regex(match.commandRegex),
            globs: globs(match.pathGlobs),
            excludes: globs(match.excludePathGlobs),
            anyOf: (match.anyOf ?? []).map { try compile($0, ruleId: ruleId, words: &words) },
            commandWords: words.number(match.commandRegex.flatMap(RequiredWords.of)),
            pathWords: words.number(match.pathGlobs.flatMap {
                Self.words(ofGlobs: $0, hasCommandRegex: match.commandRegex != nil)
            }))
    }

    /// What the rules read of one event. Splitting a command line costs more than
    /// most rules, and few rules need it, so it waits until one does.
    private final class Reading {
        let event: Event
        let tool: String?
        let texts: [String]
        /// The words found in the event; `nil` when they cannot be trusted.
        let found: LiteralScanner.Found?
        private(set) lazy var candidates = RuleEngine.pathCandidates(for: event)
        private(set) lazy var segments = RuleEngine.commandSegments(for: event)

        init(_ event: Event, scanner: LiteralScanner) {
            self.event = event
            tool = RuleEngine.canonicalTool(event.tool)
            texts = RuleEngine.scannedTexts(for: event)
            found = scanner.scan(texts + event.paths)
        }

        func mayHold(_ words: NeededWords?) -> Bool {
            guard let words, let found else { return true }
            return words.hold(in: found)
        }
    }

    private static func evaluate(_ match: CompiledMatch, _ reading: Reading) -> Bool {
        if !match.tools.isEmpty, !match.tools.contains(where: { toolMatches($0, reading.tool) }) {
            return false
        }
        if let regex = match.toolRegex, !matches(regex, reading.tool ?? "") {
            return false
        }
        if match.commandRegex != nil, !reading.mayHold(match.commandWords) {
            return false
        }
        if !match.globs.isEmpty, !reading.mayHold(match.pathWords) {
            return false
        }
        if let regex = match.commandRegex, !match.globs.isEmpty, !reading.segments.isEmpty {
            // Paths first: they are cheap, and most commands name no matching path.
            let matched = reading.segments.contains { segment in
                (segment.candidates.contains { pathMatches(match, $0) }
                    || segment.directories.contains { pathMatches(match, $0) || isSecretDirectory($0) })
                    && regex.firstMatch(in: segment.line, range: segment.range) != nil
            }
            guard matched else { return false }
        } else {
            if let regex = match.commandRegex {
                guard reading.texts.contains(where: { matches(regex, $0) }) else { return false }
            }
            if !match.globs.isEmpty {
                guard reading.candidates.contains(where: { pathMatches(match, $0) }) else { return false }
            }
        }
        if !match.anyOf.isEmpty {
            return match.anyOf.contains { evaluate($0, reading) }
        }
        return true
    }

    private static func pathMatches(_ match: CompiledMatch, _ candidate: String) -> Bool {
        match.globs.contains { Glob.matches($0, candidate) }
            && !match.excludes.contains { Glob.matches($0, candidate) }
    }

    /// Built-in catalogue with no allowances unless given. Used by the CLI and by tests.
    public static func builtIn(allowances: [Allowance] = []) throws -> RuleEngine {
        try RuleEngine(rules: RuleCatalog.builtIn(), allowances: allowances)
    }

    // MARK: - Evaluation

    /// An allowance is judged at the event's own time: one that has run out
    /// still covers what happened before its end, so a later re-grade never
    /// brings back a hit the reader already allowed.
    public func hits(for event: Event) -> [RiskHit] {
        // Heredoc bodies are file content (`cat > x <<EOF`), not commands — unless
        // they are fed to a shell, which `withoutHeredocBodies` keeps.
        if event.kind == .toolResult {
            return []
        }
        // What the agent ran is the command. A tool result is what came back and a
        // Bash description is what the agent said, so neither is scanned.
        let reading = Reading(event, scanner: scanner)
        lazy var target = Self.target(for: event)

        var result: [RiskHit] = []
        for rule in compiled where Self.evaluate(rule.match, reading) {
            let allowed = isAllowed(rule.id, target: target, cwd: event.cwd, at: event.ts)
            result.append(RiskHit(
                ruleId: rule.id,
                severity: rule.severity,
                message: rule.message,
                allowed: allowed))
        }
        return result.sorted { lhs, rhs in
            lhs.severity == rhs.severity ? lhs.ruleId < rhs.ruleId : lhs.severity > rhs.severity
        }
    }

    /// The text of an event that rules match against: the command with heredoc
    /// bodies removed. Preview is only used for tool calls that have no command.
    static func scannedTexts(for event: Event) -> [String] {
        if event.kind == .toolResult {
            return []
        }
        let source: String? = if let command = event.command, !command.isEmpty {
            command
        } else {
            event.preview
        }
        guard let source, !source.isEmpty else { return [] }
        return [withoutHeredocBodies(source)]
    }

    /// Returns the events with `risk` filled in, one hit per situation.
    public func annotate(_ events: [Event]) -> [Event] {
        var seen = SeenSituations()
        return annotate(events, seen: &seen)
    }

    /// `annotate` for a transcript read in parts: a situation in `seen` was marked
    /// on an earlier event and is not marked again.
    func annotate(_ events: [Event], seen: inout SeenSituations) -> [Event] {
        zip(events, hits(forEach: events)).map { event, hits in
            guard !hits.isEmpty else { return event.withRisk([]) }
            let target = Self.target(for: event)
            return event.withRisk(hits.filter { hit in
                seen.insert("\(hit.ruleId)|\(event.sessionId)|\(target)|\(hit.allowed)")
            })
        }
    }

    /// The situations already marked, as digests: a target is a command as the
    /// agent wrote it, and what it may hold is not kept in memory for hours.
    struct SeenSituations: Sendable {
        private var digests: Set<SHA256.Digest> = []

        /// False when it was there already.
        mutating func insert(_ situation: String) -> Bool {
            digests.insert(SHA256.hash(data: Data(situation.utf8))).inserted
        }
    }

    /// `hits(for:)` of every event, in order, on all processor cores when there
    /// are enough events to be worth it.
    func hits(forEach events: [Event], progress: (@Sendable (Int) -> Void)? = nil) -> [[RiskHit]] {
        ParallelMap.map(events, chunk: 256, progress: progress) { hits(for: $0) }
    }

    /// Evaluates a single command, for `trailwarden rules test`.
    public func evaluateCommand(
        _ command: String,
        tool: String = "Bash",
        now: Date = Date()) -> [RiskHit]
    {
        let event = Event(
            id: "preview",
            ts: now,
            agent: .claudeCode,
            sessionId: "preview",
            kind: .toolCall,
            tool: tool,
            command: command,
            preview: command,
            risk: [],
            rawJSON: nil)
        return hits(for: event)
    }

    // MARK: - Matching helpers

    static func matches(_ regex: NSRegularExpression, _ text: String) -> Bool {
        let range = NSRange(text.startIndex..., in: text)
        return regex.firstMatch(in: text, options: [], range: range) != nil
    }

    static func toolMatches(_ expected: String, _ actual: String?) -> Bool {
        guard let actual else { return false }
        return actual.caseInsensitiveCompare(expected) == .orderedSame
    }

    /// The identity used for muting and de-duplication: the command with runs of
    /// whitespace collapsed, or the first path when there is no command.
    /// The same action has a different name in every agent: codex says `exec`,
    /// Gemini says `run_shell_command`, Claude says `Bash`. Rules are written
    /// against the canonical name, so a rule that covers `Bash` covers all three.
    public static func canonicalTool(_ tool: String?) -> String? {
        guard let tool else { return nil }
        switch tool {
        case "run_shell_command", "shell", "bash", "exec", "exec_command", "local_shell",
             "terminal", "list_directory", "glob", "grep_search", "run_terminal_command_v2",
             "run_terminal_cmd", "powershell":
            return "Bash"
        case "read_file", "read_many_files", "read", "view", "read_file_v2":
            return "Read"
        case "write_file", "write", "create_file", "apply_patch", "create":
            return "Write"
        case "replace", "edit", "edit_file", "str_replace", "apply_diff", "patch", "MultiEdit",
             "NotebookEdit", "edit_file_v2", "search_replace", "str_replace_editor":
            return "Edit"
        default:
            return tool
        }
    }

    public static func target(for event: Event) -> String {
        let command = normalizedCommand(event.command ?? "")
        if !command.isEmpty {
            return command
        }
        if let path = event.paths.first {
            return path
        }
        // A connected service's call has neither; its name says which action it was.
        return event.tool.flatMap { $0.hasPrefix("mcp_") ? $0 : nil } ?? event.kind.rawValue
    }

    public static func normalizedCommand(_ text: String) -> String {
        text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    func isAllowed(_ ruleId: String, target: String, cwd: String?, at date: Date) -> Bool {
        allowances.contains { $0.isActive(at: date) && $0.covers(ruleId: ruleId, target: target, cwd: cwd) }
    }
}
