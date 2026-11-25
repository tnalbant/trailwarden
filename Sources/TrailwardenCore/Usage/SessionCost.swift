// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import Foundation

/// What the stored tokens of one session or project would have cost on the
/// providers' pay-as-you-go APIs. The same `PriceTable` the usage screen uses
/// does the pricing; this only decides which counts go together. An estimate
/// from transcripts, never a bill.
public enum SessionCost {
    /// The estimate for one session, or `nil` when it has no token counts that
    /// name a model.
    public static func estimate(
        sessionID: String,
        in store: EventStore,
        prices: PriceTable) throws -> CostEstimate?
    {
        let events = try store.tokenEvents(matching: EventQuery(sessionIDs: [sessionID]))
        let usage = EventStore.modelUsage(of: events)
        return usage.isEmpty ? nil : prices.estimate(usage)
    }

    /// The estimate per working directory since `since`, most expensive first.
    /// Events without a working directory belong to no project and are left out.
    public static func byProject(
        since: Date,
        in store: EventStore,
        prices: PriceTable) throws -> [(project: String, cost: CostEstimate)]
    {
        let events = try store.tokenEvents(since: since)
        let grouped = Dictionary(grouping: events.filter { $0.cwd?.isEmpty == false }) { $0.cwd ?? "" }
        return grouped
            .compactMap { project, events -> (project: String, cost: CostEstimate)? in
                let usage = EventStore.modelUsage(of: events)
                return usage.isEmpty ? nil : (project, prices.estimate(usage))
            }
            .sorted {
                $0.cost.dollars == $1.cost.dollars
                    ? $0.project < $1.project : $0.cost.dollars > $1.cost.dollars
            }
    }
}
