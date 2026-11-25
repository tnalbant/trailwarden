// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import SQLite3
@testable import TrailwardenCore
import XCTest

/// Edits become redacted unified diffs, at most 16 KB each. Formats checked:
/// Claude Code 2.0 `Edit`/`MultiEdit`/`Write` tool_use blocks, Gemini CLI
/// `replace`/`write_file`, Copilot CLI `str_replace`/`create`, and the Cursor
/// and opencode databases, all through synthetic transcripts.
final class EditDiffTests: XCTestCase {
    private var cleanup: [URL] = []

    override func tearDownWithError() throws {
        for url in cleanup {
            try? FileManager.default.removeItem(at: url)
        }
    }

    private func temp(_ name: String, _ text: String) throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("editdiff-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        cleanup.append(directory)
        let url = directory.appendingPathComponent(name)
        try text.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    private func makeDatabase(_ sql: String) throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("editdiff-\(UUID().uuidString).db")
        cleanup.append(url)
        var handle: OpaquePointer?
        XCTAssertEqual(sqlite3_open(url.path, &handle), SQLITE_OK)
        defer { sqlite3_close(handle) }
        XCTAssertEqual(sqlite3_exec(handle, sql, nil, nil, nil), SQLITE_OK)
        return url
    }

    private func json(_ object: [String: Any]) throws -> String {
        let data = try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
        return String(decoding: data, as: UTF8.self)
    }

    // MARK: - EditDiff

    func testUnifiedDiffOfAOneLineEdit() {
        let diff = EditDiff.unified(path: "notes.txt", old: "a\nb\nc\n", new: "a\nB\nc\n")
        XCTAssertEqual(diff, """
        --- a/notes.txt
        +++ b/notes.txt
        @@ -1,3 +1,3 @@
         a
        -b
        +B
         c
        """)
    }

    func testHunksCarryThreeLinesOfContext() {
        let old = (1 ... 20).map { "line \($0)" }.joined(separator: "\n") + "\n"
        let new = old.replacingOccurrences(of: "line 10\n", with: "ten\n")
        let diff = EditDiff.unified(path: "f", old: old, new: new)
        XCTAssertTrue(diff.contains("@@ -7,7 +7,7 @@"), diff)
        XCTAssertFalse(diff.contains("line 6"), "only three lines of context")
        XCTAssertFalse(diff.contains("line 14"))
        XCTAssertTrue(diff.contains("-line 10\n+ten"))
    }

    func testWriteOfANewFileIsAllAdditions() {
        let diff = EditDiff.unified(path: "new.txt", old: "", new: "x\ny\n")
        XCTAssertEqual(diff, """
        --- a/new.txt
        +++ b/new.txt
        @@ -0,0 +1,2 @@
        +x
        +y
        """)
    }

    func testMultiEditJoinsHunks() {
        let first = EditDiff.unified(path: "f", old: "a\n", new: "b\n")
        let second = EditDiff.unified(path: "f", old: "c\n", new: "d\n")
        let joined = EditDiff.joined([first, second])
        XCTAssertEqual(joined, """
        --- a/f
        +++ b/f
        @@ -1,1 +1,1 @@
        -a
        +b
        @@ -1,1 +1,1 @@
        -c
        +d
        """)
    }

    func testDiffIsCappedAt16KB() {
        let big = String(repeating: "generated line of file content\n", count: 5_000_000 / 31)
        XCTAssertGreaterThan(big.utf8.count, 4_900_000)
        let started = Date()
        let capped = EditDiff.capped(EditDiff.unified(path: "big.txt", old: "", new: big))
        XCTAssertLessThan(Date().timeIntervalSince(started), 5, "a 5 MB write must stay fast")

        XCTAssertTrue(capped.truncated)
        XCTAssertLessThanOrEqual(capped.text.utf8.count, 16384)
        XCTAssertTrue(capped.text.hasSuffix("… (truncated)"))
        let body = capped.text.dropLast("… (truncated)".count)
        XCTAssertTrue(body.hasSuffix("\n"), "cut on a line boundary")
        XCTAssertTrue(body.split(separator: "\n").dropFirst(3)
            .allSatisfy { $0 == "+generated line of file content" })
    }

