// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

@testable import TrailwardenCore
import XCTest

final class MCPRouterTests: XCTestCase {
    private func makeRouter() throws -> MCPRouter {
        let store = try EventStore(inMemory: true)
        let now = Date()
        try store.insert(events: [
            Event(
                id: "e1",
                ts: now,
                agent: .codex,
                sessionId: "s1",
                kind: .toolCall,
                cwd: "/Users/demo/dev/aurora",
                tool: "Bash",
                command: "rm -rf /",
                paths: [],
                preview: "rm -rf /",
                risk: [RiskHit(ruleId: "R1", severity: .critical, message: "recursive delete")],
                rawJSON: nil),
            Event(
                id: "e2",
                ts: now,
                agent: .hermes,
                sessionId: "s2",
                kind: .message,
                cwd: "/Users/demo/dev/ledger",
                preview: "ship it",
                risk: [],
                rawJSON: nil),
            Event(
                id: "e3",
                ts: now,
                agent: .hermes,
                sessionId: "s2",
                kind: .tokenUsage,
                preview: "tokens: 100 in / 10 out",
                risk: [],
                rawJSON: nil)
        ])
        return MCPRouter(store: store)
    }

    private func object(_ line: String?) throws -> [String: Any] {
        let text = try XCTUnwrap(line)
        return try XCTUnwrap(JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any])
    }

    func testInitializeAdvertisesTools() throws {
        let router = try makeRouter()
        let response = try object(router.handle(#"{"jsonrpc":"2.0","id":1,"method":"initialize"}"#))
        let result = try XCTUnwrap(response["result"] as? [String: Any])

        XCTAssertEqual(result["protocolVersion"] as? String, MCPRouter.protocolVersion)
        let info = try XCTUnwrap(result["serverInfo"] as? [String: Any])
        XCTAssertEqual(info["name"] as? String, "trailwarden")
    }

    func testToolsListHasSevenTools() throws {
        let router = try makeRouter()
        let response = try object(router.handle(#"{"jsonrpc":"2.0","id":2,"method":"tools/list"}"#))
        let result = try XCTUnwrap(response["result"] as? [String: Any])
        let tools = try XCTUnwrap(result["tools"] as? [[String: Any]])

        XCTAssertEqual(tools.count, 7)
        XCTAssertEqual(
            Set(tools.compactMap { $0["name"] as? String }),
            ["search_events", "list_sessions", "get_event", "file_history", "audit_summary",
             "search_sessions", "session_summary"])
        for tool in tools {
            XCTAssertNotNil(tool["inputSchema"], "\(tool["name"] ?? "?") needs a schema")
        }
    }

    func testSearchFindsTheFinding() throws {
        let router = try makeRouter()
        let line = #"{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"search_events","arguments":{"only_findings":true}}}"#
        let response = try object(router.handle(line))
        let result = try XCTUnwrap(response["result"] as? [String: Any])
        let content = try XCTUnwrap(result["content"] as? [[String: Any]])
        let body = try XCTUnwrap(content.first?["text"] as? String)

        XCTAssertTrue(body.contains("R1"))
        XCTAssertTrue(body.contains("rm -rf /"))
    }

    func testSearchSkipsTokenCounters() throws {
        let router = try makeRouter()
        let line = #"{"jsonrpc":"2.0","id":4,"method":"tools/call","params":{"name":"search_events","arguments":{}}}"#
        let response = try object(router.handle(line))
        let result = try XCTUnwrap(response["result"] as? [String: Any])
        let content = try XCTUnwrap(result["content"] as? [[String: Any]])
        let body = try XCTUnwrap(content.first?["text"] as? String)

        XCTAssertFalse(body.contains("token_usage"))
    }

    func testGetEventById() throws {
        let router = try makeRouter()
        let line = #"{"jsonrpc":"2.0","id":5,"method":"tools/call","params":{"name":"get_event","arguments":{"id":"e2"}}}"#
        let response = try object(router.handle(line))
        let result = try XCTUnwrap(response["result"] as? [String: Any])
        let content = try XCTUnwrap(result["content"] as? [[String: Any]])
        let body = try XCTUnwrap(content.first?["text"] as? String)

        XCTAssertTrue(body.contains("ship it"))
        XCTAssertTrue(body.contains("hermes"))
    }

    func testAuditSummaryCounts() throws {
        let router = try makeRouter()
        let line = #"{"jsonrpc":"2.0","id":6,"method":"tools/call","params":{"name":"audit_summary","arguments":{"since_days":1}}}"#
        let response = try object(router.handle(line))
        let result = try XCTUnwrap(response["result"] as? [String: Any])
        let content = try XCTUnwrap(result["content"] as? [[String: Any]])
        let body = try XCTUnwrap(content.first?["text"] as? String)

        XCTAssertTrue(body.contains("\"critical_events\":1"))
        XCTAssertTrue(body.contains("R1"))
    }

    func testNotificationsGetNoResponse() throws {
        let router = try makeRouter()
        XCTAssertNil(router.handle(#"{"jsonrpc":"2.0","method":"notifications/initialized"}"#))
    }

    func testUnknownMethodIsAnError() throws {
        let router = try makeRouter()
        let response = try object(router.handle(#"{"jsonrpc":"2.0","id":7,"method":"tools/nope"}"#))
        let error = try XCTUnwrap(response["error"] as? [String: Any])

        XCTAssertEqual(error["code"] as? Int, -32601)
    }

    func testGarbageIsAParseError() throws {
        let router = try makeRouter()
        let response = try object(router.handle("not json"))
        let error = try XCTUnwrap(response["error"] as? [String: Any])

        XCTAssertEqual(error["code"] as? Int, -32700)
    }

    func testANegativeOrHugeLimitIsClampedInsteadOfCrashing() throws {
        // `prefix(-1)` traps and `LIMIT -1` means "everything" in SQLite.
        XCTAssertEqual(MCPRouter.limit(-1, default: 20), 1)
        XCTAssertEqual(MCPRouter.limit(0, default: 20), 1)
        XCTAssertEqual(MCPRouter.limit(1_000_000, default: 20), 200)
        XCTAssertEqual(MCPRouter.limit(nil, default: 20), 20)
        XCTAssertEqual(MCPRouter.limit("7", default: 20), 20, "a string is not a number")

        let router = try makeRouter()
        for tool in ["list_sessions", "search_events"] {
            let line = #"{"jsonrpc":"2.0","id":9,"method":"tools/call","params":{"name":"\#(tool)","arguments":{"limit":-1}}}"#
            let response = try object(router.handle(line))
            XCTAssertNotNil(response["result"], "\(tool) answers instead of crashing")
        }
    }

    // MARK: - Recall

    private func recallRouter() throws -> MCPRouter {
        let store = try EventStore(inMemory: true)
        let base = Date(timeIntervalSince1970: 1_800_000_000)
        let cwd = "/Users/demo/dev/aurora"
        func event(
            _ id: String, _ kind: EventKind, tool: String? = nil, preview: String,
            paths: [String] = [], risk: [RiskHit] = [], at offset: TimeInterval,
            agent: Agent = .claudeCode, session: String = "s1") -> Event
        {
            Event(
                id: id, ts: base.addingTimeInterval(offset), agent: agent, sessionId: session,
                kind: kind, cwd: cwd, tool: tool, paths: paths, preview: preview,
                risk: risk, rawJSON: nil)
        }
        try store.insert(events: [
            event("a1", .message, preview: "fix the flaky retry loop", at: 0),
            event(
                "a2",
                .toolCall,
                tool: "Edit",
                preview: "edit",
                paths: [cwd + "/Sources/Retry.swift"],
                at: 60),
            event(
                "a3",
                .toolCall,
                tool: "Write",
                preview: "write",
                paths: [cwd + "/Sources/Retry.swift", "/Users/demo/.zshrc"],
                at: 120),
            event("a4", .toolCall, tool: "Read", preview: "read", paths: [cwd + "/README.md"], at: 150),
            event("a5", .toolCall, tool: "Bash", preview: "rm -rf build", risk: [
                RiskHit(ruleId: "R1", severity: .critical, message: "recursive delete"),
                RiskHit(ruleId: "R2", severity: .warn, message: "other", allowed: true)
            ], at: 180),
            event("b1", .message, preview: "unrelated retry story", at: 10, agent: .codex, session: "s2")
        ])
        return MCPRouter(store: store)
    }

    private func call(_ router: MCPRouter, _ name: String, _ arguments: String) throws -> [String: Any] {
        let line = #"{"jsonrpc":"2.0","id":11,"method":"tools/call","params":{"name":"\#(name)","arguments":\#(arguments)}}"#
        return try object(router.handle(line))
    }

    private func text(_ response: [String: Any]) throws -> String {
        let result = try XCTUnwrap(response["result"] as? [String: Any])
        let content = try XCTUnwrap(result["content"] as? [[String: Any]])
        return try XCTUnwrap(content.first?["text"] as? String)
    }

    func testSearchSessionsReturnsPassageAndResume() throws {
        let body = try text(call(recallRouter(), "search_sessions", #"{"query":"flaky retry"}"#))
        XCTAssertTrue(body.contains("**flaky**"), body)
        XCTAssertTrue(body.contains("claude-code"), body)
        XCTAssertTrue(body.contains("aurora"), body)
        XCTAssertTrue(body.contains("2027-01-15T"), "ISO-8601 last activity: \(body)")
        XCTAssertTrue(body.contains("claude --resume s1"), body)
        XCTAssertFalse(body.hasPrefix("{"), "plain text, not raw JSON")
        let shown = body.split(separator: "\n").filter { !$0.hasPrefix("resume:") }.joined()
        XCTAssertFalse(
            shown.contains("/Users/demo"),
            "only the folder name is shown; the resume line needs the cd")
    }

    func testSearchSessionsAcceptsSyntax() throws {
        let body = try text(call(
            recallRouter(),
            "search_sessions",
            #"{"query":"agent:codex retry","limit":5}"#))
        XCTAssertTrue(body.contains("codex"), body)
        XCTAssertFalse(body.contains("claude --resume"), body)
    }

    func testSessionSummaryCountsAndFiles() throws {
        let body = try text(call(recallRouter(), "session_summary", #"{"session_id":"s1"}"#))
        XCTAssertTrue(body.contains("claude-code"), body)
        XCTAssertTrue(body.contains("aurora"), body)
        XCTAssertTrue(body.contains("3 min"), "duration: \(body)")
        XCTAssertTrue(body.contains("edited 1"), body)
        XCTAssertTrue(body.contains("wrote 1"), body)
        XCTAssertTrue(body.contains("ran 1"), body)
        XCTAssertTrue(body.contains("Sources/Retry.swift"), body)
        XCTAssertFalse(body.contains(" /Users/demo/dev/aurora/Sources"), "project-relative: \(body)")
        XCTAssertTrue(
            body.contains("~/.zshrc") || body.contains("/Users/demo/.zshrc"),
            "outside paths home-shortened: \(body)")
        XCTAssertTrue(body.contains("R1"), body)
        XCTAssertFalse(body.contains("R2"), "allowed hits are not findings: \(body)")
        XCTAssertTrue(body.contains("claude --resume s1"), body)
    }

    func testSessionSummaryUnknownIdIsAnError() throws {
        let response = try call(recallRouter(), "session_summary", #"{"session_id":"nope"}"#)
        let error = try XCTUnwrap(response["error"] as? [String: Any])
        XCTAssertEqual(error["code"] as? Int, -32602)
    }
}
