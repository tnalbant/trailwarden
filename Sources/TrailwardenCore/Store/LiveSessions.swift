// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import Foundation

public extension EventStore {
    /// Sessions that wrote an event in the last `within` seconds — the ones an
    /// agent is probably still working in. Cheap on purpose: one read by time.
    func activeSessionIDs(within seconds: TimeInterval = 120, now: Date = Date()) throws -> Set<String> {
        let cutoff = now.addingTimeInterval(-seconds)
        let statement = try prepareRowStatement(Self.activeSessionsSQL)
        try statement.bind([.double(cutoff.timeIntervalSince1970)])
        var ids: Set<String> = []
        while try statement.step() {
            if let id = statement.text(0) {
                ids.insert(id)
            }
        }
        return ids
    }

    /// No DISTINCT: with it SQLite walks the session index over every event ever
    /// stored (half a minute after a cold start) instead of the last two minutes.
    /// The `+` keeps that index out; the set drops the repeats.
    internal static var activeSessionsSQL: String {
        "SELECT session_id FROM events WHERE ts >= ? AND +session_id != ''"
    }
}