    func testShortDiffIsNotTruncated() {
        let capped = EditDiff.capped("--- a/x\n+++ b/x")
        XCTAssertFalse(capped.truncated)
        XCTAssertEqual(capped.text, "--- a/x\n+++ b/x")
    }

    func testOneHugeLineIsCutOnACharacterBoundary() {
        let capped = EditDiff.capped("+" + String(repeating: "é", count: 40000))
        XCTAssertTrue(capped.truncated)
        XCTAssertLessThanOrEqual(capped.text.utf8.count, 16384)
        XCTAssertTrue(capped.text.hasSuffix("… (truncated)"))
        XCTAssertFalse(capped.text.contains("\u{FFFD}"))
    }

    func testHugeBothSidedEditFallsBackToWholeFileHunk() {
        let old = (0 ..< 5000).map { "old \($0)" }.joined(separator: "\n")
        let new = (0 ..< 5000).map { "new \($0)" }.joined(separator: "\n")
        let started = Date()
        let diff = EditDiff.unified(path: "f", old: old, new: new)
        XCTAssertLessThan(Date().timeIntervalSince(started), 5)
        XCTAssertTrue(diff.contains("@@ -1,5000 +1,5000 @@"))
        XCTAssertTrue(diff.contains("-old 0\n-old 1"))
    }

    // MARK: - Parsers

    private func claudeLine(_ tool: String, _ input: [String: Any]) throws -> String {
        let block: [String: Any] = ["type": "tool_use", "id": "toolu_1", "name": tool, "input": input]
        return try """
        {"type":"assistant","sessionId":"s1","timestamp":"2026-11-14T08:00:02.000Z","cwd":"/Users/demo/dev/app","message":{"role":"assistant","content":[\(json(block))]}}
        """
    }

    private func claudeDiffs(_ lines: [String]) throws -> [String] {
        let url = try temp("s1.jsonl", lines.joined(separator: "\n") + "\n")
        return try ClaudeCodeParser().parse(file: url).events.compactMap(\.diff)
    }

    func testClaudeEditAndWriteAndMultiEdit() throws {
        let diffs = try claudeDiffs([
            claudeLine("Edit", [
                "file_path": "/Users/demo/dev/app/a.swift", "old_string": "let x = 1\n",
                "new_string": "let x = 2\n"
            ]),
            claudeLine("Write", ["file_path": "/Users/demo/dev/app/b.swift", "content": "let y = 3\n"]),
            claudeLine("MultiEdit", [
                "file_path": "/Users/demo/dev/app/c.swift",
                "edits": [
                    ["old_string": "one\n", "new_string": "uno\n"],
                    ["old_string": "two\n", "new_string": "dos\n"]
                ]
            ])
        ])
        XCTAssertEqual(diffs.count, 3)
        XCTAssertTrue(diffs[0].contains("-let x = 1\n+let x = 2"))
        XCTAssertTrue(diffs[1].contains("+let y = 3"))
        XCTAssertTrue(diffs[2].contains("+uno") && diffs[2].contains("+dos"))
        XCTAssertEqual(diffs[2].components(separatedBy: "--- a/").count, 2, "one header for a MultiEdit")
    }

