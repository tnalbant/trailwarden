// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import Foundation

extension EventStore {
    /// The R30 hit each stored event of these sessions already carries. A hit the
    /// snapshots could prove once is kept when the event is read again after the
    /// proof's window ended, and when the rules are re-run.
    func storedProtectionHits(sessionIDs: [String]) throws -> [String: RiskHit] {
        var result: [String: RiskHit] = [:]
        for start in stride(from: 0, to: sessionIDs.count, by: 500) {
            let chunk = Array(sessionIDs[start ..< min(start + 500, sessionIDs.count)])
            let statement = try prepareRowStatement("""
            SELECT id, risk FROM events
            WHERE session_id IN (\(chunk.map { _ in "?" }.joined(separator: ","))) AND risk LIKE '%"R30"%'
            """)
            try statement.bind(chunk.map { SQLValue.text($0) })
            while try statement.step() {
                guard let id = statement.text(0), let json = statement.text(1),
                      let hits = try? JSONDecoder().decode([RiskHit].self, from: Data(json.utf8)),
                      let hit = hits.first(where: { $0.ruleId == ProtectionCheck.ruleID })
                else { continue }
                result[id] = hit
            }
        }
        return result
    }
}
