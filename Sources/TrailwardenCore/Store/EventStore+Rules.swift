// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import Foundation

/// Stored rule hits: the part of the store that changes when the
/// reader allows a finding or the rules themselves change.
public extension EventStore {
    /// Rewrites the rule hits of the listed events and re-derives the session
    /// rows that count them. The rule set changed, so stored hits are stale.
    @discardableResult
    func replaceRisk(_ hitsByEventID: [String: [RiskHit]]) throws -> Int {
        guard !hitsByEventID.isEmpty else { return 0 }
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys // as `insert(events:)` writes them
        let ids = Array(hitsByEventID.keys)

        // In chunks: SQLite caps the number of `?` in one statement (999 on
        // older builds), and a rule change can touch tens of thousands of events.
        var sessions: Set<String> = []
        for start in stride(from: 0, to: ids.count, by: 500) {
            let chunk = ids[start ..< min(start + 500, ids.count)]
            let lookup = try prepareRowStatement(
                "SELECT session_id FROM events WHERE id IN (\(chunk.map { _ in "?" }.joined(separator: ",")))")
            try lookup.bind(chunk.map { SQLValue.text($0) })
            while try lookup.step() {
                if let session = lookup.text(0) {
                    sessions.insert(session)
                }
            }
        }

        try database.transaction {
            let update = try database.prepare(
                "UPDATE events SET risk = ?, severity = ?, severity_rank = ? WHERE id = ?")
            for (id, hits) in hitsByEventID {
                let risk = try String(decoding: encoder.encode(hits), as: UTF8.self)
                let worst = hits.filter { !$0.allowed }.map(\.severity).max()
                try update.bind([
                    .text(risk),
                    worst.map { SQLValue.text($0.rawValue) } ?? .null,
                    worst.map { SQLValue.int($0.rank) } ?? .null,
                    .text(id)
                ])
                try update.step()
            }
        }

        for session in sessions {
            try refreshSession(session)
        }
        return hitsByEventID.count
    }

    /// Marks the stored hits of one rule as expected or not, by the allowances
    /// stored now. An allowance changes nothing else, so the rules need not judge
    /// the whole history again. Returns how many events changed.
    @discardableResult
    func reapplyAllowances(for ruleID: String) throws -> Int {
        let engine = try RuleEngine.grading(self, rules: [])
        let statement = try prepareRowStatement("""
        SELECT \(Self.eventColumnsWithoutRaw) FROM events WHERE risk <> '[]'
        """)
        var changed: [String: [RiskHit]] = [:]
        while try statement.step() {
            guard let event = Self.event(from: statement),
                  event.risk.contains(where: { $0.ruleId == ruleID }) else { continue }
            let allowed = engine.isAllowed(
                ruleID, target: RuleEngine.target(for: event), cwd: event.cwd, at: event.ts)
            let hits = event.risk.map { hit in
                hit.ruleId == ruleID
                    ? RiskHit(
                        ruleId: hit.ruleId,
                        severity: hit.severity,
                        message: hit.message,
                        allowed: allowed)
                    : hit
            }
            if !RuleEngine.sameHits(hits, event.risk) {
                changed[event.id] = hits
            }
        }
        return try replaceRisk(changed)
    }

    // MARK: - Rule catalogue

    /// The `meta` key under which the fingerprint of the catalogue that last
    /// graded the index is kept.
    static let ruleCatalogueKey = "rule_catalogue"

    /// A fact about the index itself (schema 8), or nil when none is stored.
    func metaValue(_ key: String) throws -> String? {
        let statement = try database.prepare("SELECT value FROM meta WHERE key = ?")
        try statement.bind([.text(key)])
        return try statement.step() ? statement.text(0) : nil
    }

    func setMetaValue(_ value: String, for key: String) throws {
        let statement = try database.prepare("INSERT OR REPLACE INTO meta (key, value) VALUES (?,?)")
        try statement.bind([.text(key), .text(value)])
        try statement.step()
    }

    /// Re-runs `engine` over the whole index when the built-in catalogue differs
    /// from the one that last graded it (or none is recorded), then records
    /// `fingerprint`. An update that changes a rule thus reaches the history
    /// once, at the first start after it. `engine` should carry the reader's
    /// rule preferences and allowances. Returns whether the rules were re-applied.
    @discardableResult
    func reapplyRulesIfCatalogueChanged(
        engine: RuleEngine,
        fingerprint: String = RuleCatalog.builtInFingerprint) throws -> Bool
    {
        guard try metaValue(Self.ruleCatalogueKey) != fingerprint else { return false }
        try engine.reapply(to: self)
        try setMetaValue(fingerprint, for: Self.ruleCatalogueKey)
        return true
    }
}
