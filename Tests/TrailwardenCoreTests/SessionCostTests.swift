// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

@testable import TrailwardenCore
import XCTest

/// The "≈ API equivalent" of a session or a project: the stored token counts
/// priced with the same `PriceTable` the usage screen uses, nothing more.
final class SessionCostTests: XCTestCase {
    private let prices = PriceTable(asOf: "2026-11-20", prices: [
        "model-a": ModelPrice(input: 2, output: 10, cacheRead: 0.5, cacheWrite: 3)
    ])
    private let base = Date(timeIntervalSince1970: 1_795_000_000)

    private func tokenEvent(
        _ id: String, session: String, cwd: String?, model: String, input: Int, output: Int,
        at offset: TimeInterval = 0, agent: Agent = .claudeCode) -> Event
    {
        Event(
            id: id, ts: base.addingTimeInterval(offset), agent: agent, sessionId: session,
            kind: .tokenUsage, cwd: cwd, preview: "tokens",
            usage: TokenCount(model: model, input: input, output: output))
    }

    func testSessionCostUsesPriceTable() throws {
        let store = try EventStore()
        try store.insert(events: [
            tokenEvent(
                "e1",
                session: "s1",
                cwd: "/tmp/p",
                model: "model-a",
                input: 1_000_000,
                output: 200_000),
            tokenEvent(
                "e2",
                session: "s1",
                cwd: "/tmp/p",
                model: "model-a",
                input: 0,
                output: 300_000,
                at: 1),
            tokenEvent("e3", session: "s2", cwd: "/tmp/p", model: "model-a", input: 5_000_000, output: 0)
        ])
        let cost = try XCTUnwrap(SessionCost.estimate(sessionID: "s1", in: store, prices: prices))
        // 1M in at $2 + 500k out at $10.
        XCTAssertEqual(cost.dollars, 7.0, accuracy: 1e-9)
        XCTAssertEqual(cost.pricedTokens, 1_500_000)
        XCTAssertEqual(cost.unpricedTokens, 0)
        XCTAssertNil(try SessionCost.estimate(sessionID: "nope", in: store, prices: prices))
    }

    func testUnknownModelIsUnpricedNotZeroDollars() throws {
        let store = try EventStore()
        try store.insert(events: [
            tokenEvent("e1", session: "s1", cwd: nil, model: "mystery", input: 10, output: 5)
        ])
        let cost = try XCTUnwrap(SessionCost.estimate(sessionID: "s1", in: store, prices: prices))
        XCTAssertEqual(cost.dollars, 0)
        XCTAssertEqual(cost.unpricedModels, ["mystery"])
    }

    func testCostByProject() throws {
        let store = try EventStore()
        try store.insert(events: [
            tokenEvent("a1", session: "s1", cwd: "/tmp/alpha", model: "model-a", input: 1_000_000, output: 0),
            tokenEvent("a2", session: "s2", cwd: "/tmp/alpha", model: "model-a", input: 1_000_000, output: 0),
            tokenEvent("b1", session: "s3", cwd: "/tmp/beta", model: "model-a", input: 0, output: 1_000_000),
            tokenEvent(
                "old",
                session: "s4",
                cwd: "/tmp/beta",
                model: "model-a",
                input: 9_000_000,
                output: 0,
                at: -90 * 86400)
        ])
        let rows = try SessionCost.byProject(
            since: base.addingTimeInterval(-86400),
            in: store,
            prices: prices)
        XCTAssertEqual(rows.map(\.project), ["/tmp/beta", "/tmp/alpha"], "most expensive first")
        XCTAssertEqual(rows[0].cost.dollars, 10.0, accuracy: 1e-9)
        XCTAssertEqual(rows[1].cost.dollars, 4.0, accuracy: 1e-9)
    }

    func testDailyTokensByAgent() throws {
        let store = try EventStore()
        try store.insert(events: [
            tokenEvent("c1", session: "s1", cwd: nil, model: "model-a", input: 100, output: 50),
            tokenEvent("x1", session: "s2", cwd: nil, model: "model-a", input: 10, output: 5, agent: .codex)
        ])
        let rows = try store.dailyTokensByAgent(since: base.addingTimeInterval(-86400))
        XCTAssertEqual(rows.count, 2)
        XCTAssertEqual(rows.first { $0.agent == .claudeCode }?.tokens, 150)
        XCTAssertEqual(rows.first { $0.agent == .codex }?.tokens, 15)
    }
}
