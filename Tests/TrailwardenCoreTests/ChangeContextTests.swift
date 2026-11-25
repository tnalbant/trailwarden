// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

@testable import TrailwardenCore
import XCTest

final class ChangeContextTests: XCTestCase {
    private let repo = "/Users/demo/dev/aurora"

    private func at(_ seconds: Double) -> Date {
        Date(timeIntervalSince1970: 1_800_000_000 + seconds)
    }

    private func message(
        _ id: String,
        _ seconds: Double,
        _ role: MessageRole,
        _ text: String,
        session: String = "s") -> Event
    {
        Event(
            id: id, ts: at(seconds), agent: .claudeCode, sessionId: session,
            kind: .message, cwd: repo, preview: text, role: role)
    }

    private func edit(
        _ id: String,
        _ seconds: Double,
        path: String,
        tool: String = "Edit",
        session: String = "s",
        diff: String? = nil) -> Event
    {
        Event(
            id: id, ts: at(seconds), agent: .claudeCode, sessionId: session,
            kind: .toolCall, cwd: repo, tool: tool, paths: [path], preview: path, diff: diff)
    }

    private func store(_ events: [Event]) throws -> EventStore {
        let store = try EventStore(inMemory: true)
        try store.insert(events: events)
        return store
    }

    func testPromptAndExplanationPrecedeTheEdit() throws {
        let target = edit("e", 30, path: repo + "/Retry.swift")
        let store = try store([
            message("u0", 0, .user, "something older"),
            message("u1", 10, .user, "fix the retry"),
            message("a1", 20, .assistant, "I'll cap retries at 3"),
            target
        ])
        let context = try ChangeContext.load(for: target, in: store)
        XCTAssertEqual(context.prompt, "fix the retry")
        XCTAssertEqual(context.explanation, "I'll cap retries at 3")
    }

    func testNoPromptInSessionGivesNil() throws {
        let target = edit("e", 30, path: repo + "/Retry.swift")
        let store = try store([message("a1", 20, .assistant, "orphan"), target])
        let context = try ChangeContext.load(for: target, in: store)
        XCTAssertNil(context.prompt)
        XCTAssertNil(context.explanation)
    }

    func testPromptFromAnotherSessionIsIgnored() throws {
        let target = edit("e", 30, path: repo + "/Retry.swift")
        let store = try store([
            message("u1", 10, .user, "other session", session: "other"),
            message("a1", 20, .assistant, "other answer", session: "other"),
            target
        ])
        XCTAssertEqual(
            try ChangeContext.load(for: target, in: store),
            ChangeContext(prompt: nil, explanation: nil))
    }

    func testAssistantTextBeforeThePromptIsNotTheExplanation() throws {
        let target = edit("e", 30, path: repo + "/Retry.swift")
        let store = try store([
            message("a0", 5, .assistant, "earlier answer"),
            message("u1", 10, .user, "next request"),
            target
        ])
        let context = try ChangeContext.load(for: target, in: store)
        XCTAssertEqual(context.prompt, "next request")
        XCTAssertNil(context.explanation)
    }

    func testTextsAreCappedAt600Characters() throws {
        let target = edit("e", 30, path: repo + "/Retry.swift")
        let store = try store([
            message("u1", 10, .user, String(repeating: "x", count: 900)),
            target
        ])
        let context = try ChangeContext.load(for: target, in: store)
        XCTAssertLessThanOrEqual(context.prompt?.count ?? 0, 600)
        XCTAssertTrue(context.prompt?.hasSuffix("…") ?? false)
    }

    func testChangedFilesCountsEditsPerPath() throws {
        let store = try store([
            edit("e1", 10, path: repo + "/A.swift"),
            edit("e2", 20, path: repo + "/B.swift", tool: "Write"),
            edit("e3", 30, path: repo + "/A.swift"),
            edit("r", 40, path: repo + "/C.swift", tool: "Read"),
            edit("x", 50, path: repo + "/D.swift", session: "other")
        ])
        let files = try ChangeContext.changedFiles(sessionID: "s", in: store)
        XCTAssertEqual(files.map(\.id), [repo + "/A.swift", repo + "/B.swift"])
        XCTAssertEqual(files.map(\.edits), [2, 1])
        XCTAssertEqual(files.first?.lastEventID, "e3")
        XCTAssertEqual(files.first?.displayPath.text, "A.swift")
    }
}
