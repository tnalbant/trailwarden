// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

@testable import TrailwardenCore
import XCTest

final class SessionPromptsTests: XCTestCase {
    private func message(_ id: String, session: String, role: MessageRole, at offset: Double) -> Event {
        Event(
            id: id, ts: Date(timeIntervalSince1970: 1_800_000_000 + offset), agent: .claudeCode,
            sessionId: session, kind: .message, preview: id, role: role)
    }

    func testSessionHasUserMessageOnlyWhenAPromptExists() throws {
        let store = try EventStore(inMemory: true)
        try store.insert(events: [
            message("a", session: "withPrompt", role: .user, at: 1),
            message("b", session: "withPrompt", role: .assistant, at: 2),
            message("c", session: "agentOnly", role: .assistant, at: 3),
            Event(
                id: "d", ts: Date(timeIntervalSince1970: 1_800_000_004), agent: .claudeCode,
                sessionId: "toolsOnly", kind: .toolCall, tool: "Bash", command: "ls")
        ])
        XCTAssertTrue(try store.sessionHasUserMessage("withPrompt"))
        XCTAssertFalse(try store.sessionHasUserMessage("agentOnly"))
        XCTAssertFalse(try store.sessionHasUserMessage("toolsOnly"))
        XCTAssertFalse(try store.sessionHasUserMessage("missing"))
    }

    func testAPromptArrivingLaterIsSeenOnTheNextCheck() throws {
        let store = try EventStore(inMemory: true)
        try store.insert(events: [message("a", session: "live", role: .assistant, at: 1)])
        XCTAssertFalse(try store.sessionHasUserMessage("live"))
        try store.insert(events: [message("b", session: "live", role: .user, at: 2)])
        XCTAssertTrue(try store.sessionHasUserMessage("live"))
    }
}
