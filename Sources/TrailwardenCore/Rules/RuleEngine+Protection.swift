// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import Foundation

extension RuleEngine {
    /// `hits` plus the R30 hit `existing` carries, if any. R30 is judged from
    /// snapshots when an event is first read, not from the rules, so a re-run of
    /// the rules must keep it; the allowances are applied afresh.
    func carryingProtectionHit(_ hits: [RiskHit], for event: Event) -> [RiskHit] {
        guard let old = event.risk.first(where: { $0.ruleId == ProtectionCheck.ruleID }) else { return hits }
        return carrying(old, with: hits, for: event)
    }

    func carrying(_ hit: RiskHit, with hits: [RiskHit], for event: Event) -> [RiskHit] {
        let allowed = isAllowed(
            ProtectionCheck.ruleID,
            target: Self.target(for: event),
            cwd: event.cwd,
            at: event.ts)
        let current = RiskHit(
            ruleId: hit.ruleId,
            severity: hit.severity,
            message: hit.message,
            allowed: allowed)
        return (hits + [current]).sorted { lhs, rhs in
            lhs.severity == rhs.severity ? lhs.ruleId < rhs.ruleId : lhs.severity > rhs.severity
        }
    }
}
