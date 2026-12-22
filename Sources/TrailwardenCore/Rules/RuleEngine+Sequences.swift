// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import Foundation

public extension RuleEngine {
    /// `events` with their R31-R33 hits recomputed from the events given: any
    /// sequence hit they already carry is dropped first, so a changed rule or
    /// allowance takes effect. Allowances apply as to any hit.
    func applySequences(
        to events: [Event],
        context: SideEffects.Context = SideEffects.Context()) -> [Event]
    {
        var progress: [String: SequenceRules.Progress] = [:]
        return applySequences(to: events, context: context, progress: &progress)
    }

    internal func applySequences(
        to events: [Event],
        context: SideEffects.Context,
        progress: inout [String: SequenceRules.Progress]) -> [Event]
    {
        var added: [String: [RiskHit]] = [:]
        let byID = Dictionary(events.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        for (id, hit) in SequenceRules.hits(in: events, context: context, progress: &progress) {
            guard let event = byID[id] else { continue }
            let allowed = isAllowed(hit.ruleId, target: Self.target(for: event), cwd: event.cwd, at: event.ts)
            added[id, default: []].append(RiskHit(
                ruleId: hit.ruleId, severity: hit.severity, message: hit.message, allowed: allowed))
        }
        return events.map { event in
            let kept = event.risk.filter { !SequenceRules.ids.contains($0.ruleId) }
            let extra = added[event.id] ?? []
            guard !extra.isEmpty || kept.count != event.risk.count else { return event }
            return event.withRisk((kept + extra).sorted { lhs, rhs in
                lhs.severity == rhs.severity ? lhs.ruleId < rhs.ruleId : lhs.severity > rhs.severity
            })
        }
    }

    /// The sequence pass of a scan: `events` (one scan's batch) judged together with
    /// the same sessions' stored events of the last half hour before them, so a
    /// sequence a new event completes is found even when the pass only sees the new
    /// tail of a session. Only the batch comes back; the stored events are context.
    /// The hit sits on the completing event and ids are stable, so a rescan of the
    /// same events yields the same answer, never a second hit.
    func annotateSequences(
        _ events: [Event],
        store: EventStore,
        context: SideEffects.Context = SideEffects.Context()) throws -> [Event]
    {
        var progress: [String: SequenceRules.Progress] = [:]
        return try annotateSequences(events, store: store, context: context, progress: &progress)
    }

    /// `annotateSequences` for a transcript read in parts. A session in `progress`
    /// goes on from there and needs no look at the store.
    internal func annotateSequences(
        _ events: [Event],
        store: EventStore,
        context: SideEffects.Context = SideEffects.Context(),
        progress: inout [String: SequenceRules.Progress]) throws -> [Event]
    {
        guard !events.isEmpty else { return events }
        let batchIDs = Set(events.map(\.id))
        // Messages too: a continue from the agent's app (R36) and the reader's own
        // message that ends it.
        let read: Set<EventKind> = [.toolCall, .fileChange, .message]
        var earlier: [Event] = []
        // Their first real event still has to look at what came before it.
        var notStarted: [String] = []
        for (session, inSession) in Dictionary(grouping: events, by: \.sessionId)
            where progress[session] == nil
        {
            // Only the kinds a sequence reads: Hermes sends its session's token counter
            // with every pass, stamped when the session started, and counting back from
            // there would miss what the session did since.
            guard let first = inSession.filter({ read.contains($0.kind) }).map(\.ts).min() else {
                notStarted.append(session)
                continue
            }
            var query = EventQuery(
                since: first.addingTimeInterval(-SequenceRules.lookBack),
                until: first,
                sessionIDs: [session],
                includeRawJSON: false)
            query.excludedKinds = Set(EventKind.allCases).subtracting(read)
            earlier += try store.events(matching: query).filter { !batchIDs.contains($0.id) }
        }
        let judged = applySequences(to: earlier + events, context: context, progress: &progress)
        for session in notStarted {
            progress[session] = nil
        }
        let byID = Dictionary(judged.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return events.map { byID[$0.id] ?? $0 }
    }
}