    func testSecretInAnEditIsRedacted() throws {
        let token = "sk-" + String(repeating: "a", count: 32)
        let diffs = try claudeDiffs([
            claudeLine("Edit", [
                "file_path": "/Users/demo/dev/app/.env", "old_string": "KEY=\n",
                "new_string": "KEY=\(token)\n"
            ])
        ])
        let diff = try XCTUnwrap(diffs.first)
        XCTAssertFalse(diff.contains(token))
        XCTAssertTrue(diff.contains("+KEY="))

        // The scanner's event redaction covers the diff as well.
        let leaky = Event(
            id: "x", ts: Date(), agent: .claudeCode, sessionId: "s", kind: .toolCall,
            diff: "+KEY=\(token)")
        XCTAssertFalse(try XCTUnwrap(Redactor().redact(leaky).diff).contains(token))
        XCTAssertFalse(try XCTUnwrap(Redactor().redactForExport(leaky).diff).contains(token))
    }

    func testGeminiReplaceAndWriteFile() throws {
        let session: [String: Any] = [
            "sessionId": "g1", "startTime": "2026-06-02T17:32:00.000Z",
            "lastUpdated": "2026-06-02T17:40:00.000Z",
            "messages": [[
                "id": "m1", "timestamp": "2026-06-02T17:33:27.842Z", "type": "gemini", "content": "",
                "toolCalls": [
                    ["id": "r1", "name": "replace", "args": [
                        "file_path": "/Users/demo/dev/app/a.txt", "old_string": "foo\n", "new_string": "bar\n"
                    ]],
                    ["id": "w1", "name": "write_file", "args": [
                        "file_path": "/Users/demo/dev/app/b.txt", "content": "hello\n"
                    ]]
                ]
            ]]
        ]
        let url = try temp("session-2026-06-02T17-32-test.json", json(session))
        let diffs = try GeminiCLIParser().parse(file: url).events.compactMap(\.diff)
        XCTAssertEqual(diffs.count, 2)
        XCTAssertTrue(diffs[0].contains("-foo\n+bar"))
        XCTAssertTrue(diffs[1].contains("+hello"))
    }

    func testCopilotStrReplaceAndCreate() throws {
        func start(_ id: String, _ name: String, _ arguments: [String: Any]) throws -> String {
            try """
            {"type":"tool.execution_start","data":{"toolCallId":"\(id)","toolName":"\(name)","arguments":\(json(arguments))},"id":"e\(id)","timestamp":"2026-11-17T18:11:03.000Z"}
            """
        }
        let lines = try [
            """
            {"type":"session.start","data":{"sessionId":"c1","context":{"cwd":"/Users/demo/dev/app"}},"id":"e0","timestamp":"2026-11-17T18:10:54.082Z"}
            """,
            start(
                "1",
                "str_replace",
                ["path": "/Users/demo/dev/app/a.txt", "old_str": "foo\n", "new_str": "bar\n"]),
            start("2", "create", ["path": "/Users/demo/dev/app/b.txt", "file_text": "hello\n"])
        ]
        let url = try temp("events.jsonl", lines.joined(separator: "\n") + "\n")
        let diffs = try CopilotParser().parse(file: url).events.compactMap(\.diff)
        XCTAssertEqual(diffs.count, 2)
        XCTAssertTrue(diffs[0].contains("-foo\n+bar"))
        XCTAssertTrue(diffs[1].contains("+hello"))
    }

