// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import Foundation

/// The `quota_samples` table: what the transcripts said about usage allowances.
public extension EventStore {
    /// Stores samples; the same reading found again on a rescan replaces itself.
    func insertQuota(_ samples: [QuotaSample]) throws {
        guard !samples.isEmpty else { return }
        try database.transaction {
            let statement = try database.prepare("""
            INSERT OR REPLACE INTO quota_samples
                (agent, session_id, ts, window, used_percent, window_minutes, resets_at, source)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?)
            """)
            for sample in samples {
                try statement.bind([
                    .text(sample.agent.rawValue),
                    sample.sessionID.map { SQLValue.text($0) } ?? .null,
                    .double(sample.ts.timeIntervalSince1970),
                    .text(sample.window.rawValue),
                    sample.usedPercent.map { SQLValue.double($0) } ?? .null,
                    sample.windowMinutes.map { SQLValue.int($0) } ?? .null,
                    sample.resetsAt.map { SQLValue.double($0.timeIntervalSince1970) } ?? .null,
                    .text(sample.source.rawValue)
                ])
                try statement.step()
            }
        }
    }

    /// The newest reading of an agent's windows, and the newest limit reached of
    /// each length (one that does not say its length only when nothing came after
    /// it); empty when the transcripts never carried any. Codex reports
    /// all its windows at once, so one that is missing from the newest record
    /// belongs to a plan the user no longer has.
    func latestQuota(agent: Agent) throws -> [QuotaSample] {
        let statement = try database.prepare("""
        SELECT agent, session_id, ts, window, used_percent, window_minutes, resets_at, source
        FROM quota_samples q
        WHERE agent = ?1
          AND ts = CASE window
            WHEN 'limit' THEN (SELECT MAX(ts) FROM quota_samples
                WHERE agent = ?1 AND window = 'limit'
                  AND (q.window_minutes IS NULL OR window_minutes = q.window_minutes))
            ELSE (SELECT MAX(ts) FROM quota_samples WHERE agent = ?1 AND window <> 'limit') END
        ORDER BY CASE window WHEN 'primary' THEN 0 WHEN 'secondary' THEN 1 ELSE 2 END, window_minutes
        """)
        try statement.bind([.text(agent.rawValue)])
        var result: [QuotaSample] = []
        while try statement.step() {
            guard let agentName = statement.text(0), let sampleAgent = Agent(rawValue: agentName),
                  let windowName = statement.text(3), let window = QuotaSample.Window(rawValue: windowName),
                  let sourceName = statement.text(7), let source = QuotaSample.Source(rawValue: sourceName)
            else { continue }
            result.append(QuotaSample(
                agent: sampleAgent,
                sessionID: statement.text(1),
                ts: Date(timeIntervalSince1970: statement.double(2) ?? 0),
                window: window,
                usedPercent: statement.double(4),
                windowMinutes: statement.int(5),
                resetsAt: statement.double(6).map { Date(timeIntervalSince1970: $0) },
                source: source))
        }
        return result
    }

    /// How often an allowance ran out since `since`: each Claude "limit reached"
    /// episode, plus each Codex window seen at 100% or more. Both repeat their
    /// record (Claude writes the message again for every prompt tried while
    /// limited, Codex keeps reporting 100%), so a hit is one per agent, window and
    /// hour of the reset time (which drifts by seconds when derived from a
    /// relative `resets_in_seconds`); without a reset time, one per message hour.
    func limitHits(since: Date) throws -> Int {
        let statement = try database.prepare("""
        SELECT COUNT(*) FROM (
                SELECT DISTINCT agent, window, CAST(COALESCE(resets_at, ts) / 3600 AS INTEGER)
                FROM quota_samples
                WHERE ts >= ?1
                  AND (window = 'limit' OR (window IN ('primary', 'secondary') AND used_percent >= 100)))
        """)
        try statement.bind([.double(since.timeIntervalSince1970)])
        return try statement.step() ? (statement.int(0) ?? 0) : 0
    }
}
