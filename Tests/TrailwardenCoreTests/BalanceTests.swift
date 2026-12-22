// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

@testable import TrailwardenCore
import XCTest

/// The answers are the examples of each service's documentation.
final class BalanceTests: XCTestCase {
    private func figures(
        _ service: BalanceService,
        _ body: String,
        status: Int = 200) throws -> [BalanceFigure]
    {
        try service.figures(status: status, body: Data(body.utf8))
    }

    private func date(_ text: String) throws -> Date {
        try XCTUnwrap(ISO8601DateFormatter().date(from: text))
    }

    private func assertProblem(
        _ problem: BalanceProblem, _ service: BalanceService, _ body: String, status: Int = 200,
        line: UInt = #line)
    {
        XCTAssertThrowsError(try figures(service, body, status: status), line: line) {
            XCTAssertEqual($0 as? BalanceProblem, problem, line: line)
        }
    }

    func testOpencodeGoHasThreeWindows() throws {
        let body = #"""
        {"usage": {"rolling": {"status": "ok", "percent": 30, "resetsAt": "2026-12-22T15:00:00Z"},
                   "weekly": {"status": "ok", "percent": 0, "resetsAt": "2026-12-28T00:00:00.000Z"},
                   "monthly": {"status": "rate-limited", "percent": 100, "resetsAt": null}}}
        """#
        XCTAssertEqual(try figures(.opencodeGo, body), try [
            .window(minutes: 300, usedPercent: 30, resetsAt: date("2026-12-22T15:00:00Z")),
            .window(minutes: 10080, usedPercent: 0, resetsAt: date("2026-12-28T00:00:00Z")),
            .window(minutes: 43200, usedPercent: 100, resetsAt: nil)
        ])
    }

    func testBalances() throws {
        XCTAssertEqual(try figures(.deepSeek, #"""
        {"is_available": true, "balance_infos": [
          {"currency": "CNY", "total_balance": "110.00", "granted_balance": "10.00", "topped_up_balance": "100.00"},
          {"currency": "USD", "total_balance": "0.00", "granted_balance": "0.00", "topped_up_balance": "0.00"}]}
        """#), [.money(amount: 110, currency: "CNY"), .money(amount: 0, currency: "USD")])
        XCTAssertEqual(
            try figures(.openRouter, #"{"data": {"total_credits": 100.5, "total_usage": 25.5}}"#),
            [.money(amount: 75, currency: "USD")])
        XCTAssertEqual(
            try figures(
                .kimi,
                #"{"code": 0, "data": {"available_balance": 49.5, "voucher_balance": 46.5}, "status": true}"#),
            [.money(amount: 49.5, currency: "USD")])
        XCTAssertEqual(
            try figures(.novita, #"{"availableBalance": "1000000", "cashBalance": "800000"}"#),
            [.money(amount: 100, currency: "USD")], "the figure is in ten-thousandths of a dollar")
    }

    func testVercelAddsTheWindowOfATokenPass() throws {
        XCTAssertEqual(
            try figures(.vercel, #"{"balance": "95.50", "token_pass": null, "total_used": "4.50"}"#),
            [.money(amount: 95.5, currency: "USD")])
        XCTAssertEqual(try figures(.vercel, #"""
        {"balance": "0", "token_pass": {"remaining": "3", "resets_at": "2027-01-01T00:00:00Z",
          "window": {"limit": "1", "used": "0.25", "started_at": null, "resets_at": "2026-12-22T15:00:00Z"}}}
        """#), try [
            .money(amount: 0, currency: "USD"),
            .window(minutes: 300, usedPercent: 25, resetsAt: date("2026-12-22T15:00:00Z"))
        ])
    }

    func testMiniMaxWritesPercentAsTextAndHidesErrorsInside() throws {
        func body(weekly: Int = 1, code: Int = 0) -> String {
            #"""
            {"model_remains": [{"model_name": "general",
              "current_interval_used_percent": "8%", "current_interval_total_percent": "100%",
              "current_interval_status": 1, "end_time": 1796731215000,
              "current_weekly_used_percent": "19%", "current_weekly_total_percent": "100%",
              "current_weekly_status": \#(weekly), "weekly_end_time": 1797274352000}],
             "base_resp": {"status_code": \#(code), "status_msg": ""}}
            """#
        }
        XCTAssertEqual(try figures(.miniMax, body()), [
            .window(minutes: 300, usedPercent: 8, resetsAt: Date(timeIntervalSince1970: 1_796_731_215)),
            .window(minutes: 10080, usedPercent: 19, resetsAt: Date(timeIntervalSince1970: 1_797_274_352))
        ])
        XCTAssertEqual(
            try figures(.miniMax, body(weekly: 3)).count,
            1,
            "a window without a limit is not shown")
        assertProblem(.badKey, .miniMax, body(code: 1016))
        assertProblem(.noAccess, .miniMax, body(code: 1003))
    }

    func testSyntheticCountsRequests() throws {
        XCTAssertEqual(
            try figures(
                .synthetic,
                #"{"subscription": {"limit": 200, "requests": 50, "renewsAt": "2026-12-22T15:00:00.000Z"}}"#),
            try [.window(minutes: nil, usedPercent: 25, resetsAt: date("2026-12-22T15:00:00Z"))])
        assertProblem(.unreadable, .synthetic, #"{"subscription": {"limit": 0, "requests": 0}}"#)
    }

    func testEveryServiceSaysWhatIsWrong() {
        for service in BalanceService.allCases {
            assertProblem(.badKey, service, "{}", status: 401)
            assertProblem(.noAccess, service, "{}", status: 403)
            assertProblem(.unreachable, service, "{}", status: 503)
            assertProblem(.unreadable, service, "{}", status: 302)
            assertProblem(.unreadable, service, "<html>")
            assertProblem(.unreadable, service, "{}")
            assertProblem(.unreadable, service, "[]")
            assertProblem(
                .unreadable,
                service,
                #"{"balance": "a lot", "data": 3, "usage": [], "balance_infos": {}}"#)
        }
    }

    func testAKeyGoesToOneEncryptedAddressOnly() {
        var hosts: Set<String> = []
        for service in BalanceService.allCases {
            for url in [service.endpoint, service.keyPage] {
                XCTAssertEqual(url.scheme, "https", service.name)
                XCTAssertNil(url.query, service.name)
                XCTAssertNil(url.user, service.name)
            }
            XCTAssertTrue(hosts.insert(service.endpoint.host ?? "").inserted, service.name)
        }
    }

    func testAPastedKeyIsCleanedOrRefused() {
        let key = "sk-" + String(repeating: "a", count: 32)
        XCTAssertEqual(BalanceService.cleaned(key: "  \(key)\n"), key)
        for wrong in [
            "",
            "short",
            key + "\r\nX-Other: 1",
            key + " b",
            key + "ü",
            String(repeating: "a", count: 600)
        ] {
            XCTAssertNil(BalanceService.cleaned(key: wrong), wrong)
        }
    }

    // MARK: - Log

    private func log(_ amounts: [(day: Double, amount: Double)]) -> BalanceLog {
        var log = BalanceLog()
        for item in amounts {
            log.add(BalanceReading(
                service: .deepSeek,
                readAt: Date(timeIntervalSince1970: 1_790_000_000 + item.day * 86400),
                figures: [.money(amount: item.amount, currency: "USD")]))
        }
        return log
    }

    private func daysLeft(_ amounts: [(day: Double, amount: Double)]) -> Double? {
        let log = log(amounts)
        guard let last = log.latest(.deepSeek) else { return nil }
        return log.runsOut(.deepSeek, currency: "USD").map { $0.timeIntervalSince(last.readAt) / 86400 }
    }

    func testABalanceLastsAsLongAsItsReadingsSay() throws {
        XCTAssertEqual(try XCTUnwrap(daysLeft([(0, 20), (2, 16), (4, 12)])), 6, accuracy: 0.001)
        XCTAssertEqual(
            try XCTUnwrap(daysLeft([(0, 4), (2, 2), (3, 22), (4, 21)])), 21, accuracy: 0.001,
            "3 dollars in 3 days; the day money was added is left out")
        XCTAssertEqual(
            try XCTUnwrap(daysLeft([(-60, 500), (0, 20), (4, 12)])), 6, accuracy: 0.001,
            "a reading of two months ago says nothing about now")
        XCTAssertNil(daysLeft([(0, 20)]))
        XCTAssertNil(daysLeft([(0, 20), (0.5, 10)]), "half a day is no pace")
        XCTAssertNil(daysLeft([(0, 20), (4, 20)]), "nothing spent")
        XCTAssertNil(daysLeft([(0, 1000), (4, 999)]), "years away")
        XCTAssertNil(daysLeft([(0, 4), (4, 0)]), "already empty")
    }

    func testTheLogIsPrivateBoundedAndForgets() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("balances-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        var log = log((0 ..< 70).map { (Double($0), 100) })
        log.add(BalanceReading(
            service: .kimi, readAt: Date(timeIntervalSince1970: 1_790_000_000),
            figures: [.window(minutes: 300, usedPercent: 4, resetsAt: nil)]))
        XCTAssertEqual(log.readings.count, BalanceLog.keptPerService + 1)
        XCTAssertEqual(log.latest(.deepSeek)?.readAt, Date(timeIntervalSince1970: 1_790_000_000 + 69 * 86400))

        try log.save(to: url)
        let mode = try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int
        XCTAssertEqual(mode, 0o600)
        XCTAssertEqual(BalanceLog.load(url), log)

        log.forget(.deepSeek)
        XCTAssertEqual(log.readings.map(\.service), [.kimi])
        try Data("{".utf8).write(to: url)
        XCTAssertEqual(BalanceLog.load(url), BalanceLog(), "a broken log is an empty one")
    }
}
