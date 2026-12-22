// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

@testable import TrailwardenCore
import XCTest

/// Usage keeps the price of its own day when a price changes.
final class PriceScheduleTests: XCTestCase {
    private let million = TokenCount(input: 1_000_000)

    private func table(_ models: String) throws -> PriceTable {
        try PriceTable(PriceList.decode(Data(#"{"asOf": "2026-06-01", "models": {\#(models)}}"#.utf8)))
    }

    private func date(_ text: String) throws -> Date {
        try XCTUnwrap(ISO8601DateFormatter().date(from: text))
    }

    private func event(_ time: String, session: String = "s", input: Int = 1_000_000) throws -> Event {
        try Event(
            id: "\(session)-\(time)",
            ts: date(time),
            agent: .codex,
            sessionId: session,
            kind: .tokenUsage,
            usage: TokenCount(model: "model-a", input: input))
    }

    func testAPriceChangeLeavesEarlierUsageAlone() throws {
        let usage = try EventStore.modelUsage(of: [
            event("2026-04-01T12:00:00Z"),
            event("2026-04-30T23:59:59Z"),
            event("2026-05-01T00:00:00Z")
        ])
        XCTAssertEqual(usage.count, 1, "one row per model, whatever its prices did")
        XCTAssertEqual(usage.first?.tokens.input, 3_000_000)

        let before = try table(#""model-a": {"input": 2, "output": 2}"#)
        XCTAssertEqual(before.estimate(usage).dollars, 6, accuracy: 1e-9)

        let after = try table(#"""
        "model-a": {"input": 5, "output": 5, "history": [
          {"from": "2026-03-01", "input": 2, "output": 2},
          {"from": "2026-05-01", "input": 5, "output": 5}]}
        """#)
        XCTAssertEqual(after.estimate(usage).dollars, 2 + 2 + 5, accuracy: 1e-9)
        XCTAssertEqual(after.costByAgent(usage).first?.dollars ?? 0, 9, accuracy: 1e-9)
        XCTAssertEqual(
            try after.cost(of: XCTUnwrap(usage.first)) ?? 0, 9, accuracy: 1e-9,
            "the row of a model says what the total says")
    }

    func testAnAnnouncedPriceStartsOnItsDay() throws {
        let schedule = try XCTUnwrap(table(#"""
        "model-a": {"input": 1, "output": 1, "history": [
          {"from": "2026-05-01", "input": 1, "output": 1},
          {"from": "2027-01-01", "input": 3, "output": 3}]}
        """#).schedule(for: "model-a"))
        XCTAssertEqual(
            try schedule.price(at: date("2020-01-01T00:00:00Z")).input,
            1,
            "the oldest also covers before")
        XCTAssertEqual(try schedule.price(at: date("2026-12-31T23:59:59Z")).input, 1)
        XCTAssertEqual(try schedule.price(at: date("2027-01-01T00:00:00Z")).input, 3)
    }

    func testPeakHoursAreWeekdaysInUTC() throws {
        let table =
            try table(#""model-a": {"input": 4, "output": 8, "offPeak": 0.5, "peakHours": [1, 2, 3]}"#)
        let schedule = try XCTUnwrap(table.schedule(for: "model-a"))
        // 21 December 2026 is a Monday.
        XCTAssertEqual(try schedule.price(at: date("2026-12-21T00:59:59Z")).input, 2)
        XCTAssertEqual(try schedule.price(at: date("2026-12-21T01:00:00Z")).input, 4)
        XCTAssertEqual(try schedule.price(at: date("2026-12-21T03:59:59Z")).output, 8)
        XCTAssertEqual(try schedule.price(at: date("2026-12-21T04:00:00Z")).output, 4)
        XCTAssertEqual(try schedule.price(at: date("2026-12-20T02:00:00Z")).input, 2, "Sunday")
        XCTAssertEqual(try schedule.price(at: date("2026-12-26T02:00:00Z")).input, 2, "Saturday")
        XCTAssertEqual(table.price(for: "model-a")?.input, 4, "the list shows the full rate")

        let usage = try EventStore.modelUsage(of: [
            event("2026-12-21T02:30:00Z"),
            event("2026-12-21T12:00:00Z")
        ])
        XCTAssertEqual(table.estimate(usage).dollars, 4 + 2, accuracy: 1e-9)
    }

    func testTheReadersOwnPriceHasNoDates() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("own-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        try PriceTable.setUserPrice(
            ModelPrice(input: 7, output: 7, cacheRead: 0, cacheWrite: 0), for: "deepseek-v4-pro", at: url)
        let table = PriceTable.load(user: url, published: nil).table
        for day in ["2026-05-01T02:00:00Z", "2026-12-21T02:00:00Z", "2026-12-21T12:00:00Z"] {
            XCTAssertEqual(try table.schedule(for: "deepseek-v4-pro")?.price(at: date(day)).input, 7, day)
        }
    }

    /// Rates checked against the providers' own pages of those days.
    func testTheBuiltInListKnowsPastPrices() throws {
        let table = PriceTable.builtIn
        func input(_ model: String, _ time: String) throws -> Double? {
            try table.schedule(for: model)?.price(at: date(time)).input
        }
        XCTAssertEqual(try input("deepseek-v4-flash", "2026-06-01T12:00:00Z"), 0.14)
        XCTAssertEqual(try input("deepseek-v4-flash", "2026-12-20T12:00:00Z"), 0.15)
        XCTAssertEqual(try input("gpt-5.6-sol", "2026-08-21T12:00:00Z"), 5)
        XCTAssertEqual(try input("gpt-5.6-sol", "2026-10-01T12:00:00Z"), 4)
        XCTAssertEqual(try input("gpt-5.6-sol", "2026-12-02T12:00:00Z"), 5)
        XCTAssertEqual(try input("gemini-3.8-flash", "2026-12-22T12:00:00Z"), 0.75)
        XCTAssertEqual(try input("gemini-3.8-flash", "2027-01-01T12:00:00Z"), 1.5)
    }

    func testAHistoryThatCannotBeRightIsRefused() {
        for broken in [
            #""m": {"input": 1, "history": []}"#,
            #""m": {"input": 1, "history": [{"from": "2026-5-1", "input": 1}]}"#,
            #""m": {"input": 1, "history": [{"from": "2026-05-01", "input": 1}, {"from": "2025-06-01", "input": 2}]}"#,
            #""m": {"input": 1, "history": [{"from": "2026-05-01", "input": 1}, {"from": "2026-05-01", "input": 2}]}"#,
            #""m": {"input": 1, "history": [{"from": "2026-05-01", "input": -1}]}"#,
            #""m": {"input": 1, "offPeak": 0.5}"#,
            #""m": {"input": 1, "offPeak": 2, "peakHours": [1]}"#,
            #""m": {"input": 1, "offPeak": 0.5, "peakHours": [24]}"#
        ] {
            XCTAssertThrowsError(try table(broken), broken)
        }
    }

    func testAFileWithAHistorySurvivesBeingSaved() throws {
        let list = try PriceList.decode(Data(BuiltInPrices.json.utf8))
        XCTAssertEqual(try PriceList.decode(list.encoded()), list)
    }
}
