// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import Foundation

public extension PriceTable {
    /// What each agent's tokens would have cost at API prices, summed over its
    /// models. A model with no price contributes nothing and a free model counts
    /// zero. Agents whose total is zero are left out; the most expensive
    /// comes first.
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
        .sorted { $0.dollars > $1.dollars }
    }
}

public extension ReportCard {
    /// How many events have a finding of each severity, each event under its
    /// worst one like the report's tiles, most severe first; severities with none
    /// are left out.
    var severityTotals: [(severity: Severity, count: Int)] {
        [(.critical, critical), (.warn, warnings), (.info, infos)].filter { $0.count >= 1 }
    }
}

extension Agent: Identifiable {
    public var id: String {
        rawValue
    }
}
