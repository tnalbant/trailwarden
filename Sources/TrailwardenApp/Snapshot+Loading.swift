// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import Foundation
import TrailwardenCore

/// Everything the menu bar shows, gathered off the store in one pass.
struct Snapshot: Sendable, Equatable {
    var criticalToday = 0
    var warnToday = 0
    var sessions: [SessionSummary] = []
    var totalEvents = 0
    /// What the agent actually did today, newest first. The panel leads with
    /// these because "hermes · ~ · 6 events" tells a reader nothing.
    var recentActions: [ActivityItem] = []
    var latestCritical: ActivityItem?
    var messagesToday = 0
    /// Critical findings nobody has reviewed yet.
    var unreviewedCritical = 0
}

extension Snapshot {
    /// The menu bar's state and the sessions active in the last two minutes,
    /// read on a connection of its own. Safe to call off the main actor.
    static func load(at url: URL) throws -> (snapshot: Snapshot, liveSessions: Set<String>) {
        let store = try EventStore(url: url)
        var snapshot = Snapshot()
        snapshot.sessions = try store.sessions()
        // Every session row keeps its own count; counting the events reads far more.
        snapshot.totalEvents = snapshot.sessions.reduce(0) { $0 + $1.eventCount }

        let startOfDay = Calendar.current.startOfDay(for: Date())
        let day = try store.dayCounts(since: startOfDay)
        snapshot.criticalToday = day.critical
        snapshot.warnToday = day.warnings
        snapshot.messagesToday = day.messages
        // Counted over the whole day; the newest few hundred are enough for six rows.
        let newest = try store.events(matching: EventQuery(
            since: startOfDay,
            limit: 500,
            includeRawJSON: false))
        snapshot.recentActions = ActivityDigest.items(from: newest, limit: 6)
        // Searched across the whole day, not across the six newest rows: a
        // critical from 09:00 is still today's critical at 21:00.
        snapshot.latestCritical = try store.events(matching: EventQuery(
            since: startOfDay, minimumSeverity: .critical, limit: 1, includeRawJSON: false))
            .first.map { ActivityDigest.item(from: $0) }
        snapshot.unreviewedCritical = try Inbox.unreviewedCriticalCount(in: store)
        return try (snapshot, store.activeSessionIDs(within: 120))
    }
}
