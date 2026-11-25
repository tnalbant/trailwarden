// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import SQLite3
@testable import TrailwardenCore
import XCTest

/// Every parser says who spoke on a `.message` event, and nothing else carries
/// a role. Formats checked: Claude Code 2.0 transcripts, Codex rollouts,
/// Gemini CLI sessions, Copilot CLI events, and the Cursor, opencode and
/// Hermes databases, all through the synthetic fixtures.
final class MessageRoleTests: XCTestCase {
    private var cleanup: [URL] = []

    override func tearDownWithError() throws {
        for url in cleanup {
            try? FileManager.default.removeItem(at: url)
        }
    }

    private func fixture(_ path: String) -> URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures/\(path)")
    }

    private func roles(_ events: [Event]) -> [MessageRole?] {
        events.filter { $0.kind == .message }.map(\.role)
    }

    private func assertOnlyMessagesHaveRoles(
        _ events: [Event],
        file: StaticString = #filePath,
        line: UInt = #line)
    {
        XCTAssertTrue(
            events.filter { $0.kind != .message }.allSatisfy { $0.role == nil },
            "only messages carry a role", file: file, line: line)
    }

    private func makeDatabase(_ sql: String, name: String, fileURL: URL? = nil) throws -> URL {
        let url = fileURL ?? FileManager.default.temporaryDirectory
            .appendingPathComponent("\(name)-\(UUID().uuidString).db")
        cleanup.append(url)
        var handle: OpaquePointer?
        XCTAssertEqual(sqlite3_open(url.path, &handle), SQLITE_OK)
        defer { sqlite3_close(handle) }
        XCTAssertEqual(sqlite3_exec(handle, sql, nil, nil, nil), SQLITE_OK)
        return url
    }

    // MARK: - Parsers

    func testClaudeRoles() throws {
        let events = try ClaudeCodeParser().parse(file: fixture("claude/normal.jsonl")).events

        XCTAssertEqual(roles(events), [.user, .assistant, .assistant])
        XCTAssertTrue(events.contains { $0.kind == .toolResult }, "the fixture has tool_result records")
        assertOnlyMessagesHaveRoles(events)
    }

    func testCodexRoles() throws {
        let name = "rollout-2026-11-14T09-00-00-3f2a1c8e-7b4d-4a11-9c2e-1f0b6d5a8e33.jsonl"
        let events = try CodexParser().parse(file: fixture("codex/\(name)")).events
        XCTAssertEqual(roles(events), [.user])
        assertOnlyMessagesHaveRoles(events)

        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("rollout-2026-11-14T09-00-00-3f2a1c8e-7b4d-4a11-9c2e-1f0b6d5a8e34.jsonl")
        cleanup.append(url)
        let lines = [
            #"{"timestamp":"2026-11-14T09:00:01.000Z","type":"response_item","payload":{"type":"message","role":"user","content":[{"type":"input_text","text":"hi"}]}}"#,
            #"{"timestamp":"2026-11-14T09:00:02.000Z","type":"response_item","payload":{"type":"message","role":"assistant","content":[{"type":"output_text","text":"hello"}]}}"#,
            #"{"timestamp":"2026-11-14T09:00:03.000Z","type":"response_item","payload":{"type":"message","role":"developer","content":[{"type":"input_text","text":"rules"}]}}"#
        ]
        try lines.joined(separator: "\n").write(to: url, atomically: true, encoding: .utf8)
        let both = try CodexParser().parse(file: url).events
        XCTAssertEqual(roles(both), [.user, .assistant], "developer text is skipped")
    }

    func testCodexOtherRolesCarryNoRole() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("rollout-2026-11-14T09-00-00-3f2a1c8e-7b4d-4a11-9c2e-1f0b6d5a8e35.jsonl")
        cleanup.append(url)
        let lines = [
            #"{"timestamp":"2026-11-14T09:00:01.000Z","type":"response_item","payload":{"type":"message","role":"system","content":[{"type":"input_text","text":"sys"}]}}"#,
            #"{"timestamp":"2026-11-14T09:00:02.000Z","type":"response_item","payload":{"type":"message","role":"tool","content":[{"type":"output_text","text":"out"}]}}"#,
            #"{"timestamp":"2026-11-14T09:00:03.000Z","type":"response_item","payload":{"type":"message","role":"assistant","content":[{"type":"output_text","text":"hello"}]}}"#,
            #"{"timestamp":"2026-11-14T09:00:04.000Z","type":"response_item","payload":{"type":"message","content":[{"type":"output_text","text":"no role"}]}}"#
        ]
        try lines.joined(separator: "\n").write(to: url, atomically: true, encoding: .utf8)
        let events = try CodexParser().parse(file: url).events
        XCTAssertEqual(roles(events), [nil, nil, .assistant, .assistant], "only user and assistant are roles")
    }

    func testClaudeMetaUserLinesCarryNoRole() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("claude-meta-\(UUID().uuidString).jsonl")
        cleanup.append(url)
        let base = #""sessionId":"sess-meta","cwd":"/tmp/demo","timestamp":"2026-11-14T09:00:0"#
        let lines = [
            "{\"type\":\"user\",\"isMeta\":true,\(base)1.000Z\",\"message\":{\"role\":\"user\",\"content\":\"caveat\"}}",
            "{\"type\":\"user\",\(base)2.000Z\",\"message\":{\"role\":\"user\",\"content\":\"fix it\"}}",
            "{\"type\":\"assistant\",\(base)3.000Z\",\"message\":{\"role\":\"assistant\",\"content\":[{\"type\":\"text\",\"text\":\"ok\"}]}}"
        ]
        try lines.joined(separator: "\n").write(to: url, atomically: true, encoding: .utf8)
        let events = try ClaudeCodeParser().parse(file: url).events
        XCTAssertEqual(roles(events), [nil, .user, .assistant])
    }

    /// Harness text the agent writes as a user line (an interruption marker,
    /// local command output, an injected reminder) is not a prompt. A slash
    /// command the person typed still is. Claude Code 2.0 transcript shapes.
    func testClaudeHarnessUserLinesCarryNoRole() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("claude-harness-\(UUID().uuidString).jsonl")
        cleanup.append(url)
        let base = #""sessionId":"sess-harness","cwd":"/tmp/demo","timestamp":"2026-11-14T09:00:0"#
        func user(_ second: Int, _ content: String) -> String {
            "{\"type\":\"user\",\(base)\(second).000Z\",\"message\":{\"role\":\"user\",\"content\":\(content)}}"
        }
        let lines = [
            user(1, #""[Request interrupted by user for tool use]""#),
            user(2, #""<local-command-stdout>done</local-command-stdout>""#),
            user(3, #"[{"type":"text","text":"<system-reminder>be brief</system-reminder>"}]"#),
            user(4, #""<command-name>/review</command-name>\n<command-message>review</command-message>""#),
            user(5, #"[{"type":"text","text":"fix it"}]"#),
            user(6, #"[{"type":"text","text":"[Request interrupted by user]"}]"#)
        ]
        try lines.joined(separator: "\n").write(to: url, atomically: true, encoding: .utf8)
        let events = try ClaudeCodeParser().parse(file: url).events
        XCTAssertEqual(roles(events), [nil, nil, nil, .user, .user, nil])
    }

    /// Codex rollouts (0.4x) put the environment, the user instructions and
    /// the AGENTS.md text in user messages before the real prompt.
    func testCodexHarnessUserMessagesCarryNoRole() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("rollout-2026-11-14T09-00-00-3f2a1c8e-7b4d-4a11-9c2e-1f0b6d5a8e36.jsonl")
        cleanup.append(url)
        func user(_ second: Int, _ text: String) -> String {
            "{\"timestamp\":\"2026-11-14T09:00:0\(second).000Z\",\"type\":\"response_item\",\"payload\":"
                + "{\"type\":\"message\",\"role\":\"user\",\"content\":[{\"type\":\"input_text\",\"text\":\"\(text)\"}]}}"
        }
        let lines = [
            user(1, "<environment_context>\\n  <cwd>/Users/demo/dev/app</cwd>\\n</environment_context>"),
            user(2, "<user_instructions>be careful</user_instructions>"),
            user(3, "# AGENTS.md instructions for /Users/demo/dev/app\\n\\nRun tests."),
            user(4, "do the thing")
        ]
        try lines.joined(separator: "\n").write(to: url, atomically: true, encoding: .utf8)
        let events = try CodexParser().parse(file: url).events
        XCTAssertEqual(roles(events), [nil, nil, nil, .user])
    }

    func testGeminiRoles() throws {
        let events = try GeminiCLIParser()
            .parse(file: fixture("gemini/session-2026-06-02T17-32-test.json")).events

        XCTAssertEqual(roles(events), [.user, .assistant])
        assertOnlyMessagesHaveRoles(events)
    }

    func testCopilotRoles() throws {
        let events = try CopilotParser()
            .parse(file: fixture("copilot/5b1e2c3d-0000-4000-8000-00000000c0de/events.jsonl")).events

        XCTAssertEqual(roles(events), [.user, .assistant])
        assertOnlyMessagesHaveRoles(events)
    }

    func testOpencodeRoles() throws {
        let url = try makeDatabase("""
        CREATE TABLE session_v2 (id TEXT PRIMARY KEY, directory TEXT NOT NULL, time_created INTEGER NOT NULL,
            time_updated INTEGER NOT NULL, tokens_input INTEGER NOT NULL DEFAULT 0,
            tokens_output INTEGER NOT NULL DEFAULT 0, tokens_cache_read INTEGER NOT NULL DEFAULT 0);
        CREATE TABLE session_message (id TEXT PRIMARY KEY, session_id TEXT NOT NULL, type TEXT NOT NULL,
            seq INTEGER NOT NULL, time_created INTEGER NOT NULL, time_updated INTEGER NOT NULL, data TEXT NOT NULL);
        INSERT INTO session_v2 VALUES ('ses_1', '/Users/demo/dev/aurora', 1800000000000, 1800000600000, 0, 0, 0);
        INSERT INTO session_message VALUES ('m1', 'ses_1', 'user', 0, 1800000001000, 1800000001000,
            '{"text":"fix the test"}');
        INSERT INTO session_message VALUES ('m2', 'ses_1', 'assistant', 1, 1800000002000, 1800000002000,
            '{"content":[{"type":"reasoning","text":"hm"},{"type":"text","text":"On it."}]}');
        """, name: "opencode")
        let events = try OpencodeDatabaseParser().parse(database: url, since: nil).events

        XCTAssertEqual(roles(events), [.user, .assistant])
        assertOnlyMessagesHaveRoles(events)
    }

    func testCursorRoles() throws {
        let composer = "c0ffee00-0000-4000-8000-000000000002"
        let base = 1_800_000_000_000
        let url = try makeDatabase("""
        CREATE TABLE cursorDiskKV (key TEXT UNIQUE ON CONFLICT REPLACE, value BLOB);
        INSERT INTO cursorDiskKV VALUES ('composerData:\(composer)',
            '{"composerId":"\(composer)","createdAt":\(base),"lastUpdatedAt":\(base + 9000),"name":"Notes"}');
        INSERT INTO cursorDiskKV VALUES ('bubbleId:\(composer):b1',
            '{"type":1,"text":"make a folder","createdAt":\(base + 1000)}');
        INSERT INTO cursorDiskKV VALUES ('bubbleId:\(composer):b2',
            '{"type":2,"text":"Done.","createdAt":\(base + 2000)}');
        """, name: "cursor")
        let events = try CursorDatabaseParser().parse(database: url, since: nil).events
            .filter { $0.sessionId == composer }

        XCTAssertEqual(roles(events), [.user, .assistant])
        assertOnlyMessagesHaveRoles(events)
    }

    func testHermesRoles() throws {
        let start = Date().timeIntervalSince1970 - 600
        let url = try makeDatabase("""
        CREATE TABLE sessions (id TEXT PRIMARY KEY, source TEXT, cwd TEXT, model TEXT,
            started_at REAL NOT NULL, input_tokens INTEGER DEFAULT 0, output_tokens INTEGER DEFAULT 0);
        CREATE TABLE messages (id INTEGER PRIMARY KEY AUTOINCREMENT, session_id TEXT NOT NULL,
            role TEXT NOT NULL, content TEXT, tool_name TEXT, tool_calls TEXT,
            timestamp REAL NOT NULL, active INTEGER DEFAULT 1);
        INSERT INTO sessions VALUES ('s1', 'cli', '/Users/demo/dev/aurora', 'm', \(start), 0, 0);
        INSERT INTO messages (session_id, role, content, timestamp) VALUES ('s1', 'user', 'deploy', \(start + 1));
        INSERT INTO messages (session_id, role, content, tool_calls, timestamp) VALUES
            ('s1', 'assistant', '', '[{"id":"c1","name":"terminal","arguments":"{\\"command\\":\\"ls\\"}"}]', \(start + 2));
        """, name: "hermes")
        let events = try HermesDatabaseParser().parse(database: url, since: nil).events

        // Hermes keeps assistant prose out of the index (only its tool calls),
        // so the one message there is the user's.
        XCTAssertEqual(roles(events), [.user])
        assertOnlyMessagesHaveRoles(events)
    }

    // MARK: - Store

    func testRoleRoundTripsThroughTheStore() throws {
        let store = try EventStore(inMemory: true)
        func event(_ id: String, _ kind: EventKind, _ role: MessageRole?) -> Event {
            Event(
                id: id, ts: Date(timeIntervalSince1970: 1_800_000_000), agent: .claudeCode,
                sessionId: "s", kind: kind, preview: "text \(id)", role: role)
        }
        try store.insert(events: [
            event("a", .message, .user), event("b", .message, .assistant), event("c", .toolCall, nil)
        ])

        let stored = try store.events(ids: ["a", "b", "c"])
        XCTAssertEqual(stored.first { $0.id == "a" }?.role, .user)
        XCTAssertEqual(stored.first { $0.id == "b" }?.role, .assistant)
        XCTAssertEqual(stored.count, 3)
        XCTAssertNil(stored.first { $0.id == "c" }?.role)
        XCTAssertEqual(try store.event(id: "a")?.role, .user)
        XCTAssertEqual(
            try store.events(matching: EventQuery()).filter { $0.role == .assistant }.map(\.id),
            ["b"])
        XCTAssertEqual(try store.event(id: "a")?.withRisk([]).role, .user, "copies keep the role")
    }
}

extension MessageRoleTests {
    func testRedactionKeepsTheRole() {
        let event = Event(
            id: "r", ts: Date(timeIntervalSince1970: 1_800_000_000), agent: .codex,
            sessionId: "s", kind: .message, preview: "hello", role: .assistant)
        XCTAssertEqual(Redactor().redact(event).role, .assistant)
    }
}
