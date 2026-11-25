// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

@testable import TrailwardenCore
import XCTest

/// The opt-in "session finished" note: only for a long, quiet, unattended
/// session, and at most once for each quiet period.
final class SessionEndedTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_795_000_000)
    private let prices = PriceTable(asOf: "2026-11-20", prices: [
        "model-a": ModelPrice(input: 2, output: 10, cacheRead: 0.5, cacheWrite: 3)
    ])

    private func minutes(_ value: Double) -> TimeInterval {
        value * 60
    }

    /// A session whose first action is `startedAgo` minutes before `now` and whose
    /// last is `quietFor` minutes before it, with `actions` tool calls between.
    /// Every fifth call is an edit of a file; the rest are shell commands.
    private func session(
        _ id: String,
        startedAgo: Double,
        quietFor: Double,
        actions: Int,
        userAt: [Double] = [],
        agent: Agent = .codex,
        risk: [RiskHit] = []) -> [Event]
    {
        let first = now.addingTimeInterval(-minutes(startedAgo))
        let last = now.addingTimeInterval(-minutes(quietFor))
        var events: [Event] = []
        for index in 0 ..< actions {
            let fraction = actions > 1 ? Double(index) / Double(actions - 1) : 0
            let ts = first.addingTimeInterval(last.timeIntervalSince(first) * fraction)
            let edit = index % 5 == 4
            events.append(Event(
                id: "\(id)-a\(index)", ts: ts, agent: agent, sessionId: id, kind: .toolCall,
                cwd: "/tmp/p", tool: edit ? "Edit" : "Bash", command: edit ? nil : "echo \(index)",
                paths: edit ? ["/tmp/p/file\(index).swift"] : [],
                preview: "step", risk: index == 0 ? risk : []))
        }
        for (offset, minutesAgo) in userAt.enumerated() {
            events.append(Event(
                id: "\(id)-u\(offset)", ts: now.addingTimeInterval(-minutes(minutesAgo)), agent: agent,
                sessionId: id, kind: .message, cwd: "/tmp/p", preview: "go on", role: .user))
        }
        return events
    }

    private func due(_ events: [Event], store: EventStore? = nil) throws -> [SessionEndedSummary] {
        let store = try store ?? EventStore()
        try store.insert(events: events)
        return try SessionEnded.due(store: store, now: now, prices: prices)
    }

    func testLongQuietUnattendedSessionIsDue() throws {
        // 31 min of work, a prompt at the very start, quiet for 11 min.
        let events = session("long", startedAgo: 42, quietFor: 11, actions: 60, userAt: [42.5])
        let found = try due(events)
        XCTAssertEqual(found.map(\.sessionID), ["long"])
        let summary = try XCTUnwrap(found.first)
        XCTAssertEqual(summary.agent, .codex)
        XCTAssertEqual(summary.commands, 48)
        XCTAssertEqual(summary.filesChanged, 12)
        XCTAssertEqual(summary.warnings, 0)
        XCTAssertNil(summary.cost)
    }

    func testShortSessionIsNot() throws {
        XCTAssertTrue(try due(session("s", startedAgo: 39, quietFor: 10, actions: 60)).isEmpty)
    }

    func testFewActionsIsNot() throws {
        XCTAssertTrue(try due(session("s", startedAgo: 60, quietFor: 15, actions: 49)).isEmpty)
        XCTAssertEqual(try due(session("t", startedAgo: 60, quietFor: 15, actions: 50)).count, 1)
    }

    func testRecentActivityIsNot() throws {
        XCTAssertTrue(try due(session("s", startedAgo: 60, quietFor: 9, actions: 60)).isEmpty)
    }

    func testWatchedSessionIsNot() throws {
        // The person typed 5 minutes before the end: they were there.
        let events = session("s", startedAgo: 60, quietFor: 15, actions: 60, userAt: [20])
        XCTAssertTrue(try due(events).isEmpty)
    }

    func testBoilerplateWithoutRoleDoesNotCountAsWatching() throws {
        var events = session("s", startedAgo: 60, quietFor: 15, actions: 60)
        events.append(Event(
            id: "boiler", ts: now.addingTimeInterval(-minutes(20)), agent: .codex, sessionId: "s",
            kind: .message, preview: "<environment_context>"))
        XCTAssertEqual(try due(events).count, 1)
    }

    func testNotifiedOncePerQuietPeriod() throws {
        let store = try EventStore()
        let events = session("s", startedAgo: 60, quietFor: 15, actions: 60)
        let first = try due(events, store: store)
        let summary = try XCTUnwrap(first.first)
        try SessionEnded.markNotified(
            summary.sessionID,
            lastEventTs: events.map(\.ts).max() ?? now,
            store: store)
        XCTAssertTrue(try SessionEnded.due(store: store, now: now, prices: prices).isEmpty)

        // The agent resumes, works another 40 minutes and goes quiet again.
        let later = now.addingTimeInterval(minutes(100))
        let resumed = (0 ..< 60).map { index in
            Event(
                id: "s-b\(index)", ts: later.addingTimeInterval(-minutes(55) + minutes(Double(index) * 0.7)),
                agent: .codex, sessionId: "s", kind: .toolCall, tool: "Bash", command: "ls", preview: "x")
        }
        try store.insert(events: resumed)
        // Still being written to: not yet.
        XCTAssertTrue(try SessionEnded.due(
            store: store,
            now: now.addingTimeInterval(minutes(60)),
            prices: prices)
            .isEmpty)
        let again = try SessionEnded.due(store: store, now: later, prices: prices)
        XCTAssertEqual(again.map(\.sessionID), ["s"])
        try SessionEnded.markNotified("s", lastEventTs: resumed.map(\.ts).max() ?? later, store: store)
        XCTAssertTrue(try SessionEnded.due(store: store, now: later, prices: prices).isEmpty)
    }

    func testSurvivesRestart() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("trailwarden-ended-\(UUID().uuidString).sqlite")
        defer { try? FileManager.default.removeItem(at: url) }
        let events = session("s", startedAgo: 60, quietFor: 15, actions: 60)
        do {
            let store = try EventStore(url: url)
            XCTAssertEqual(try due(events, store: store).count, 1)
            try SessionEnded.markNotified("s", lastEventTs: events.map(\.ts).max() ?? now, store: store)
        }
        let reopened = try EventStore(url: url)
        XCTAssertTrue(try SessionEnded.due(store: reopened, now: now, prices: prices).isEmpty)
    }

    func testManySessionsEndingTogetherEachNotifyOnce() throws {
        let store = try EventStore()
        var events: [Event] = []
        for index in 0 ..< 5 {
            events += session("many\(index)", startedAgo: 60, quietFor: 12, actions: 55)
        }
        let first = try due(events, store: store)
        XCTAssertEqual(Set(first.map(\.sessionID)).count, 5)
        for summary in first {
            try SessionEnded.markNotified(
                summary.sessionID,
                lastEventTs: now.addingTimeInterval(-minutes(12)),
                store: store)
        }
        XCTAssertTrue(try SessionEnded.due(store: store, now: now, prices: prices).isEmpty)
    }

    func testOldSessionsBeyondTheHorizonAreIgnored() throws {
        let events = session("old", startedAgo: 24 * 60 + 90, quietFor: 24 * 60 + 5, actions: 60)
        XCTAssertTrue(try due(events).isEmpty)
    }

    func testWarningsCriticalsAndCostAreCounted() throws {
        var events = session(
            "s", startedAgo: 60, quietFor: 15, actions: 60,
            risk: [
                RiskHit(ruleId: "R1", severity: .critical, message: "m"),
                RiskHit(ruleId: "R2", severity: .warn, message: "m"),
                RiskHit(ruleId: "R3", severity: .warn, message: "m", allowed: true)
            ])
        events.append(Event(
            id: "tok", ts: now.addingTimeInterval(-minutes(15)), agent: .codex, sessionId: "s",
            kind: .tokenUsage, preview: "tokens",
            usage: TokenCount(model: "model-a", input: 1_000_000, output: 100_000)))
        let summary = try XCTUnwrap(try due(events).first)
        XCTAssertEqual(summary.criticals, 1)
        XCTAssertEqual(summary.warnings, 1)
        XCTAssertEqual(try XCTUnwrap(summary.cost), 3.0, accuracy: 1e-9)
    }

    func testSummaryText() {
        let summary = SessionEndedSummary(
            sessionID: "s", agent: .codex, commands: 412, filesChanged: 23, warnings: 1, criticals: 0,
            cost: 3.1)
        let text = summary.text(Localizer(language: .english))
        XCTAssertEqual(text.title, "Codex finished")
        XCTAssertEqual(text.body, "412 commands · 23 files changed · 1 warning · ≈ $3.10")

        let plain = SessionEndedSummary(
            sessionID: "s", agent: .claudeCode, commands: 1, filesChanged: 1, warnings: 0, criticals: 2,
            cost: nil)
        XCTAssertEqual(
            plain.text(Localizer(language: .english)).body,
            "1 command · 1 file changed · 2 critical findings")
    }
}
