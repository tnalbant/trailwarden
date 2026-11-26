// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import Foundation

public struct RuleRefreshReport: Sendable, Equatable {
    public let events: Int
    public let changed: Int
    public let duration: TimeInterval

    public init(events: Int, changed: Int, duration: TimeInterval) {
        self.events = events
        self.changed = changed
        self.duration = duration
    }
}

public extension RuleEngine {
    /// Re-runs the rules over the stored index and writes back the events whose
    /// hits changed. Turning a rule off, re-grading it or allowing a situation only
    /// takes effect in the timeline once this has run.
    @discardableResult
    func reapply(
        to store: EventStore,
        progress: (@Sendable (_ done: Int, _ total: Int) -> Void)? = nil) throws -> RuleRefreshReport
    {
        let started = Date()
        let events = try store.eventsForReevaluation()
        var changed: [String: [RiskHit]] = [:]
        progress?(0, events.count)

        // Sequences are judged afresh from the new hits of every event (a rule that
        // is off no longer makes a secret read), not carried like R30.
        var rejudged: [Event] = []
        rejudged.reserveCapacity(events.count)
        for (index, event) in events.enumerated() {
            rejudged.append(event.withRisk(carryingProtectionHit(hits(for: event), for: event)))
            if (index + 1) % 500 == 0 {
                progress?(index + 1, events.count)
            }
        }
        progress?(events.count, events.count)
        let updated = applySequences(to: rejudged)
        for (event, new) in zip(events, updated) where !Self.sameHits(new.risk, event.risk) {
            changed[event.id] = new.risk
        }

        try store.replaceRisk(changed)
        return RuleRefreshReport(
            events: events.count,
            changed: changed.count,
            duration: Date().timeIntervalSince(started))
    }

    /// Order-insensitive comparison of two hit lists.
    static func sameHits(_ lhs: [RiskHit], _ rhs: [RiskHit]) -> Bool {
        guard lhs.count == rhs.count else { return false }
        let left = lhs.map { "\($0.ruleId)|\($0.severity.rawValue)|\($0.allowed)" }.sorted()
        let right = rhs.map { "\($0.ruleId)|\($0.severity.rawValue)|\($0.allowed)" }.sorted()
        return left == right
    }
}
