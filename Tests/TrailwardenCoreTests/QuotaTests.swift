// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

@testable import TrailwardenCore
import XCTest

/// Quota is read from what the agents wrote, never asked of a server. Shapes
/// pinned here: Codex CLI 0.60 (`event_msg` `token_count` carries
/// `rate_limits.primary|secondary` with `resets_in_seconds` or `resets_at`) and
/// Claude Code 2.0 (assistant or system text "usage limit reached|<unix>" or
/// "limit reached ∙ resets <time>"). Fixtures are synthetic.
final class QuotaTests: XCTestCase {
    private func fixture(_ path: String) -> URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures/\(path)")
    }

    private func date(_ iso: String) -> Date {
        ISO8601DateFormatter().date(from: iso)!
    }

    func testCodexRateLimitsBothResetForms() throws {
        let result = try CodexParser().parse(file: fixture("codex/rate-limits.jsonl"))
        // The line with an unknown rate_limits shape adds nothing, and no error.
        XCTAssertEqual(result.quota.count, 4)
        let first = result.quota[0]
        XCTAssertEqual(first.agent, .codex)
        // Codex names the session after the rollout file.
        XCTAssertEqual(first.sessionID, "rate-limits")
        XCTAssertEqual(first.window, .primary)
        XCTAssertEqual(first.usedPercent, 42.0)
        XCTAssertEqual(first.windowMinutes, 300)
        XCTAssertEqual(first.source, .codexRateLimits)
        // resets_in_seconds is relative to the record's own timestamp.
        XCTAssertEqual(first.resetsAt, date("2026-11-25T10:00:08Z"))
        let secondary = result.quota[1]
        XCTAssertEqual(secondary.window, .secondary)
        XCTAssertEqual(secondary.windowMinutes, 10080)
        XCTAssertEqual(secondary.resetsAt, Date(timeIntervalSince1970: 1_767_225_600))
        // A token_count with `info: null` still carries limits.
        XCTAssertEqual(result.quota[2].usedPercent, 55.5)
    }

    func testClaudeLimitMessageBothForms() throws {
        let result = try ClaudeCodeParser().parse(file: fixture("claude/usage-limit.jsonl"))
        // Prose that merely mentions the phrase, and a user's own text, are not hits.
        XCTAssertEqual(result.quota.count, 2)
        XCTAssertTrue(result.quota.allSatisfy { $0.window == .limit && $0.source == .claudeLimitMessage })
        XCTAssertTrue(result.quota.allSatisfy { $0.agent == .claudeCode && $0.sessionID == "sess-limit" })
        XCTAssertEqual(result.quota[0].resetsAt, Date(timeIntervalSince1970: 1_795_600_000))
        // "resets 3pm (UTC)": the next 3pm after the message.
        XCTAssertEqual(result.quota[1].resetsAt, date("2026-11-25T15:00:00Z"))
        XCTAssertNil(result.quota[1].usedPercent)
    }

    /// Claude Code 2.1.x: a limit hit is an assistant record with a structured
    /// `quotaLimits` object (`status` "rejected", `rateLimitType`, `resetsAt`).
    func testClaudeStructuredQuotaLimits() throws {
        let result = try ClaudeCodeParser().parse(file: fixture("claude/quota-limits.jsonl"))
        // "allowed" is not a hit; `usageLimitNote` text is never read.
        XCTAssertEqual(result.quota.count, 2)
        XCTAssertTrue(result.quota.allSatisfy {
            $0.window == .limit && $0.source == .claudeLimitMessage && $0.agent == .claudeCode
                && $0.sessionID == "sess-quota"
        })
        XCTAssertEqual(result.quota[0].resetsAt, Date(timeIntervalSince1970: 1_795_600_000))
        XCTAssertEqual(result.quota.map(\.windowMinutes), [300, 300], "which limit it was")
        // Milliseconds are told from seconds.
        XCTAssertEqual(result.quota[1].resetsAt, Date(timeIntervalSince1970: 1_795_600_000))
    }

    func testLimitMessageWithoutResetTimeStillCounts() {
        let sample = ClaudeLimitMessage.sample(
            text: "Claude usage limit reached", ts: date("2026-11-25T08:00:00Z"), sessionID: "s")
        XCTAssertEqual(sample?.window, .limit)
        XCTAssertNil(sample?.resetsAt)
        XCTAssertNil(ClaudeLimitMessage.sample(text: "all good", ts: Date(), sessionID: "s"))
    }

    func testALimitSaysWhichWindowRanOut() {
        func minutes(type: String) -> Int? {
            ClaudeLimitMessage.sample(
                object: ["quotaLimits": ["status": "rejected", "rateLimitType": type]],
                type: "assistant", ts: Date(), sessionID: "s")?.windowMinutes
        }
        XCTAssertEqual(minutes(type: "five_hour"), 300)
        XCTAssertEqual(minutes(type: "seven_day"), 10080)
        XCTAssertEqual(minutes(type: "seven_day_opus"), 10080)
        XCTAssertNil(minutes(type: "overage"))
        for (text, expected) in [
            ("5-hour limit reached ∙ resets 3pm (UTC)", 300), (
                "Weekly limit reached ∙ resets 3pm (UTC)",
                10080),
            ("Claude usage limit reached", nil)
        ] {
            XCTAssertEqual(
                ClaudeLimitMessage.sample(text: text, ts: Date(), sessionID: "s")?.windowMinutes, expected,
                text)
        }
    }

    /// A weekly limit that still runs is not hidden behind a later five-hour one.
    func testTheNewestLimitOfEachLengthIsKept() throws {
        let store = try EventStore()
        let now = date("2026-12-22T12:00:00Z")
        func limit(_ minutes: Int?, hoursAgo: Double) -> QuotaSample {
            QuotaSample(
                agent: .claudeCode, sessionID: "s", ts: now.addingTimeInterval(-hoursAgo * 3600),
                window: .limit,
                usedPercent: nil, windowMinutes: minutes, resetsAt: nil, source: .claudeLimitMessage)
        }
        try store.insertQuota([
            limit(300, hoursAgo: 1), limit(300, hoursAgo: 30), limit(10080, hoursAgo: 5), limit(
                nil,
                hoursAgo: 9)
        ])
        XCTAssertEqual(
            try store.latestQuota(agent: .claudeCode),
            [limit(300, hoursAgo: 1), limit(10080, hoursAgo: 5)])
        try store.insertQuota([limit(nil, hoursAgo: 0.5)])
        XCTAssertEqual(try store.latestQuota(agent: .claudeCode).map(\.windowMinutes), [nil, 300, 10080])
    }

    /// A plan with two windows gave way to one with a single window: the weekly
    /// window of the old plan is gone, whatever its reset time says.
    func testAWindowOfAnEarlierPlanIsNotShown() throws {
        let store = try EventStore()
        let now = date("2026-12-22T12:00:00Z")
        func reading(_ window: QuotaSample.Window, _ minutes: Int, hoursAgo: Double) -> QuotaSample {
            QuotaSample(
                agent: .codex, sessionID: "c", ts: now.addingTimeInterval(-hoursAgo * 3600), window: window,
                usedPercent: 80, windowMinutes: minutes, resetsAt: now.addingTimeInterval(86400),
                source: .codexRateLimits)
        }
        try store.insertQuota([reading(.primary, 300, hoursAgo: 3), reading(.secondary, 10080, hoursAgo: 3)])
        XCTAssertEqual(try store.latestQuota(agent: .codex).count, 2)
        try store.insertQuota([reading(.primary, 43200, hoursAgo: 1)])
        XCTAssertEqual(try store.latestQuota(agent: .codex), [reading(.primary, 43200, hoursAgo: 1)])
    }

    func testNoRecordsMeansNoQuota() throws {
        let store = try EventStore()
        XCTAssertEqual(try store.latestQuota(agent: .codex), [])
        XCTAssertEqual(try store.latestQuota(agent: .claudeCode), [])
        XCTAssertEqual(try store.limitHits(since: .distantPast), 0)
    }

    func testStoredSamplesKeepTheLatestPerWindowAndNeverDuplicate() throws {
        let store = try EventStore()
        let result = try CodexParser().parse(file: fixture("codex/rate-limits.jsonl"))
        try store.insertQuota(result.quota)
        try store.insertQuota(result.quota) // a rescan
        let latest = try store.latestQuota(agent: .codex)
        XCTAssertEqual(latest.map(\.window), [.primary, .secondary])
        XCTAssertEqual(latest[0].usedPercent, 55.5)
        XCTAssertEqual(latest[0].ts, date("2026-11-25T09:30:00Z"))
        XCTAssertEqual(latest[1].usedPercent, 11.0)
        XCTAssertEqual(try store.latestQuota(agent: .claudeCode), [])
    }

    func testLimitHitsThisWeek() throws {
        let store = try EventStore()
        let now = date("2026-11-25T12:00:00Z")
        func hit(_ ts: Date) -> QuotaSample {
            QuotaSample(
                agent: .claudeCode, sessionID: "s", ts: ts, window: .limit, usedPercent: nil,
                windowMinutes: nil, resetsAt: nil, source: .claudeLimitMessage)
        }
        func codex(_ ts: Date, percent: Double, resets: Date) -> QuotaSample {
            QuotaSample(
                agent: .codex, sessionID: "c", ts: ts, window: .primary, usedPercent: percent,
                windowMinutes: 300, resetsAt: resets, source: .codexRateLimits)
        }
        try store.insertQuota([
            hit(now.addingTimeInterval(-3600)),
            hit(now.addingTimeInterval(-2 * 86400)),
            hit(now.addingTimeInterval(-9 * 86400)), // last week: not counted
            // One Codex window pinned at 100% across many records is one hit.
            codex(now.addingTimeInterval(-600), percent: 100, resets: now.addingTimeInterval(3000)),
            codex(now.addingTimeInterval(-500), percent: 100, resets: now.addingTimeInterval(3001)),
            codex(now.addingTimeInterval(-400), percent: 99, resets: now.addingTimeInterval(3002))
        ])
        XCTAssertEqual(try store.limitHits(since: now.addingTimeInterval(-7 * 86400)), 3)
        XCTAssertEqual(try store.limitHits(since: now.addingTimeInterval(-86400)), 2)
    }

    func testScannerStoresSamplesAndRescanDoesNotDuplicate() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("trailwarden-quota-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.copyItem(
            at: fixture("claude/usage-limit.jsonl"), to: directory.appendingPathComponent("s.jsonl"))
        let store = try EventStore()
        let scanner = TranscriptScanner(store: store, redactor: Redactor(level: .normal))
        let roots = [ScanRoot(directory: directory, parser: ClaudeCodeParser())]
        _ = try scanner.scan(roots: roots)
        _ = try scanner.scan(roots: roots)
        XCTAssertEqual(try store.limitHits(since: .distantPast), 2)
        XCTAssertEqual(try store.latestQuota(agent: .claudeCode).count, 1)
    }

    func testRepeatedLimitMessagesWithTheSameResetAreOneHit() throws {
        let store = try EventStore()
        let now = date("2026-11-25T12:00:00Z")
        let reset = now.addingTimeInterval(7200)
        // Five prompts tried while limited: one episode.
        try store.insertQuota((0 ..< 5).map { index in
            QuotaSample(
                agent: .claudeCode, sessionID: "s", ts: now.addingTimeInterval(Double(index) * 60),
                window: .limit, usedPercent: nil, windowMinutes: nil, resetsAt: reset,
                source: .claudeLimitMessage)
        })
        XCTAssertEqual(try store.limitHits(since: now.addingTimeInterval(-86400)), 1)
    }

    func testQuotaFollowsEventRetention() throws {
        let store = try EventStore()
        let now = date("2026-11-25T12:00:00Z")
        func sample(_ daysAgo: Double) -> QuotaSample {
            QuotaSample(
                agent: .claudeCode, sessionID: "s", ts: now.addingTimeInterval(-daysAgo * 86400),
                window: .limit, usedPercent: nil, windowMinutes: nil, resetsAt: nil,
                source: .claudeLimitMessage)
        }
        try store.insertQuota([sample(120), sample(10)])
        // No events at all: quota is pruned anyway.
        try store.prune(eventsOlderThanDays: 90, now: now)
        XCTAssertEqual(try store.limitHits(since: .distantPast), 1)
    }

    func testStaleWindowsAreNotCurrent() {
        let now = date("2026-11-25T12:00:00Z")
        func sample(_ window: QuotaSample.Window, used: Double?, resets: Date?) -> QuotaSample {
            QuotaSample(
                agent: .codex, sessionID: nil, ts: now.addingTimeInterval(-86400), window: window,
                usedPercent: used, windowMinutes: nil, resetsAt: resets, source: .codexRateLimits)
        }
        let fresh = sample(.secondary, used: 10, resets: now.addingTimeInterval(60))
        let samples = [
            sample(.primary, used: 95, resets: now.addingTimeInterval(-60)), // refilled since
            fresh,
            sample(.limit, used: nil, resets: nil)
        ]
        XCTAssertEqual(samples.current(at: now), [fresh])
    }

    /// `NSNumber` 0 and 1 pass for a `Bool` in Swift; an allowance hardly touched
    /// was stored without its percentage.
    func testZeroAndOnePercentAreReadings() {
        for used in [0.0, 1.0] {
            let payload = try? JSONSerialization.jsonObject(with: Data("""
            {"rate_limits":{"primary":{"used_percent":\(used),"window_minutes":43200,"resets_at":1799959622},
             "secondary":null}}
            """.utf8)) as? [String: Any]
            let samples = CodexRateLimits.samples(payload: payload ?? [:], ts: Date(), sessionID: "s")
            XCTAssertEqual(samples.map(\.usedPercent), [used])
            XCTAssertEqual(samples.map(\.windowMinutes), [43200])
        }
        let flag = CodexRateLimits.samples(
            payload: ["rate_limits": ["primary": ["used_percent": true, "resets_at": 1_799_959_622]]],
            ts: Date(), sessionID: "s")
        XCTAssertEqual(flag.map(\.usedPercent), [nil], "a flag is no percentage")
    }

    /// Named by its length: a free Codex plan reports one window of thirty days,
    /// as the first.
    func testAWindowIsShortByItsLength() {
        func window(_ window: QuotaSample.Window, _ minutes: Int?) -> QuotaSample {
            QuotaSample(
                agent: .codex, sessionID: nil, ts: Date(), window: window, usedPercent: 1,
                windowMinutes: minutes, resetsAt: nil, source: .codexRateLimits)
        }
        XCTAssertTrue(window(.primary, 300).isShortWindow)
        XCTAssertFalse(window(.primary, 43200).isShortWindow)
        XCTAssertFalse(window(.secondary, 10080).isShortWindow)
        XCTAssertTrue(window(.primary, nil).isShortWindow)
        XCTAssertFalse(window(.secondary, nil).isShortWindow)
    }

    /// The card's rows: a Claude limit message older than a week says nothing
    /// about now, nor does a Codex window that has been refilled since.
    func testOldReadingsAreHidden() {
        let now = date("2026-11-25T12:00:00Z")
        func limit(daysAgo: Double) -> QuotaSample {
            QuotaSample(
                agent: .claudeCode, sessionID: nil, ts: now.addingTimeInterval(-daysAgo * 86400),
                window: .limit,
                usedPercent: nil, windowMinutes: nil, resetsAt: nil, source: .claudeLimitMessage)
        }
        func window(
            _ window: QuotaSample.Window,
            daysAgo: Double,
            minutes: Int?,
            resetsIn: Double?) -> QuotaSample
        {
            QuotaSample(
                agent: .codex, sessionID: nil, ts: now.addingTimeInterval(-daysAgo * 86400), window: window,
                usedPercent: 100, windowMinutes: minutes,
                resetsAt: resetsIn.map { now.addingTimeInterval($0 * 86400) }, source: .codexRateLimits)
        }
        let recent = limit(daysAgo: 6.9)
        let running = window(.primary, daysAgo: 7, minutes: 43200, resetsIn: 23)
        let undated = window(.primary, daysAgo: 7, minutes: 43200, resetsIn: nil)
        let unknown = window(.primary, daysAgo: 7, minutes: nil, resetsIn: nil)
        XCTAssertEqual(
            [
                limit(daysAgo: 7.1), recent, running, undated, unknown,
                window(.secondary, daysAgo: 42, minutes: 10080, resetsIn: -37),
                window(.primary, daysAgo: 1, minutes: 300, resetsIn: nil)
            ].withoutOldReadings(at: now),
            [recent, running, undated, unknown])
    }
}
