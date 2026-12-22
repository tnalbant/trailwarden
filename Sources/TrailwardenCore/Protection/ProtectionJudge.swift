// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import Foundation

/// Runs R30 for the events of one scan pass. Holds what it has already
/// refreshed, so a pass over many files reads each settings file once.
public final class ProtectionJudge: @unchecked Sendable {
    private let home: URL
    private let clock: @Sendable () -> Date
    private let reader: PatientReader
    private let lock = NSLock()
    private var refreshedCwds = Set<String>()
    private var lastRefresh: Date?

    public convenience init(
        home: URL = FileManager.default.homeDirectoryForCurrentUser,
        clock: @escaping @Sendable () -> Date = { Date() })
    {
        self.init(home: home, clock: clock, reader: .shared)
    }

    init(home: URL, clock: @escaping @Sendable () -> Date, reader: PatientReader) {
        self.home = home
        self.clock = clock
        self.reader = reader
    }

    /// `events` with R30 hits added where the stored snapshots prove a deny entry
    /// was in force and the command ran anyway. The settings are read first: a
    /// snapshot holds only up to the last time Trailwarden saw the file unchanged.
    public func annotate(_ events: [Event], store: EventStore, rules: RuleEngine?) throws -> [Event] {
        try judged(events, store: store, rules: rules).events
    }

    /// `annotate`, and whether that is the last word: false while a settings file
    /// waits to be opened, for these events have to be judged again after it.
    func judged(
        _ events: [Event],
        store: EventStore,
        rules: RuleEngine?) throws -> (events: [Event], isFinal: Bool)
    {
        let candidates = events.filter(ProtectionCheck.isCandidate)
        guard !candidates.isEmpty else { return (events, true) }
        let isFinal = try refresh(for: candidates, store: store)
        return try (hitsAdded(to: events, candidates: candidates, store: store, rules: rules), isFinal)
    }

    private func hitsAdded(
        to events: [Event],
        candidates: [Event],
        store: EventStore,
        rules: RuleEngine?) throws -> [Event]
    {
        // No deny entry was ever seen for these projects: nothing to judge and,
        // since snapshots are never deleted, no earlier R30 hit to keep.
        guard try anyDenyEntry(for: candidates, store: store) else { return events }

        // Built once, and only when some call meets an entry that forbids it.
        var outcomes: ProtectionCheck.Outcomes?
        func readOutcomes() -> ProtectionCheck.Outcomes {
            if let outcomes {
                return outcomes
            }
            let read = ProtectionCheck.Outcomes(events: events)
            outcomes = read
            return read
        }
        let kept = try store.storedProtectionHits(sessionIDs: Array(Set(candidates.map(\.sessionId))))
        var judge = ProtectionCheck.Judge(store: store, home: home)
        var result: [Event] = []
        result.reserveCapacity(events.count)
        for event in events {
            guard ProtectionCheck.isCandidate(event) else {
                result.append(event)
                continue
            }
            let hit = try judge.hit(for: event, outcomes: readOutcomes) ?? kept[event.id]
            guard let hit else {
                result.append(event)
                continue
            }
            let base = event.risk.filter { $0.ruleId != ProtectionCheck.ruleID }
            result.append(event.withRisk(rules?.carrying(hit, with: base, for: event) ?? base + [hit]))
        }
        return result
    }

    /// Whether any stored snapshot of the settings files these events' projects
    /// read ever held a deny entry.
    private func anyDenyEntry(for events: [Event], store: EventStore) throws -> Bool {
        let keys = Set(Set(events.map { $0.cwd ?? "" }).flatMap {
            ProtectionReader.pathKeys(forCwd: $0, home: home)
        })
        return try keys.contains { key in
            try store.snapshots(path: key).contains { !$0.snapshot.deny.isEmpty }
        }
    }

    /// False when a settings file could not be opened yet.
    private func refresh(for events: [Event], store: EventStore) throws -> Bool {
        let cwds = Set(events.compactMap(\.cwd))
        let newest = events.map(\.ts).max() ?? .distantPast
        lock.lock()
        defer { lock.unlock() }
        if let last = lastRefresh, cwds.isSubset(of: refreshedCwds), newest <= last {
            return true
        }
        let now = clock()
        let outcome = try ProtectionReader.refreshed(
            store: store, home: home, sessionCwds: Array(cwds), now: now, reader: reader)
        guard !outcome.isWaiting else { return false }
        lastRefresh = now
        refreshedCwds.formUnion(cwds)
        return true
    }
}
