// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import Foundation

public extension PriceTable {
    /// What each agent's tokens would have cost at API prices, summed over its
    /// models. A model with no price contributes nothing and a free model counts
    /// zero. Agents whose total is zero are left out; the result follows
    /// `Agent.allCases` order.
    func costByAgent(_ usage: [ModelUsage]) -> [(agent: Agent, dollars: Double)] {
        var totals: [Agent: Double] = [:]
        for row in usage {
            guard let price = price(for: row.model) else { continue }
            totals[row.agent, default: 0] += price.cost(of: row.tokens)
        }
        return Agent.allCases.compactMap { agent in
            guard let dollars = totals[agent], dollars > 0 else { return nil }
            return (agent, dollars)
        }
    }
}

public extension ReportCard {
    /// How many rule hits there were per severity (one event can hit several
    /// rules, so this counts hits, not events like the report tiles do), most severe first; severities
    /// with none are left out.
    var severityTotals: [(severity: Severity, count: Int)] {
        [Severity.critical, .warn, .info].compactMap { severity in
            let count = rules.filter { $0.severity == severity }.reduce(0) { $0 + $1.count }
            return count > 0 ? (severity, count) : nil
        }
    }
}

extension Agent: Identifiable {
    public var id: String {
        rawValue
    }
}
