// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

@testable import TrailwardenCore
import XCTest

final class TurnsTests: XCTestCase {
    private var tick = 0

    private func make(
        _ id: String,
        _ kind: EventKind,
        tool: String? = nil,
        role: MessageRole? = nil,
        risk: [RiskHit] = []) -> Event
    {
        tick += 1
        return Event(
            id: id, ts: Date(timeIntervalSince1970: 1_800_000_000 + Double(tick)), agent: .claudeCode,
            sessionId: "s", kind: kind, tool: tool, preview: id, risk: risk, role: role)
    }

    private func user(_ id: String) -> Event {
        make(id, .message, role: .user)
    }

    private func agent(_ id: String) -> Event {
        make(id, .message, role: .assistant)
    }

    private func finding(allowed: Bool = false) -> [RiskHit] {
        [RiskHit(ruleId: "R1", severity: .warn, message: "m", allowed: allowed)]
    }

    func testTurnsSplitAtUserMessages() {
        let events = [
            user("u1"), make("a1", .toolCall, tool: "Bash"), agent("r1"),
            user("u2"), agent("r2a"), make("a2", .toolCall, tool: "Read"), agent("r2b")
        ]
        let turns = Turns.build(events)

        XCTAssertEqual(turns.map(\.id), ["u1", "u2"])
        XCTAssertEqual(turns[0].prompt?.id, "u1")
        XCTAssertEqual(turns[0].reply?.id, "r1")
        XCTAssertEqual(turns[0].actions.map(\.id), ["a1"])
        XCTAssertEqual(turns[1].reply?.id, "r2b", "the last assistant message is the reply")
        XCTAssertEqual(
            turns[1].actions.map(\.id),
            ["r2a", "a2"],
            "earlier assistant text stays with the actions")
    }

    func testSummaryCounts() {
        let events = [
            user("u"),
            make("e1", .toolCall, tool: "Edit"), make("e2", .toolCall, tool: "Write"),
            make("e3", .fileChange, tool: "apply_patch"),
            make("c1", .toolCall, tool: "Bash", risk: finding()),
            make("c2", .toolCall, tool: "Bash"),
            make("r1", .toolCall, tool: "Read"), make("s1", .toolCall, tool: "Grep"),
            make("res", .toolResult, tool: "Bash"),
            make("think", .reasoning),
            agent("reply")
        ]
        let summary = Turns.build(events)[0].summary

        XCTAssertEqual(summary, TurnSummary(edits: 3, commands: 2, reads: 2, findings: 1, total: 7))
        XCTAssertEqual(Turns.build(events)[0].actions.count, 9, "results and reasoning stay in the actions")
    }

    func testLeadingActionsWithoutPrompt() {
        let events = [make("a0", .toolCall, tool: "Bash"), user("u"), agent("r")]
        let turns = Turns.build(events)

        XCTAssertEqual(turns.count, 2)
        XCTAssertNil(turns[0].prompt)
        XCTAssertEqual(turns[0].id, "a0")
        XCTAssertEqual(turns[0].actions.map(\.id), ["a0"])
        XCTAssertEqual(turns[1].prompt?.id, "u")
        XCTAssertTrue(Turns.build([]).isEmpty)
    }

    func testAllowedHitsDoNotCountAsFindings() {
        let events = [
            user("u"),
            make("c1", .toolCall, tool: "Bash", risk: finding(allowed: true)),
            make("c2", .toolCall, tool: "Bash", risk: finding())
        ]
        XCTAssertEqual(Turns.build(events)[0].summary.findings, 1)
    }
}

extension TurnsTests {
    func testConsecutiveUserMessagesAreOnePrompt() {
        let events = [user("u1"), user("u1b"), make("a", .toolCall, tool: "Bash"), agent("r"), user("u2")]
        let turns = Turns.build(events)

        XCTAssertEqual(turns.map(\.id), ["u1", "u2"])
        XCTAssertEqual(turns[0].actions.map(\.id), ["a"])
        XCTAssertEqual(turns[0].reply?.id, "r")
        XCTAssertEqual(turns[0].extraPrompts.map(\.id), ["u1b"], "the later block is kept")
        XCTAssertEqual(Turns.rows(turns, expanded: []).map(\.id), ["u1", "u1b", "ah-u1", "r", "u2"])
        XCTAssertEqual(Turns.step(Turns.rows(turns, expanded: []), from: "u1", by: 1), "u1b")
    }

    func testLocationOfEvents() {
        let events = [user("u"), user("ub"), make("a", .toolCall, tool: "Bash"), agent("r"), user("u2")]
        let turns = Turns.build(events)

        XCTAssertEqual(Turns.location(of: "a", in: turns)?.turn, "u")
        XCTAssertEqual(Turns.location(of: "a", in: turns)?.isAction, true)
        XCTAssertEqual(Turns.location(of: "ub", in: turns)?.isAction, false)
        XCTAssertEqual(Turns.location(of: "u2", in: turns)?.turn, "u2")
        XCTAssertNil(Turns.location(of: "gone", in: turns))
    }

    func testRowsFollowExpansion() {
        let events = [
            user("u"),
            make("a1", .toolCall, tool: "Bash"),
            make("a2", .toolCall, tool: "Read"),
            agent("r")
        ]
        let turns = Turns.build(events)

        XCTAssertEqual(Turns.rows(turns, expanded: []).map(\.id), ["u", "ah-u", "r"])
        XCTAssertEqual(Turns.rows(turns, expanded: ["u"]).map(\.id), ["u", "ah-u", "a1", "a2", "r"])
    }

    func testStepWalksVisibleEvents() {
        let events = [user("u"), make("a1", .toolCall, tool: "Bash"), agent("r")]
        let turns = Turns.build(events)
        let closed = Turns.rows(turns, expanded: [])
        let open = Turns.rows(turns, expanded: ["u"])

        XCTAssertEqual(Turns.step(closed, from: "u", by: 1), "r", "hidden actions are skipped")
        XCTAssertEqual(Turns.step(open, from: "u", by: 1), "a1")
        XCTAssertEqual(Turns.step(open, from: "r", by: 1), "r", "stops at the end")
        XCTAssertEqual(Turns.step(open, from: "u", by: -1), "u")
        XCTAssertEqual(Turns.step(open, from: nil, by: 1), "u")
        XCTAssertEqual(Turns.step(closed, from: "a1", by: -1), "r", "a hidden selection restarts at the edge")
        XCTAssertNil(Turns.step([], from: nil, by: 1))
    }

    /// A session whose events carry no roles (0.3 rows whose transcripts are
    /// gone) has no prompts: the timeline shows the flat stream instead.
    func testHasPrompts() {
        XCTAssertTrue(Turns.hasPrompts([make("a", .toolCall, tool: "Bash"), user("u")]))
        XCTAssertFalse(Turns.hasPrompts([
            make("m", .message),
            make("a", .toolCall, tool: "Bash"),
            agent("r")
        ]))
        XCTAssertFalse(Turns.hasPrompts([]))
    }
}
