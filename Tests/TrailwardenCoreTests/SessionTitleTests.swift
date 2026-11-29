// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import SQLite3
@testable import TrailwardenCore
import XCTest

// swiftformat:disable wrap wrapArguments
/// Fixture sources: Claude Code 2.0.0 (`summary` and `ai-title` records), Codex CLI 0.60.0,
/// Gemini CLI session JSON, Copilot CLI 1.0.0; everything else is hand-written and synthetic.
final class SessionTitleTests: XCTestCase {
    private var temporaryDirectory: URL!

    override func setUpWithError() throws {
        temporaryDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("trailwarden-title-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: temporaryDirectory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: temporaryDirectory)
    }

    private func fixture(_ path: String) -> URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures/\(path)")
    }

    private func write(_ name: String, _ lines: [String]) throws -> URL {
        let url = temporaryDirectory.appendingPathComponent(name)
        try lines.joined(separator: "\n").write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    private func claudeUser(_ session: String, _ text: String) -> String {
        let escaped = text.replacingOccurrences(of: "\"", with: "\\\"")
        return """
        {"type":"user","sessionId":"\(session)","timestamp":"2026-11-25T08:00:00.000Z","cwd":"/tmp/demo","message":{"role":"user","content":"\(escaped)"}}
        """
    }

    // MARK: - Claude

    func testClaudeSummaryWins() throws {
        let result = try ClaudeCodeParser().parse(file: fixture("claude/titled.jsonl"))

        let title = try XCTUnwrap(result.titles["sess-title-1"])
        XCTAssertEqual(title.source, .summary)
        XCTAssertEqual(title.text, "Archive the notes", "the last title record wins, and beats the first message")
        XCTAssertEqual(result.skippedLines, 0)
    }

    func testClaudeSummaryWithoutSessionIdAttachesToTheFileSession() throws {
        let url = try write("summary-only.jsonl", [
            #"{"type":"summary","summary":"Plan the release","leafUuid":"x"}"#,
            claudeUser("sess-s", "hello there")
        ])
        let title = try XCTUnwrap(ClaudeCodeParser().parse(file: url).titles["sess-s"])
        XCTAssertEqual(title, SessionTitle(text: "Plan the release", source: .summary))
    }

    /// Claude Code 2.x: `{"type":"custom-title","customTitle":…,"sessionId":…}`.
    func testCustomTitleRecordIsASummaryTitle() throws {
        let url = try write("custom.jsonl", [
            claudeUser("sess-c", "hello there"),
            #"{"type":"custom-title","customTitle":"Ship the beta","sessionId":"sess-c"}"#
        ])
        let result = try ClaudeCodeParser().parse(file: url)
        XCTAssertEqual(result.titles["sess-c"], SessionTitle(text: "Ship the beta", source: .summary))
        XCTAssertEqual(result.skippedLines, 0)
    }

    func testReminderBlockBeforeThePromptIsSkipped() throws {
        let reminder = "<system-reminder>\\nline one\\nline two\\n</system-reminder>"
        let url = try write("blocks.jsonl", [
            """
            {"type":"user","sessionId":"sess-b","timestamp":"2026-11-25T08:00:00.000Z","message":{"role":"user","content":[{"type":"text","text":"\(reminder)"},{"type":"text","text":"fix the login test"}]}}
            """
        ])
        let result = try ClaudeCodeParser().parse(file: url)
        XCTAssertEqual(result.titles["sess-b"], SessionTitle(text: "fix the login test", source: .firstMessage))
    }

    func testFirstUserMessageFallback() throws {
        let claude = try ClaudeCodeParser().parse(file: fixture("claude/first-message.jsonl"))
        XCTAssertEqual(
            claude.titles["sess-title-2"],
            SessionTitle(text: "fix the flaky login test", source: .firstMessage),
            "meta, tool results and later prompts are skipped; the first line, whitespace collapsed")

        let codex = try CodexParser().parse(file: fixture(
            "codex/rollout-2026-11-25T09-00-00-7d3e9a41-0b2c-4f58-a6d1-3c5e8f1b2a90.jsonl"))
        XCTAssertEqual(
            codex.titles["7d3e9a41-0b2c-4f58-a6d1-3c5e8f1b2a90"],
            SessionTitle(text: "add a dark mode toggle", source: .firstMessage))

        let gemini = try GeminiCLIParser().parse(file: fixture("gemini/session-titled.json"))
        XCTAssertEqual(
            gemini.titles["gemini-title-session"],
            SessionTitle(text: "summarise the changelog", source: .firstMessage))

        let copilot = try CopilotParser().parse(file: fixture(
            "copilot-titled/9c2e4a10-0000-4000-8000-00000000beef/events.jsonl"))
        XCTAssertEqual(
            copilot.titles["9c2e4a10-0000-4000-8000-00000000beef"],
            SessionTitle(text: "write a README for the aurora project", source: .firstMessage))
    }

    func testDatabaseAgentsTitleFromTheFirstUserMessage() throws {
        // Hermes
        let hermes = temporaryDirectory.appendingPathComponent("hermes.db")
        try exec(hermes, """
        CREATE TABLE sessions (id TEXT PRIMARY KEY, source TEXT, cwd TEXT, model TEXT,
            started_at REAL NOT NULL, input_tokens INTEGER DEFAULT 0, output_tokens INTEGER DEFAULT 0);
        CREATE TABLE messages (id INTEGER PRIMARY KEY AUTOINCREMENT, session_id TEXT NOT NULL,
            role TEXT NOT NULL, content TEXT, tool_name TEXT, tool_calls TEXT,
            timestamp REAL NOT NULL, active INTEGER DEFAULT 1);
        INSERT INTO sessions VALUES ('h1', 'cli', '/tmp/h', 'm', 1800000000, 0, 0);
        INSERT INTO messages (session_id, role, content, timestamp) VALUES
            ('h1', 'user', 'deploy the beta', 1800000001), ('h1', 'user', 'and then rest', 1800000002);
        """)
        let hermesResult = try HermesDatabaseParser().parse(database: hermes, since: nil)
        XCTAssertEqual(hermesResult.titles["h1"], SessionTitle(text: "deploy the beta", source: .firstMessage))

        // opencode
        let opencode = temporaryDirectory.appendingPathComponent("opencode.db")
        try exec(opencode, """
        CREATE TABLE session_v2 (id TEXT PRIMARY KEY, directory TEXT NOT NULL, time_created INTEGER NOT NULL,
            time_updated INTEGER NOT NULL, tokens_input INTEGER NOT NULL DEFAULT 0,
            tokens_output INTEGER NOT NULL DEFAULT 0, tokens_cache_read INTEGER NOT NULL DEFAULT 0);
        CREATE TABLE session_message (id TEXT PRIMARY KEY, session_id TEXT NOT NULL, type TEXT NOT NULL,
            seq INTEGER NOT NULL, time_created INTEGER NOT NULL, time_updated INTEGER NOT NULL, data TEXT NOT NULL);
        INSERT INTO session_v2 VALUES ('o1', '/tmp/o', 1800000000000, 1800000600000, 0, 0, 0);
        INSERT INTO session_message VALUES ('m1', 'o1', 'user', 0, 1800000001000, 1800000001000, '{"text":"fix the flaky test"}');
        INSERT INTO session_message VALUES ('m2', 'o1', 'user', 1, 1800000002000, 1800000002000, '{"text":"later"}');
        """)
        let opencodeResult = try OpencodeDatabaseParser().parse(database: opencode, since: nil)
        XCTAssertEqual(opencodeResult.titles["o1"], SessionTitle(text: "fix the flaky test", source: .firstMessage))

        // Cursor
        let cursor = temporaryDirectory.appendingPathComponent("cursor.vscdb")
        try exec(cursor, """
        CREATE TABLE cursorDiskKV (key TEXT UNIQUE ON CONFLICT REPLACE, value BLOB);
        INSERT INTO cursorDiskKV VALUES ('composerData:c1', '{"createdAt":1800000000000,"lastUpdatedAt":1800000009000}');
        INSERT INTO cursorDiskKV VALUES ('bubbleId:c1:b2', '{"type":1,"text":"second prompt","createdAt":"2027-01-15T08:00:05.000Z"}');
        INSERT INTO cursorDiskKV VALUES ('bubbleId:c1:b1', '{"type":1,"text":"make a notes folder","createdAt":"2027-01-15T08:00:01.000Z"}');
        INSERT INTO cursorDiskKV VALUES ('bubbleId:c1:b3', '{"type":2,"text":"assistant reply","createdAt":"2027-01-15T08:00:02.000Z"}');
        """)
        let cursorResult = try CursorDatabaseParser().parse(database: cursor, since: nil)
        XCTAssertEqual(cursorResult.titles["c1"], SessionTitle(text: "make a notes folder", source: .firstMessage))
    }

    private func exec(_ url: URL, _ sql: String) throws {
        var handle: OpaquePointer?
        XCTAssertEqual(sqlite3_open(url.path, &handle), SQLITE_OK)
        defer { sqlite3_close(handle) }
        XCTAssertEqual(sqlite3_exec(handle, sql, nil, nil, nil), SQLITE_OK)
    }

    // MARK: - Shaping

    func testTitleIsTrimmedAndRedacted() throws {
        // Built at runtime: a literal secret-shaped string would trip the secret scanner.
        let token = "sk-" + "proj-" + String(repeating: "Ab3dE9", count: 6)
        let redacted = try XCTUnwrap(SessionTitle.fromFirstMessage("use \(token) for the deploy"))
        XCTAssertFalse(redacted.text.contains(token))
        XCTAssertTrue(redacted.text.hasSuffix("for the deploy"))

        let long = Array(repeating: "wordy", count: 40).joined(separator: " ")
        XCTAssertEqual(long.count, 239)
        let cut = try XCTUnwrap(SessionTitle.fromFirstMessage(long))
        XCTAssertLessThanOrEqual(cut.text.count, 61)
        XCTAssertTrue(cut.text.hasSuffix("…"))
        XCTAssertFalse(cut.text.dropLast().hasSuffix(" "))
        XCTAssertTrue(cut.text.dropLast().split(separator: " ").allSatisfy { $0 == "wordy" }, "cut on a word")

        XCTAssertEqual(SessionTitle.fromFirstMessage("short one")?.text, "short one")
    }

    func testEmptySessionHasNoTitle() throws {
        XCTAssertNil(SessionTitle.fromFirstMessage(""))
        XCTAssertNil(SessionTitle.fromFirstMessage("  \n \t\n"))
        XCTAssertNil(SessionTitle.fromFirstMessage("<system-reminder>be brief</system-reminder>"))

        let url = try write("empty.jsonl", [
            #"{"type":"assistant","sessionId":"e1","timestamp":"2026-11-25T08:00:00.000Z","message":{"role":"assistant","content":[{"type":"text","text":"hi"}]}}"#
        ])
        XCTAssertTrue(try ClaudeCodeParser().parse(file: url).titles.isEmpty)

        let store = try EventStore(inMemory: true)
        _ = try store.insert(events: ClaudeCodeParser().parse(file: url).events)
        XCTAssertNil(try store.sessions().first?.title)
    }

    // MARK: - Store

    func testSetSessionTitleNeverDowngradesASummary() throws {
        let store = try EventStore(inMemory: true)
        let result = try ClaudeCodeParser().parse(file: fixture("claude/first-message.jsonl"))
        _ = try store.insert(events: result.events)

        try store.setSessionTitle(SessionTitle(text: "first", source: .firstMessage), for: "sess-title-2")
        XCTAssertEqual(try store.sessions().first?.title, "first")
        try store.setSessionTitle(SessionTitle(text: "named", source: .summary), for: "sess-title-2")
        XCTAssertEqual(try store.sessions().first?.title, "named")
        try store.setSessionTitle(
            SessionTitle(text: "other first", source: .firstMessage), for: "sess-title-2")
        XCTAssertEqual(try store.sessions().first?.title, "named")
    }

    func testTitleSurvivesRefreshAndRescan() throws {
        let store = try EventStore(inMemory: true)
        let directory = temporaryDirectory.appendingPathComponent("projects", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try FileManager.default.copyItem(
            at: fixture("claude/titled.jsonl"), to: directory.appendingPathComponent("titled.jsonl"))
        let roots = [ScanRoot(directory: directory, parser: ClaudeCodeParser())]

        _ = try TranscriptScanner(store: store).scan(roots: roots)
        XCTAssertEqual(try store.sessions().first?.title, "Archive the notes")

        try store.refreshSession("sess-title-1")
        XCTAssertEqual(try store.sessions().first?.title, "Archive the notes")

        try store.requestFullReread()
        let again = try TranscriptScanner(store: store).scan(roots: roots)
        XCTAssertEqual(again.filesParsed, 1, "the file was really read again")
        XCTAssertEqual(try store.sessions().count, 1)
        XCTAssertEqual(try store.sessions().first?.title, "Archive the notes")
    }

    func testV9MigrationForcesOneRereadSoOldSessionsGetTitles() throws {
        let url = temporaryDirectory.appendingPathComponent("old.sqlite")
        let directory = temporaryDirectory.appendingPathComponent("projects", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try FileManager.default.copyItem(
            at: fixture("claude/titled.jsonl"), to: directory.appendingPathComponent("titled.jsonl"))
        let roots = [ScanRoot(directory: directory, parser: ClaudeCodeParser())]

        // A schema 8 index that already knows the file, with no titles.
        let old = try EventStore(url: url)
        _ = try TranscriptScanner(store: old).scan(roots: roots)
        _ = try old.prepareRowStatement("UPDATE sessions SET title = NULL, title_source = NULL").step()
        _ = try old.prepareRowStatement("PRAGMA user_version = 8").step()

        let upgraded = try EventStore(url: url)
        XCTAssertNil(try upgraded.sessions().first?.title)
        let report = try TranscriptScanner(store: upgraded).scan(roots: roots)
        XCTAssertEqual(report.filesParsed, 1, "the signature was forgotten")
        XCTAssertEqual(try upgraded.sessions().first?.title, "Archive the notes")
        XCTAssertEqual(try upgraded.sessions().count, 1)
    }

    /// The Codex app sends page context as an `<external_…>` user message. It
    /// is neither a title nor a prompt, and an index read before this was known
    /// is repaired once: the stale title is replaced by the real first prompt.
    func testCodexExternalContextIsRepairedOutOfTitlesAndPrompts() throws {
        XCTAssertNil(SessionTitle.fromFirstMessage("<external_codex_apps_open_page>{\"page_id\":null}</external>"))
        XCTAssertTrue(SessionTitle.isHarnessText("<external_codex_apps_open_page>{}"))

        let url = temporaryDirectory.appendingPathComponent("codex.sqlite")
        let store = try EventStore(url: url)
        let start = Date(timeIntervalSince1970: 1_795_000_000)
        try store.insert(events: [
            Event(
                id: "c1", ts: start, agent: .codex, sessionId: "s1", kind: .message,
                preview: "<external_codex_apps_open_page>{\"page_id\":null}</external_codex_apps_open_page>",
                role: .user),
            Event(
                id: "c2", ts: start.addingTimeInterval(1), agent: .codex, sessionId: "s1", kind: .message,
                preview: "Fix the flaky settle test", role: .user)
        ])
        _ = try store.prepareRowStatement("""
        UPDATE sessions SET title = '<external_codex_apps_open_page>{"page_id":null}', title_source = 'firstMessage'
        """).step()
        _ = try store.prepareRowStatement("DELETE FROM meta WHERE key = 'repair.harness-titles-0.9'").step()
        XCTAssertTrue(EventStore.needsUpgrade(at: url))

        let repaired = try EventStore(url: url)
        XCTAssertEqual(try repaired.sessions().first?.title, "Fix the flaky settle test")
        let roles = try repaired.prepareRowStatement("SELECT COUNT(*) FROM events WHERE role = 'user'")
        XCTAssertTrue(try roles.step())
        XCTAssertEqual(roles.int(0), 1, "the context message is no longer a prompt")
        XCTAssertFalse(EventStore.needsUpgrade(at: url))
    }

    func testReviewAndAllowanceSurviveRescanAndMigration() throws {
        let directory = temporaryDirectory.appendingPathComponent("risky", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let risky = """
        {"type":"assistant","sessionId":"sess-r","timestamp":"2026-11-25T08:00:02.000Z","cwd":"/tmp/demo","message":{"role":"assistant","content":[{"type":"tool_use","id":"toolu_1","name":"Bash","input":{"command":"rm -rf /","description":"wipe"}}]}}
        """
        let lines = [
            claudeUser("sess-r", "clean the disk"),
            risky,
            #"{"type":"custom-title","customTitle":"Disk cleanup","sessionId":"sess-r"}"#
        ]
        try (lines.joined(separator: "\n") + "\n")
            .write(to: directory.appendingPathComponent("r.jsonl"), atomically: true, encoding: .utf8)
        let roots = [ScanRoot(directory: directory, parser: ClaudeCodeParser())]
        let url = temporaryDirectory.appendingPathComponent("survive.sqlite")

        func scanner(_ store: EventStore) throws -> TranscriptScanner {
            try TranscriptScanner(store: store, rules: RuleEngine.builtIn())
        }
        let store = try EventStore(url: url)
        _ = try scanner(store).scan(roots: roots)
        let found = try XCTUnwrap(store.events(matching: EventQuery()).first { !$0.risk.isEmpty })
        let key = try FindingKey.event(found.id, rule: XCTUnwrap(found.risk.first).ruleId)
        try store.setReview(.expected, for: key)
        try store.addAllowance(Allowance(ruleId: "R-keep", scope: .everywhere, until: nil))

        func assertIntact(_ store: EventStore, _ message: String) throws {
            XCTAssertEqual(try store.reviewStates(for: [key]), [key: .expected], message)
            XCTAssertEqual(try store.allowances().map(\.ruleId), ["R-keep"], message)
            XCTAssertEqual(try store.sessions().first?.title, "Disk cleanup", message)
        }
        try store.requestFullReread()
        XCTAssertEqual(try scanner(store).scan(roots: roots).filesParsed, 1)
        try assertIntact(store, "after a forced reread")

        // The v9 migration path: back to schema 8, reopen, rescan.
        _ = try store.prepareRowStatement("PRAGMA user_version = 8").step()
        let upgraded = try EventStore(url: url)
        XCTAssertEqual(try scanner(upgraded).scan(roots: roots).filesParsed, 1)
        try assertIntact(upgraded, "after the migration")

        let reopened = try EventStore(url: url)
        let third = try scanner(reopened).scan(roots: roots)
        XCTAssertEqual(third.filesParsed, 0, "no second full reread")
        XCTAssertEqual(third.filesUnchanged, 1)
        try assertIntact(reopened, "after a plain reopen")
    }
}
