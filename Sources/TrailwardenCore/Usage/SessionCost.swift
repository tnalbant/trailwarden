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
        let events = try tokenEvents(store, EventQuery(sessionIDs: [sessionID]))
        let usage = modelUsage(of: events)
        return usage.isEmpty ? nil : prices.estimate(usage)
    }

    /// The estimate per working directory since `since`, most expensive first.
    /// Events without a working directory belong to no project and are left out.
    public static func byProject(
        since: Date,
        in store: EventStore,
        prices: PriceTable) throws -> [(project: String, cost: CostEstimate)]
    {
        let events = try tokenEvents(store, EventQuery(since: since))
        let grouped = Dictionary(grouping: events.filter { $0.cwd?.isEmpty == false }) { $0.cwd ?? "" }
        return grouped
            .compactMap { project, events -> (project: String, cost: CostEstimate)? in
                let usage = modelUsage(of: events)
                return usage.isEmpty ? nil : (project, prices.estimate(usage))
            }
            .sorted {
                $0.cost.dollars == $1.cost.dollars
                    ? $0.project < $1.project : $0.cost.dollars > $1.cost.dollars
            }
    }

    private static func tokenEvents(_ store: EventStore, _ base: EventQuery) throws -> [Event] {
        var query = base
        query.excludedKinds = Set(EventKind.allCases).subtracting([.tokenUsage])
        query.includeRawJSON = false
        return try store.events(matching: query)
    }

    private static func modelUsage(of events: [Event]) -> [ModelUsage] {
        var result: [ModelUsage.Key: TokenCount] = [:]
        for event in events {
            guard let usage = event.usage, let model = usage.model else { continue }
            let key = ModelUsage.Key(agent: event.agent, model: model)
            var existing = result[key] ?? TokenCount(model: model)
            existing.add(usage)
            result[key] = existing
        }
        return result.map { ModelUsage(agent: $0.key.agent, model: $0.key.model, tokens: $0.value) }
    }
}

/// One day of processed tokens for one agent, for the stacked usage chart.
public struct DailyAgentTokens: Sendable, Equatable, Identifiable {
    public let day: Date
    public let agent: Agent
    public let tokens: Int
    public var id: String {
        "\(day.timeIntervalSince1970)|\(agent.rawValue)"
    }
}

public extension EventStore {
    /// Tokens per calendar day and agent, oldest day first.
    func dailyTokensByAgent(since: Date, calendar: Calendar = .current) throws -> [DailyAgentTokens] {
        var query = EventQuery(
            since: since, excludedKinds: Set(EventKind.allCases).subtracting([.tokenUsage]))
        query.includeRawJSON = false
        struct Key: Hashable {
            let day: Date
            let agent: Agent
        }
        var byKey: [Key: Int] = [:]
        for event in try events(matching: query) {
            guard let usage = event.usage ?? event.preview.flatMap(TokenTotals.init(preview:)).map({
                TokenCount(
                    input: $0.input,
                    output: $0.output,
                    cacheRead: $0.cacheRead,
                    cacheWrite: $0.cacheWrite)
            }) else { continue }
            let key = Key(day: calendar.startOfDay(for: event.ts), agent: event.agent)
            byKey[key] = byKey[key, default: 0].saturatingAdd(
                usage.input.saturatingAdd(usage.output).saturatingAdd(usage.cacheRead)
                    .saturatingAdd(usage.cacheWrite))
        }
        return byKey
            .map { DailyAgentTokens(day: $0.key.day, agent: $0.key.agent, tokens: $0.value) }
            .sorted { ($0.day, $0.agent.rawValue) < ($1.day, $1.agent.rawValue) }
    }
}
