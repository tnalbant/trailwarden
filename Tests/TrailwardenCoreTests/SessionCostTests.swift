// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

@testable import TrailwardenCore
import XCTest

/// The "≈ API equivalent" of a session: the stored token counts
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
}
