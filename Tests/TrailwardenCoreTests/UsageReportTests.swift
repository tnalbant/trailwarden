// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

@testable import TrailwardenCore
import XCTest

/// The numbers behind the charts: whole calendar days, and every part of the
/// page adding up to the same total.
final class UsageReportTests: XCTestCase {
    private var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Istanbul")!
        return calendar
    }()

    /// 22 December 2026, 19:30 in Istanbul.
    private let now = ISO8601DateFormatter().date(from: "2026-12-22T16:30:00Z")!

    private func day(_ offset: Int) -> Date {
        calendar.date(byAdding: .day, value: offset, to: calendar.startOfDay(for: now))!
    }

    private func tokens(
        _ id: String,
        _ agent: Agent = .claudeCode,
        at time: Date,
        session: String = "s1",
        cwd: String? = "/Users/demo/dev/aurora",
        model: String? = "model-a",
        input: Int) -> Event
    {
        Event(
            id: id, ts: time, agent: agent, sessionId: session, kind: .tokenUsage, cwd: cwd,
            preview: "tokens", usage: TokenCount(model: model, input: input, output: 0))
    }

    func testAPeriodIsWholeCalendarDaysEndingToday() throws {
        XCTAssertEqual(ReportPeriod.start(days: 7, now: now, calendar: calendar), day(-6))
        XCTAssertEqual(ReportPeriod.start(days: 1, now: now, calendar: calendar), day(0))

        let store = try EventStore(inMemory: true)
        // One count on every day of the last ten, in the evening: counting back
        // 7 × 24 hours from 19:30 would touch eight of them.
        try store.insert(events: (0 ..< 10).map {
            tokens("t\($0)", at: day(-$0).addingTimeInterval(19.75 * 3600 - ($0 == 0 ? 3600 : 0)), input: 100)
        })
        let week = try UsageReport.build(from: store, days: 7, now: now, calendar: calendar)
        XCTAssertEqual(week.activeDays, 7)
        XCTAssertEqual(week.total, 700)
        XCTAssertEqual(week.firstDay, day(-6))
        XCTAssertEqual(week.lastDay, day(0))
        XCTAssertEqual(week.dayCount(calendar: calendar), 7)
    }

    func testTheCardCoversTheSameDays() throws {
        let store = try EventStore(inMemory: true)
        let now = Date()
        let card = try ReportCard.build(from: store, days: 30, now: now)
        XCTAssertEqual(card.since, ReportPeriod.start(days: 30, now: now))
        XCTAssertEqual(card.days, 30)
    }

    func testEveryPartAddsUpToTheTotal() {
        let report = UsageReport(
            events: [
                tokens("1", at: day(0), input: 100),
                tokens("2", at: day(-1), input: 50),
                tokens("3", .codex, at: day(-1), session: "s2", cwd: "/Users/demo/dev/ledger", input: 900),
                tokens(
                    "4",
                    .codex,
                    at: day(-1),
                    session: "s2",
                    cwd: "/Users/demo/dev/ledger",
                    model: "model-b",
                    input: 5)
            ],
            since: day(-6),
            until: now,
            calendar: calendar)
        XCTAssertEqual(report.total, 1055)
        XCTAssertEqual(report.daily.reduce(0) { $0 + $1.tokens }, 1055)
        XCTAssertEqual(report.byModel.reduce(0) { $0 + $1.tokens.processed }, 1055)
        XCTAssertEqual(report.byProject.flatMap(\.models).reduce(0) { $0 + $1.tokens.processed }, 1055)
        XCTAssertEqual(report.activeDays, 2, "two agents on one day are one day")
        XCTAssertEqual(report.agents, [.codex, .claudeCode], "the busiest first")
        XCTAssertEqual(report.daily.map(\.day), [day(-1), day(-1), day(0)])
    }

    func testAllTimeStartsWithTheOldestDayAndIsAWeekAtLeast() {
        let old = UsageReport(
            events: [
                tokens("1", at: day(-200).addingTimeInterval(60), input: 1),
                tokens("2", at: day(0), input: 1)
            ],
            since: nil, until: now, calendar: calendar)
        XCTAssertEqual(old.firstDay, day(-200))
        XCTAssertEqual(old.dayCount(calendar: calendar), 201)

        let fresh = UsageReport(
            events: [tokens("1", at: day(0), input: 1)],
            since: nil,
            until: now,
            calendar: calendar)
        XCTAssertEqual(fresh.dayCount(calendar: calendar), 7, "a single day is no chart")
        XCTAssertEqual(fresh.activeDays, 1)
        XCTAssertTrue(UsageReport.empty(at: now).daily.isEmpty)
    }

    /// The axis follows the length of the period, not how many days had tokens.
    func testTheAxisNamesAFewDaysOfAnyPeriod() {
        for (days, expected) in [(7, 7), (30, 7), (90, 7), (241, 8)] {
            let report = UsageReport(
                events: [], since: day(-(days - 1)), until: now, calendar: calendar)
            let axis = report.axisDays(calendar: calendar)
            XCTAssertEqual(axis.count, expected, "\(days) days")
            XCTAssertEqual(axis, axis.sorted())
            XCTAssertTrue(axis.allSatisfy { $0 >= report.firstDay && $0 <= report.lastDay })
        }
    }

    func testCostByProjectPutsTheSubfoldersOfASessionTogether() throws {
        let prices = PriceTable(asOf: "2026-12-01", prices: [
            "model-a": ModelPrice(input: 2, output: 10, cacheRead: 0, cacheWrite: 0), "model-free": .free
        ])
        let store = try EventStore(inMemory: true)
        let start = Event(
            id: "m", ts: day(0), agent: .claudeCode, sessionId: "s1", kind: .message,
            cwd: "/Users/demo/dev/aurora", preview: "hi")
        try store.insert(events: [
            start,
            tokens("1", at: day(0).addingTimeInterval(1), input: 1_000_000),
            tokens(
                "2",
                at: day(0).addingTimeInterval(2),
                cwd: "/Users/demo/dev/aurora/Sources/App",
                input: 1_000_000),
            tokens("3", at: day(0), session: "s2", cwd: "/Users/demo/dev/ledger", input: 5_000_000),
            tokens("4", at: day(0), session: "s3", cwd: "/Users/demo/dev/free", model: "model-free", input: 9)
        ])
        let report = try UsageReport.build(from: store, days: 7, now: now, calendar: calendar)
        let costs = prices.costByProject(report.byProject)
        XCTAssertEqual(costs.map(\.folder), ["/Users/demo/dev/ledger", "/Users/demo/dev/aurora"])
        XCTAssertEqual(costs.map(\.dollars), [10, 4])
    }
}
