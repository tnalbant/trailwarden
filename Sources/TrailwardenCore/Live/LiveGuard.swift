// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import Foundation

public extension Agent {
    /// How the agent is named in a sentence or a notification.
    var displayName: String {
        switch self {
        case .claudeCode: "Claude Code"
        case .codex: "Codex"
        case .opencode: "opencode"
        case .gemini: "Gemini CLI"
        case .hermes: "Hermes"
        case .cursor: "Cursor"
        case .copilot: "GitHub Copilot"
        }
    }
}

/// Decides which findings are news. The watcher re-reads a transcript every
/// time the agent appends to it, so the same finding comes back on every pass;
/// and the first pass after launch would otherwise report the whole history.
///
/// A finding is news once: when it happened after the guard started (with a
/// short grace for the write that woke the watcher) and it has not been
/// reported before. "A finding" is one rule on one event: an agent writes the
/// call before its result, so R30 can join an event that was already reported
/// for another rule, and that is news. A rule that was reported stays quiet.
public struct LiveGuard: Sendable {
    public let threshold: Severity
    public let startedAt: Date
    /// Transcripts are flushed a little after the command runs; a finding stamped
    /// shortly before the guard started is still live.
    public let grace: TimeInterval
    /// Finding keys (`FindingKey.event(id, rule:)`) already reported.
    public private(set) var reported: Set<String> = []

    public init(threshold: Severity = .critical, startedAt: Date = Date(), grace: TimeInterval = 120) {
        self.threshold = threshold
        self.startedAt = startedAt
        self.grace = grace
    }

    /// Called right before a live pass reads: findings already stored on older
    /// events came from elsewhere (the rules re-run over the history, a rescan).
    /// They wait in the inbox and are not news. One within `grace` is left for
    /// the pass, so a rescan that beats the watcher to a fresh event hides nothing.
    public mutating func settle(in store: EventStore, now: Date = Date()) throws {
        let old = now.addingTimeInterval(-grace)
        for event in try unreported(in: store) where event.ts < old {
            reported.formUnion(keys(of: event))
        }
    }

    /// New findings, oldest first, each reported once.
    public mutating func newFindings(in store: EventStore) throws -> [Event] {
        let fresh = try unreported(in: store).sorted { $0.ts < $1.ts }
        for event in fresh {
            reported.formUnion(keys(of: event))
        }
        return fresh
    }
}

private extension LiveGuard {
    func unreported(in store: EventStore) throws -> [Event] {
        var query = EventQuery(since: startedAt.addingTimeInterval(-grace), minimumSeverity: threshold)
        query.includeRawJSON = false
        query.limit = 200
        return try store.events(matching: query).filter { !keys(of: $0).isSubset(of: reported) }
    }

    /// The findings of an event that reach the threshold. R31-R33 never notify:
    /// they are a pattern to look at in the timeline, not an alarm. R35 does.
    func keys(of event: Event) -> Set<String> {
        Set(event.activeRisk
            .filter { $0.severity >= threshold && !SequenceRules.quietIDs.contains($0.ruleId) }
            .map { FindingKey.event(
                event.id,
                rule: $0.ruleId) })
    }
}

/// The words of one live notification, so the app and `trailwarden watch` say
/// the same thing.
public struct LiveAlert: Sendable, Equatable {
    public let title: String
    public let subtitle: String
    public let body: String
    /// The finding this alert is about (the worst active hit).
    public let findingKey: String?
    /// Every active finding of the event, worst first: the notification's
    /// buttons answer all of them, not only the one the title names.
    public let findingKeys: [String]

    /// The command and its project on one line, for the command line.
    public var detailLine: String {
        let flat = body.replacingOccurrences(of: "\n", with: "  ·  ")
        return subtitle.isEmpty ? flat : "\(flat)  ·  \(subtitle)"
    }

    public init(event: Event, localizer: Localizer) {
        // "Your protection did not apply" says more than the command's own rule.
        let alarming = event.activeRisk.filter { !SequenceRules.quietIDs.contains($0.ruleId) }
        let worst = alarming.first { $0.ruleId == ProtectionCheck.ruleID } ?? alarming
            .max { lhs, rhs in
                lhs.severity == rhs.severity ? lhs.ruleId > rhs.ruleId : lhs.severity < rhs.severity
            }
        findingKey = worst.map { FindingKey.event(event.id, rule: $0.ruleId) }
        var seen = Set<String>()
        findingKeys = alarming
            .sorted { $0.severity == $1.severity ? $0.ruleId < $1.ruleId : $0.severity > $1.severity }
            .map { FindingKey.event(event.id, rule: $0.ruleId) }
            .filter { seen.insert($0).inserted }
        // The title says what happened in plain words; who did it and where
        // goes under it, the command last.
        title = worst.map { EventPresentation.ruleTitle($0, localizer: localizer) } ?? event.agent.displayName
        subtitle = [event.agent.displayName, ActivityDigest.project(from: event.cwd)]
            .compactMap(\.self)
            .joined(separator: " · ")
        var what = event.command ?? event.paths.first ?? event.preview ?? ""
        what = what.replacingOccurrences(of: "\n", with: " ⏎ ")
        if what.count > 140 {
            what = String(what.prefix(139)) + "…"
        }
        body = what
    }
}
