// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

@testable import TrailwardenCore
import XCTest

final class UsageBreakdownTests: XCTestCase {
    private let table = PriceTable(asOf: "2026-01-01", prices: [
        "model-a": ModelPrice(input: 2, output: 10, cacheRead: 0, cacheWrite: 0),
        "model-b": ModelPrice(input: 1, output: 1, cacheRead: 0, cacheWrite: 0),
        "model-free": .free
    ])

    private func usage(_ agent: Agent, _ model: String, input: Int, output: Int = 0) -> ModelUsage {
        ModelUsage(agent: agent, model: model, tokens: TokenCount(input: input, output: output))
    }

    func testTwoModelsOfOneAgentAreSummed() {
        let result = table.costByAgent([
            usage(.claudeCode, "model-a", input: 1_000_000),
            usage(.claudeCode, "model-b", input: 1_000_000, output: 1_000_000)
        ])
        XCTAssertEqual(result.count, 1)
        XCTAssertEqual(result[0].agent, .claudeCode)
        XCTAssertEqual(result[0].dollars, 4, accuracy: 0.000001)
    }

    func testUnpricedAndFreeModelsCountZeroAndDropTheAgent() {
        let result = table.costByAgent([
            usage(.codex, "model-free", input: 5_000_000),
            usage(.gemini, "model-unknown", input: 5_000_000),
            usage(.claudeCode, "model-a", input: 1_000_000)
        ])
        XCTAssertEqual(result.map(\.agent), [.claudeCode])
    }

    func testAgentsKeepTheirFixedOrder() {
        let result = table.costByAgent([
            usage(.gemini, "model-b", input: 1_000_000),
            usage(.claudeCode, "model-b", input: 1_000_000)
        ])
        XCTAssertEqual(result.map(\.agent), Agent.allCases.filter { [.claudeCode, .gemini].contains($0) })
    }

    func testSeverityTotalsSumPerSeverityAndSkipEmptyOnes() {
        var card = ReportCard(since: Date(timeIntervalSince1970: 0), until: Date(timeIntervalSince1970: 1))
        card.rules = [
            ReportCard.RuleCount(ruleId: "R1", severity: .warn, count: 3),
            ReportCard.RuleCount(ruleId: "R2", severity: .warn, count: 2),
            ReportCard.RuleCount(ruleId: "R3", severity: .critical, count: 1)
        ]
        let totals = card.severityTotals
        XCTAssertEqual(totals.map(\.severity), [.critical, .warn])
        XCTAssertEqual(totals.map(\.count), [1, 5])
    }
}