    func testOpencodeEditAndWrite() throws {
        let edit = try json(["content": [
            ["type": "tool", "name": "edit", "state": ["input": [
                "file_path": "/Users/demo/dev/app/a.txt", "old_string": "foo\n", "new_string": "bar\n"
            ]]],
            ["type": "tool", "name": "write", "state": ["input": [
                "file_path": "/Users/demo/dev/app/b.txt", "content": "hello\n"
            ]]]
        ]])
        let url = try makeDatabase("""
        CREATE TABLE session_v2 (id TEXT PRIMARY KEY, directory TEXT NOT NULL, time_created INTEGER NOT NULL,
            time_updated INTEGER NOT NULL, tokens_input INTEGER NOT NULL DEFAULT 0,
            tokens_output INTEGER NOT NULL DEFAULT 0, tokens_cache_read INTEGER NOT NULL DEFAULT 0);
        CREATE TABLE session_message (id TEXT PRIMARY KEY, session_id TEXT NOT NULL, type TEXT NOT NULL,
            seq INTEGER NOT NULL, time_created INTEGER NOT NULL, time_updated INTEGER NOT NULL, data TEXT NOT NULL);
        INSERT INTO session_v2 VALUES ('ses_1', '/Users/demo/dev/app', 1800000000000, 1800000600000, 0, 0, 0);
        INSERT INTO session_message VALUES ('m1', 'ses_1', 'assistant', 0, 1800000001000, 1800000001000,
            '\(edit.replacingOccurrences(of: "'", with: "''"))');
        """)
        let diffs = try OpencodeDatabaseParser().parse(database: url, since: nil).events.compactMap(\.diff)
        XCTAssertEqual(diffs.count, 2)
        XCTAssertTrue(diffs[0].contains("-foo\n+bar"))
        XCTAssertTrue(diffs[1].contains("+hello"))
    }

