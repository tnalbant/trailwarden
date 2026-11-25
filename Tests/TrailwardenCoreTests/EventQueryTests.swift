// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

@testable import TrailwardenCore
import XCTest

final class EventQueryTests: XCTestCase {
    private var store: EventStore!

    override func setUpWithError() throws {
        store = try EventStore(inMemory: true)
    }

    private func event(
        id: String,
        agent: Agent = .claudeCode,
        secondsFromEpoch: TimeInterval,
        severity: Severity? = nil) -> Event
    {
        Event(
            id: id,
            ts: Date(timeIntervalSince1970: secondsFromEpoch),
            agent: agent,
            sessionId: "s-\(agent.rawValue)",
            kind: .toolCall,
            tool: "Bash",
            command: "cmd \(id)",
            paths: [],
            preview: "cmd \(id)",
            risk: severity.map { [RiskHit(ruleId: "R1", severity: $0, message: "m")] } ?? [],
            rawJSON: nil)
    }

    private func seed() throws {
        try store.insert(events: [
            event(id: "old-critical", secondsFromEpoch: 1000, severity: .critical),
            event(id: "mid-warn", secondsFromEpoch: 2000, severity: .warn),
            event(id: "new-info", secondsFromEpoch: 3000, severity: .info),
            event(id: "newest-clean", secondsFromEpoch: 4000),
            event(id: "codex-warn", agent: .codex, secondsFromEpoch: 3500, severity: .warn)
        ])
    }

    func testSinceFilter() throws {
        try seed()
        let events = try store.events(matching: EventQuery(since: Date(timeIntervalSince1970: 2500)))
        XCTAssertEqual(events.map(\.id), ["newest-clean", "codex-warn", "new-info"])
    }

    func testAgentFilter() throws {
        try seed()
        let events = try store.events(matching: EventQuery(agents: [.codex]))
        XCTAssertEqual(events.map(\.id), ["codex-warn"])
    }

    func testSeverityFilterUsesRankNotAlphabeticalOrder() throws {
        try seed()

        let warnOrWorse = try store.events(matching: EventQuery(minimumSeverity: .warn))
        XCTAssertEqual(Set(warnOrWorse.map(\.id)), ["old-critical", "mid-warn", "codex-warn"])
        XCTAssertFalse(warnOrWorse.contains { $0.id == "new-info" }, "info is below warn")

        let criticalOnly = try store.events(matching: EventQuery(minimumSeverity: .critical))
        XCTAssertEqual(criticalOnly.map(\.id), ["old-critical"])
    }

    func testOnlyFindingsFilter() throws {
        try seed()
        let findings = try store.events(matching: EventQuery(onlyFindings: true))
        XCTAssertEqual(findings.count, 4)
        XCTAssertFalse(findings.contains { $0.id == "newest-clean" })
    }

    func testLimit() throws {
        try seed()
        let events = try store.events(matching: EventQuery(limit: 2))
        XCTAssertEqual(events.map(\.id), ["newest-clean", "codex-warn"])
    }

    func testResultsAreNewestFirst() throws {
        try seed()
        let events = try store.events(matching: EventQuery())
        XCTAssertEqual(events.map(\.ts), events.map(\.ts).sorted(by: >))
    }

    /// Whether an event can be in a query's results at all, judged on the
    /// structural filters only; a reveal stops asking for more pages when not.
    func testCouldIncludeChecksStructuralFilters() {
        let edit = Event(
            id: "e", ts: Date(timeIntervalSince1970: 1_800_000_000), agent: .codex, sessionId: "s1",
            kind: .toolCall, tool: "Bash")
        let token = Event(
            id: "t", ts: Date(timeIntervalSince1970: 1_800_000_000), agent: .codex, sessionId: "s1",
            kind: .tokenUsage)
        var query = EventQuery(sessionIDs: ["s1"], excludedKinds: [.tokenUsage, .sessionStart])
        XCTAssertTrue(query.couldInclude(edit))
        XCTAssertFalse(query.couldInclude(token), "an excluded kind")
        query.sessionIDs = ["s2"]
        XCTAssertFalse(query.couldInclude(edit), "another session")
        query.sessionIDs = nil
        query.agents = [.claudeCode]
        XCTAssertFalse(query.couldInclude(edit), "another agent")
        query.agents = nil
        query.since = Date(timeIntervalSince1970: 1_800_000_001)
        XCTAssertFalse(query.couldInclude(edit), "before the window")
        query.since = nil
        query.until = Date(timeIntervalSince1970: 1_799_999_999)
        XCTAssertFalse(query.couldInclude(edit), "after the window")
        query.until = nil
        query.onlyFindings = true
        XCTAssertFalse(query.couldInclude(edit), "no active hit")
    }
}
