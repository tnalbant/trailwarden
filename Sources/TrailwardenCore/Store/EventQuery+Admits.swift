// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import Foundation

public extension EventQuery {
    /// Whether `event` can be among this query's results, judged on the
    /// structural filters (time, agent, severity, project, session, kind).
    /// Search terms and rule filters are not checked, so `true` means "maybe";
    /// `false` is certain. A deep link stops paging when the answer is `false`.
    func couldInclude(_ event: Event) -> Bool {
        if let since, event.ts < since {
            return false
        }
        if let until, event.ts > until {
            return false
        }
        if let agents, !agents.isEmpty, !agents.contains(event.agent) {
            return false
        }
        let ranks = event.activeRisk.map(\.severity.rank)
        if onlyFindings, ranks.isEmpty {
            return false
        }
        if let minimumSeverity, (ranks.max() ?? Int.min) < minimumSeverity.rank {
            return false
        }
        if let projects, !projects.isEmpty, !projects.contains(event.cwd ?? "") {
            return false
        }
        if let sessionIDs, !sessionIDs.isEmpty, !sessionIDs.contains(event.sessionId) {
            return false
        }
        if let excludedKinds, excludedKinds.contains(event.kind) {
            return false
        }
        return true
    }
}
