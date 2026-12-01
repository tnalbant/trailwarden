// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

@testable import TrailwardenCore
import XCTest

/// An agent whose commands stop reaching the index while its sessions go on:
/// what a format change looks like from the index alone, for any agent.
final class ToolCallStallTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    private func calls(_ agent: Agent, _ count: Int, session: String = "busy", from: Date) -> [Event] {
        (0 ..< count).map { index in
            Event(
                id: "\(agent.rawValue)-call-\(session)-\(index)",
                ts: from.addingTimeInterval(Double(index)),
                agent: agent,
                sessionId: session,
                kind: .toolCall,
                tool: "Bash",
                command: "ls")
        }
    }

    private func prompts(_ agent: Agent, sessions: Int, after: Date) -> [Event] {
        (0 ..< sessions).map { index in
            Event(
                id: "\(agent.rawValue)-prompt-\(index)",
                ts: after.addingTimeInterval(Double(3600 * (index + 1))),
                agent: agent,
                sessionId: "\(agent.rawValue)-later-\(index)",
                kind: .message,
                preview: "do it",
                role: .user)
        }
    }

    func testCommandsThatStopWhileSessionsGoOnAreAStall() throws {
        let store = try EventStore(inMemory: true)
        let history = calls(.opencode, 25, from: start)
        try store.insert(events: history + prompts(.opencode, sessions: 3, after: start))

        XCTAssertEqual(try store.toolCallStalls(), [
            ToolCallStall(agent: .opencode, lastToolCall: start.addingTimeInterval(24), sessionsSince: 3)
        ])
    }

    /// A user who opens a session or two only to ask something is no stall.
    func testOneOrTwoChatSessionsAreNoStall() throws {
        let store = try EventStore(inMemory: true)
        try store.insert(events: calls(.opencode, 25, from: start) + prompts(
            .opencode,
            sessions: 2,
            after: start))
        XCTAssertEqual(try store.toolCallStalls(), [])
    }

    /// An agent that never ran many commands has no habit to break.
    func testAnAgentWithLittleHistoryIsNoStall() throws {
        let store = try EventStore(inMemory: true)
        try store.insert(events: calls(.gemini, 6, from: start) + prompts(.gemini, sessions: 5, after: start))
        XCTAssertEqual(try store.toolCallStalls(), [])
    }

    func testCommandsThatKeepComingAreNoStall() throws {
        let store = try EventStore(inMemory: true)
        let later = start.addingTimeInterval(10 * 3600)
        try store.insert(
            events: calls(.codex, 25, from: start) + prompts(.codex, sessions: 4, after: start)
                + calls(.codex, 1, session: "codex-later-3", from: later))
        XCTAssertEqual(try store.toolCallStalls(), [])
    }

    /// Each agent is judged on its own history.
    func testOnlyTheStalledAgentIsNamed() throws {
        let store = try EventStore(inMemory: true)
        try store.insert(
            events: calls(.opencode, 25, from: start) + prompts(.opencode, sessions: 3, after: start)
                + calls(.claudeCode, 25, from: start.addingTimeInterval(9 * 3600)))
        XCTAssertEqual(try store.toolCallStalls().map(\.agent), [.opencode])
    }
}