    func testCursorSearchReplaceAndWrite() throws {
        let composer = "c0ffee00-0000-4000-8000-000000000003"
        let base = 1_800_000_000_000
        func bubble(_ key: String, _ at: Int, _ name: String, _ params: [String: Any]) throws -> String {
            let data = try json([
                "createdAt": base + at,
                "toolFormerData": [
                    "name": name,
                    "status": "completed",
                    "params": json(params),
                    "rawArgs": "{}"
                ]
            ])
            return "INSERT INTO cursorDiskKV VALUES ('bubbleId:\(composer):\(key)', '\(data.replacingOccurrences(of: "'", with: "''"))');"
        }
        let url = try makeDatabase("""
        CREATE TABLE cursorDiskKV (key TEXT UNIQUE ON CONFLICT REPLACE, value BLOB);
        INSERT INTO cursorDiskKV VALUES ('composerData:\(composer)',
            '{"composerId":"\(composer)","createdAt":\(base),"lastUpdatedAt":\(base + 9000),"name":"Notes"}');
        \(bubble("b1", 1000, "search_replace", [
            "relativeWorkspacePath": "a.txt", "old_string": "foo\n", "new_string": "bar\n"
        ]))
        \(bubble("b2", 2000, "write", ["relativeWorkspacePath": "b.txt", "contents": "hello\n"]))
        """)
        let diffs = try CursorDatabaseParser().parse(database: url, since: nil).events
            .filter { $0.sessionId == composer }.compactMap(\.diff)
        XCTAssertEqual(diffs.count, 2)
        XCTAssertTrue(diffs[0].contains("-foo\n+bar"))
        XCTAssertTrue(diffs[1].contains("+hello"))
    }

    func testCodexPatchKeepsItsText() throws {
        let patch = "*** Begin Patch\n*** Update File: a.txt\n@@\n-foo\n+bar\n*** End Patch"
        let payload: [String: Any] = [
            "type": "custom_tool_call", "name": "apply_patch", "call_id": "k1", "input": patch
        ]
        let line = try """
        {"timestamp":"2026-11-14T09:00:03.000Z","type":"response_item","payload":\(json(payload))}
        """
        let name = "rollout-2026-11-14T09-00-00-3f2a1c8e-7b4d-4a11-9c2e-1f0b6d5a8e35.jsonl"
        let url = try temp(name, line + "\n")
        let events = try CodexParser().parse(file: url).events
        let diff = try XCTUnwrap(events.compactMap(\.diff).first)
        XCTAssertTrue(diff.contains("+bar"))
        XCTAssertTrue(diff.hasPrefix("*** Begin Patch"))
    }

    // MARK: - Store

    func testDiffRoundTripsThroughTheStore() throws {
        let store = try EventStore(inMemory: true)
        let stamp = Date(timeIntervalSince1970: 1_800_000_000)
        try store.insert(events: [
            Event(
                id: "d",
                ts: stamp,
                agent: .claudeCode,
                sessionId: "s",
                kind: .toolCall,
                preview: "a.txt",
                diff: "--- a/a.txt\n+++ b/a.txt\n@@ -1,1 +1,1 @@\n-x\n+y"),
            Event(id: "n", ts: stamp, agent: .claudeCode, sessionId: "s", kind: .toolCall, preview: "b")
        ])
        XCTAssertEqual(try store.event(id: "d")?.diff, "--- a/a.txt\n+++ b/a.txt\n@@ -1,1 +1,1 @@\n-x\n+y")
        XCTAssertNil(try store.event(id: "n")?.diff)
        XCTAssertEqual(try store.events(ids: ["d"]).first?.diff?.hasSuffix("+y"), true)
        XCTAssertEqual(
            try store.event(id: "d")?.withRisk([]).diff?.hasSuffix("+y"),
            true,
            "copies keep the diff")
        XCTAssertEqual(try store.event(id: "d")?.withCwd("/x").diff?.hasSuffix("+y"), true)
    }

    func testBinaryLookingWriteIsStoredMarked() throws {
        let binary = "MZ\u{0}\u{1}\u{2}header\nafter the nul, a line that must not vanish silently\n"
        let diff = try XCTUnwrap(EditDiff.fromToolInput(
            ["file_path": "/Users/demo/dev/app/tool.bin", "content": binary],
            path: "/Users/demo/dev/app/tool.bin"))
        XCTAssertFalse(diff.contains("\u{0}"))
        XCTAssertTrue(diff.hasSuffix("binary content, \(binary.utf8.count) bytes"))

        let patch = "*** Begin Patch\n*** Add File: x.bin\n+a\u{0}b\n*** End Patch"
        XCTAssertEqual(CodexParser.patchDiff(patch)?.hasPrefix("binary content, "), true)

        let store = try EventStore(inMemory: true)
        try store.insert(events: [
            Event(
                id: "b",
                ts: Date(timeIntervalSince1970: 1_800_000_000),
                agent: .claudeCode,
                sessionId: "s",
                kind: .toolCall,
                diff: diff),
            Event(
                id: "p",
                ts: Date(timeIntervalSince1970: 1_800_000_000),
                agent: .codex,
                sessionId: "s",
                kind: .toolCall,
                diff: CodexParser.patchDiff(patch))
        ])
        XCTAssertEqual(try store.event(id: "b")?.diff, diff, "the placeholder survives the round trip")
        XCTAssertEqual(try store.event(id: "p")?.diff?.hasPrefix("binary content, "), true)
    }

    func testNulLateInTheTextIsStillBinary() {
        let text = String(repeating: "a", count: 10000) + "\u{0}tail\n"
        XCTAssertTrue(EditDiff.looksBinary(text))
        XCTAssertEqual(EditDiff.stored(text), "binary content, \(text.utf8.count) bytes")
        XCTAssertFalse(EditDiff.looksBinary(String(repeating: "plain line\n", count: 2000)))
    }

    /// A list query never carries diffs (a turns load of thousands of edits);
    /// the single-event reads that show a change do.
    func testListQueriesLeaveTheDiffOut() throws {
        let store = try EventStore(inMemory: true)
        try store.insert(events: [
            Event(
                id: "d", ts: Date(timeIntervalSince1970: 1_800_000_000), agent: .claudeCode, sessionId: "s",
                kind: .toolCall, tool: "Edit", rawJSON: "{}", diff: "--- a/x\n+++ b/x\n-a\n+b")
        ])
        let listed = try XCTUnwrap(store.events(matching: EventQuery()).first)
        XCTAssertNil(listed.diff)
        XCTAssertEqual(listed.rawJSON, "{}", "the raw line still comes with a full list query")
        XCTAssertNotNil(try store.event(id: "d")?.diff)
        XCTAssertNotNil(try store.events(ids: ["d"]).first?.diff)
    }
}
