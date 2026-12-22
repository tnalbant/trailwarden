// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import Foundation

/// What the stored tokens of one session would have cost on the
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
}
