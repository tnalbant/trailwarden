// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

@testable import TrailwardenCore
import XCTest

final class SessionSearchTests: XCTestCase {
    private var store: EventStore!
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    override func setUpWithError() throws {
        store = try EventStore(inMemory: true)
    }

    private func event(
        _ id: String,
        session: String = "s1",
        agent: Agent = .claudeCode,
        cwd: String = "/Users/demo/dev/app",
        kind: EventKind = .message,
        preview: String,
        command: String? = nil,
        paths: [String] = [],
        risk: [RiskHit] = [],
        at offset: TimeInterval = 0) -> Event
    {
        Event(
            id: id,
            ts: now.addingTimeInterval(offset),
            agent: agent,
            sessionId: session,
            kind: kind,
            cwd: cwd,
            command: command,
            paths: paths,
            preview: preview,
            risk: risk,
            rawJSON: nil)
    }

    private func search(_ input: String, limit: Int = 50) throws -> [SessionHit] {
        try SessionSearch.search(
            SearchQuery.parse(input, now: now, calendar: .current),
            in: store,
            limit: limit)
    }

    func testHostileInputNeverThrows() throws {
        _ = try store.insert(events: [event("e1", preview: "the retry loop never ends")])
        let inputs = [
            "",
            "   ",
            "\"unbalanced",
            "NEAR(a b)",
            "-x *",
            "ğüşİ",
            String(repeating: "a(", count: 1024),
            "project:%_\\",
            "project:a'b",
            "rule:\"x'",
            "agent:unknown",
            "since:abc",
            "project:~/dev/%' OR 1=1 --"
        ]
        for input in inputs {
            XCTAssertNoThrow(try search(input), "input: \(input.prefix(20))")
            // The timeline box runs the same text through the event list.
            let timeline = SearchQuery.parse(input, now: now, calendar: .current).eventQuery(limit: 50)
            XCTAssertNoThrow(try store.events(matching: timeline), "timeline input: \(input.prefix(20))")
        }
    }

    func testSnippetHighlightsTheMatch() throws {
        _ = try store.insert(events: [event("e1", preview: "the retry loop never ends")])
        let hits = try search("retry")
        XCTAssertEqual(hits.count, 1)
        let hit = try XCTUnwrap(hits.first)
        XCTAssertTrue(hit.snippet.contains("the retry loop never ends"))
        XCTAssertFalse(hit.snippet.contains("\u{2}") || hit.snippet.contains("\u{3}"))
        XCTAssertEqual(hit.highlights.count, 1)
        XCTAssertEqual(hit.highlights.map { String(hit.snippet[$0]) }, ["retry"])
        XCTAssertEqual(hit.eventID, "e1")
        XCTAssertEqual(hit.agent, .claudeCode)
        XCTAssertEqual(
            hit.resumeCommand,
            ResumeCommand.command(agent: .claudeCode, sessionId: "s1", cwd: "/Users/demo/dev/app"))
    }

    func testOneHitPerSession() throws {
        _ = try store.insert(events: [
            event("a1", session: "s1", preview: "retry once", at: 0),
            event("a2", session: "s1", preview: "retry retry retry again", at: 10),
            event("b1", session: "s2", preview: "retry in another session", at: 20)
        ])
        let hits = try search("retry")
        XCTAssertEqual(Set(hits.map(\.id)), ["s1", "s2"])
        XCTAssertEqual(hits.count, 2)
    }

    func testRuleFilterIgnoresAllowedHits() throws {
        _ = try store.insert(events: [
            event(
                "hit",
                session: "s1",
                preview: "rm thing",
                risk: [RiskHit(ruleId: "R4", severity: .warn, message: "m")]),
            event(
                "allowed",
                session: "s2",
                preview: "rm thing",
                risk: [RiskHit(ruleId: "R4", severity: .warn, message: "m", allowed: true)]),
            event(
                "other",
                session: "s3",
                preview: "rm thing",
                risk: [RiskHit(ruleId: "R9", severity: .warn, message: "m")])
        ])
        XCTAssertEqual(try search("rule:R4").map(\.id), ["s1"])
        XCTAssertEqual(try search("rule:r4 rm").map(\.id), ["s1"])
    }

    func testProjectFilterMatchesLastComponentOrPrefix() throws {
        _ = try store.insert(events: [
            event("a", session: "s1", cwd: "/Users/demo/dev/api", preview: "work"),
            event("b", session: "s2", cwd: "/Users/demo/dev/apiary", preview: "work"),
            event("c", session: "s3", cwd: "/Users/demo/other/web", preview: "work")
        ])
        XCTAssertEqual(try search("project:api").map(\.id), ["s1"])
        XCTAssertEqual(try Set(search("project:/Users/demo/dev").map(\.id)), ["s1", "s2"])
        XCTAssertEqual(try search("agent:codex work").count, 0)
    }

    func testPathOnlyMatchGivesReadablePassage() throws {
        _ = try store.insert(events: [
            event(
                "e1",
                kind: .toolCall,
                preview: "Edit file",
                command: "edit",
                paths: ["/Users/demo/dev/app/main.swift"])
        ])
        let hit = try XCTUnwrap(try search("users").first)
        XCTAssertFalse(hit.snippet.contains("[") || hit.snippet.contains("\""))
        XCTAssertTrue(hit.snippet.contains("/Users/demo/dev/app/main.swift"))
        XCTAssertEqual(hit.highlights.map { String(hit.snippet[$0]) }, ["Users"])
    }

    func testPhraseAndFiltersWithoutText() throws {
        _ = try store.insert(events: [event("e1", preview: "the retry loop never ends")])
        XCTAssertEqual(try search("\"retry loop\"").count, 1)
        XCTAssertEqual(try search("\"loop retry\"").count, 0)
        XCTAssertEqual(try search("agent:claude-code").count, 1)
    }

    func testLimitCapsSessions() throws {
        for index in 0 ..< 5 {
            _ = try store.insert(events: [event("e\(index)", session: "s\(index)", preview: "retry")])
        }
        XCTAssertEqual(try search("retry", limit: 3).count, 3)
    }
}
