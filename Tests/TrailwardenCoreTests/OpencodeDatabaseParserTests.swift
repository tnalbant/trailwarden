// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import SQLite3
@testable import TrailwardenCore
import XCTest

/// A synthetic opencode database with the columns the real one has (only the
/// ones the parser reads), and messages shaped like real assistant turns.
final class OpencodeDatabaseParserTests: XCTestCase {
    private var url: URL!

    override func setUpWithError() throws {
        url = FileManager.default.temporaryDirectory
            .appendingPathComponent("opencode-\(UUID().uuidString).db")
        var handle: OpaquePointer?
        XCTAssertEqual(sqlite3_open(url.path, &handle), SQLITE_OK)
        defer { sqlite3_close(handle) }
        let schema = """
        CREATE TABLE session_v2 (id TEXT PRIMARY KEY, directory TEXT NOT NULL, time_created INTEGER NOT NULL,
            time_updated INTEGER NOT NULL, tokens_input INTEGER NOT NULL DEFAULT 0,
            tokens_output INTEGER NOT NULL DEFAULT 0, tokens_cache_read INTEGER NOT NULL DEFAULT 0);
        CREATE TABLE session_message (id TEXT PRIMARY KEY, session_id TEXT NOT NULL, type TEXT NOT NULL,
            seq INTEGER NOT NULL, time_created INTEGER NOT NULL, time_updated INTEGER NOT NULL, data TEXT NOT NULL);
        CREATE TABLE credential (id TEXT, secret TEXT);
        INSERT INTO credential VALUES ('c', 'never-read');
        INSERT INTO session_v2 VALUES ('ses_1', '/Users/demo/dev/aurora', 1800000000000, 1800000600000, 1200, 300, 800);
        """
        XCTAssertEqual(sqlite3_exec(handle, schema, nil, nil, nil), SQLITE_OK)
        let messages: [(String, String, Int, String)] = [
            ("msg_1", "user", 1_800_000_001_000, #"{"text":"fix the flaky test","time":{"created":1}}"#),
            ("msg_2", "assistant", 1_800_000_002_000, """
            {"content":[
              {"type":"reasoning","text":"thinking"},
              {"type":"text","text":"Running the tests."},
              {"type":"tool","id":"t1","name":"shell","state":{"status":"completed",
                "input":{"command":"git push --force origin main","workdir":"/Users/demo/dev/aurora"}}},
              {"type":"tool","id":"t2","name":"edit","state":{"input":{"file_path":"/Users/demo/dev/aurora/App.swift",
                "oldString":"a","newString":"b"}}},
              {"type":"tool","id":"t3","name":"grep","state":{"input":{"pattern":"rm -rf ~","path":"src"}}},
              {"type":"tool","id":"t4","name":"read","state":{"input":{"path":"/Users/demo/dev/aurora/.env"}}}
            ]}
            """),
            ("msg_3", "idle", 1_800_000_003_000, #"{"outcome":"done"}"#),
            ("msg_4", "assistant", 1_800_000_004_000, "not json")
        ]
        for (index, message) in messages.enumerated() {
            var statement: OpaquePointer?
            sqlite3_prepare_v2(
                handle,
                "INSERT INTO session_message VALUES (?,?,?,?,?,?,?)",
                -1,
                &statement,
                nil)
            let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
            sqlite3_bind_text(statement, 1, message.0, -1, transient)
            sqlite3_bind_text(statement, 2, "ses_1", -1, transient)
            sqlite3_bind_text(statement, 3, message.1, -1, transient)
            sqlite3_bind_int64(statement, 4, Int64(index))
            sqlite3_bind_int64(statement, 5, Int64(message.2))
            sqlite3_bind_int64(statement, 6, Int64(message.2))
            sqlite3_bind_text(statement, 7, message.3, -1, transient)
            XCTAssertEqual(sqlite3_step(statement), SQLITE_DONE)
            sqlite3_finalize(statement)
        }
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: url)
    }

    func testMessagesToolsAndTokensAreRead() throws {
        let result = try OpencodeDatabaseParser().parse(database: url, since: nil)

        XCTAssertEqual(result.skippedLines, 1, "the broken JSON row is counted, not fatal")
        XCTAssertEqual(result.events.filter { $0.kind == .message }.map(\.preview), [
            "fix the flaky test", "Running the tests."
        ])
        let tools = result.events.filter { $0.kind == .toolCall }
        XCTAssertEqual(tools.map(\.tool), ["shell", "edit", "grep", "read"])
        XCTAssertEqual(tools[0].command, "git push --force origin main")
        XCTAssertEqual(tools[1].paths, ["/Users/demo/dev/aurora/App.swift"])
        XCTAssertNil(tools[2].command, "a grep pattern is not a command that ran")
        XCTAssertTrue(tools.allSatisfy { $0.cwd == "/Users/demo/dev/aurora" && $0.agent == .opencode })

        let tokens = try XCTUnwrap(result.events.first { $0.kind == .tokenUsage })
        XCTAssertEqual(tokens.preview, "tokens: 2000 in / 300 out (cache read 800)")
        XCTAssertEqual(tokens.usage, TokenCount(input: 1200, output: 300, cacheRead: 800))
    }

    func testRulesSeeTheShellCommandAndTheFiles() throws {
        let engine = try RuleEngine.builtIn()
        let tools = try OpencodeDatabaseParser().parse(database: url, since: nil).events
            .filter { $0.kind == .toolCall }
        XCTAssertEqual(tools.map { Set(engine.hits(for: $0).map(\.ruleId)) }, [["R5"], [], [], ["R11"]])
    }

    func testEventIDsAreStableAcrossReads() throws {
        let first = try OpencodeDatabaseParser().parse(database: url, since: nil).events.map(\.id)
        let second = try OpencodeDatabaseParser().parse(database: url, since: nil).events.map(\.id)
        XCTAssertEqual(first, second)
    }

    func testAWatermarkSkipsOldMessagesButKeepsTheRereadWindow() throws {
        let afterEverything = Date(timeIntervalSince1970: 1_800_000_010)
        let recent = try OpencodeDatabaseParser().parse(database: url, since: afterEverything).events
        XCTAssertFalse(recent.isEmpty, "a running turn is re-read inside the window")

        let muchLater = afterEverything.addingTimeInterval(OpencodeDatabaseParser.rereadWindow + 3600)
        XCTAssertTrue(try OpencodeDatabaseParser().parse(database: url, since: muchLater).events.isEmpty)
    }

    func testAMissingDatabaseIsNotAnError() throws {
        let missing = URL(fileURLWithPath: "/nonexistent/opencode.db")
        XCTAssertTrue(try OpencodeDatabaseParser().parse(database: missing, since: nil).events.isEmpty)
    }

    // MARK: - Schema changes

    /// Runs SQL against the fixture, to shape it like a newer or older opencode.
    private func alter(_ sql: String) {
        var handle: OpaquePointer?
        XCTAssertEqual(sqlite3_open(url.path, &handle), SQLITE_OK)
        defer { sqlite3_close(handle) }
        XCTAssertEqual(sqlite3_exec(handle, sql, nil, nil, nil), SQLITE_OK, sql)
    }

    func testMessagesWithoutSeqAndSessionsWithoutUpdateTimeAreRead() throws {
        alter("ALTER TABLE session_message DROP COLUMN seq; ALTER TABLE session_v2 DROP COLUMN time_updated")
        let result = try OpencodeDatabaseParser().parse(database: url, since: nil)
        XCTAssertEqual(
            result.events.filter { $0.kind == .toolCall }.map(\.tool),
            ["shell", "edit", "grep", "read"])
        XCTAssertNotNil(result.events.first { $0.kind == .tokenUsage })
    }

    func testWithoutAMessageTableTheTokenCountersStillCount() throws {
        alter("ALTER TABLE session_message RENAME TO session_message_v3")
        let result = try OpencodeDatabaseParser().parse(database: url, since: nil)
        XCTAssertEqual(result.events.map(\.kind), [.tokenUsage])
    }

    func testWithoutASessionTableTheCallsStillCount() throws {
        alter("ALTER TABLE session_v2 RENAME TO session_v3")
        let result = try OpencodeDatabaseParser().parse(database: url, since: nil)
        XCTAssertEqual(result.events.filter { $0.kind == .toolCall }.count, 4)
        XCTAssertTrue(result.events.allSatisfy { $0.cwd == nil })
    }

    func testAnUnknownLayoutIsReported() {
        alter(
            "ALTER TABLE session_v2 RENAME TO session_v3; ALTER TABLE session_message RENAME COLUMN data TO body")
        XCTAssertThrowsError(try OpencodeDatabaseParser().parse(database: url, since: nil)) { error in
            XCTAssertTrue("\(error)".contains("unknown table layout"), "\(error)")
        }
    }

    // MARK: - Tokens per message

    private func addCountedMessages() {
        let day = 86_400_000
        alter("""
        INSERT INTO session_message VALUES
          ('msg_a', 'ses_1', 'assistant', 10, 1800000006000, 1800000006000,
           '{"content":[],"model":{"id":"big-model","providerID":"p"},
             "tokens":{"input":100,"output":20,"reasoning":5,"cache":{"read":1000,"write":7}}}'),
          ('msg_b', 'ses_1', 'compaction', 11, \(1_800_000_006_000 + day), \(1_800_000_006_000 + day),
           '{"model":{"id":"small-model"},"tokens":{"input":30,"output":3,"reasoning":0,"cache":{"read":0,"write":0}}}'),
          ('msg_c', 'ses_1', 'assistant', 12, 1800000007000, 1800000007000,
           '{"content":[],"model":{"id":"big-model"},
             "tokens":{"input":0,"output":0,"reasoning":0,"cache":{"read":0,"write":0}}}');
        """)
    }

    /// Each message counts on its own day and under its own model, and the total
    /// of the session, which names one model for all of it, does not count too.
    func testTokensAreCountedPerMessage() throws {
        addCountedMessages()
        let result = try OpencodeDatabaseParser().parse(database: url, since: nil)
        let tokens = result.events.filter { $0.kind == .tokenUsage }
        XCTAssertEqual(tokens.map(\.id), ["opencode:msg_a:tokens", "opencode:msg_b:tokens"])
        XCTAssertEqual(tokens.map(\.usage), [
            TokenCount(
                model: "big-model",
                input: 100,
                output: 25,
                cacheRead: 1000,
                cacheWrite: 7,
                reasoning: 5),
            TokenCount(model: "small-model", input: 30, output: 3)
        ])
        XCTAssertEqual(tokens[1].ts, Date(timeIntervalSince1970: 1_800_000_006 + 86400))
        XCTAssertTrue(tokens.allSatisfy { $0.sessionId == "ses_1" && $0.cwd == "/Users/demo/dev/aurora" })
        XCTAssertEqual(result.superseded, ["opencode:ses_1:tokens"])
    }

    /// An index that already holds the session's total loses it with the reread.
    func testTheCountPerMessageReplacesAStoredTotal() throws {
        let store = try EventStore(inMemory: true)
        let source = DatabaseSource(database: url, parser: OpencodeDatabaseParser())
        _ = try TranscriptScanner(store: store).scan(roots: [], databases: [source])
        XCTAssertNotNil(try store.event(id: "opencode:ses_1:tokens"), "no message carries a count yet")

        addCountedMessages()
        _ = try TranscriptScanner(store: store).scan(roots: [], databases: [source])
        XCTAssertNil(try store.event(id: "opencode:ses_1:tokens"))
        XCTAssertNotNil(try store.event(id: "opencode:msg_a:tokens"))
    }

    /// A session still open whose counted messages are all older than the window
    /// a pass reads must not get its total back.
    func testATotalDoesNotReturnWhenOnlyOldMessagesCarryCounts() throws {
        addCountedMessages()
        alter("UPDATE session_v2 SET time_updated = 1900000000000")
        let later = Date(timeIntervalSince1970: 1_890_000_000)
        let result = try OpencodeDatabaseParser().parse(database: url, since: later)
        XCTAssertTrue(result.events.isEmpty)
    }

    /// The count of a turn that waited for an answer comes long after its message.
    func testALateCountOfAnOldMessageIsRead() throws {
        addCountedMessages()
        alter("UPDATE session_message SET time_updated = 1900000000000 WHERE id = 'msg_a'")
        let result = try OpencodeDatabaseParser().parse(
            database: url, since: Date(timeIntervalSince1970: 1_900_000_000))
        XCTAssertEqual(result.events.map(\.id), ["opencode:msg_a:tokens"])
    }

    // MARK: - Parts in their own table (newer opencode)

    /// Newer opencode leaves an assistant message's `content` empty and writes each
    /// part as a row of `session_part`, with the same JSON a `content` entry had.
    private func addPartTable(message: String = "msg_5", messageTime: Int = 1_800_000_005_000) {
        alter("""
        CREATE TABLE session_part (message_id TEXT NOT NULL, session_id TEXT NOT NULL, ordinal INTEGER NOT NULL,
            type TEXT NOT NULL, call_id TEXT, time_created INTEGER NOT NULL, time_updated INTEGER NOT NULL,
            data TEXT NOT NULL, PRIMARY KEY (message_id, ordinal));
        INSERT INTO session_message VALUES ('\(message)', 'ses_1', 'assistant', 9, \(messageTime), \(messageTime),
            '{"content":[],"finish":"tool-calls"}');
        INSERT INTO session_part VALUES
          ('\(message)', 'ses_1', 0, 'reasoning', NULL, 1800000005100, 1800000005100,
           '{"type":"reasoning","text":"thinking"}'),
          ('\(message)', 'ses_1', 1, 'text', NULL, 1800000005200, 1800000005200,
           '{"type":"text","text":"Installing it."}'),
          ('\(message)', 'ses_1', 2, 'tool', 'c1', 1800000005300, 1800000009000,
           '{"type":"tool","id":"c1","name":"shell","state":{"status":"completed",
             "input":{"command":"brew install --cask example-app"}},"time":{"created":1800000005300}}'),
          ('\(message)', 'ses_1', 3, 'tool', 'c2', 1800000005400, 1800000005400,
           '{"type":"tool","id":"c2","name":"read","state":{"status":"completed",
             "input":{"path":"/Users/demo/dev/aurora/README.md"}}}'),
          ('\(message)', 'ses_1', 4, 'tool', 'c3', 1800000005500, 1800000005500, 'not json');
        """)
    }

    func testPartsInTheirOwnTableAreRead() throws {
        addPartTable()
        let result = try OpencodeDatabaseParser().parse(database: url, since: nil)

        XCTAssertEqual(result.skippedLines, 2, "the broken message and the broken part are counted")
        let fromParts = result.events.filter { $0.id.hasPrefix("opencode:msg_5:") }
        XCTAssertEqual(fromParts.map(\.id), ["opencode:msg_5:1", "opencode:msg_5:2", "opencode:msg_5:3"])
        guard fromParts.count == 3 else { return }
        XCTAssertEqual(fromParts[0].kind, .message)
        XCTAssertEqual(fromParts[0].role, .assistant)
        XCTAssertEqual(fromParts[0].preview, "Installing it.")
        XCTAssertEqual(fromParts[1].command, "brew install --cask example-app")
        XCTAssertEqual(fromParts[1].ts, Date(timeIntervalSince1970: 1_800_000_005.3))
        XCTAssertEqual(fromParts[2].paths, ["/Users/demo/dev/aurora/README.md"])
        XCTAssertTrue(fromParts.allSatisfy { $0.cwd == "/Users/demo/dev/aurora" && $0.sessionId == "ses_1" })

        let tools = result.events.filter { $0.kind == .toolCall }.map(\.tool)
        XCTAssertEqual(
            tools,
            ["shell", "edit", "grep", "read", "shell", "read"],
            "inline parts are still read")
    }

    /// A turn that resumes long after its message was written adds parts with
    /// new times; the watermark follows the part, not the message.
    func testALatePartOfAnOldMessageIsRead() throws {
        addPartTable(message: "msg_old", messageTime: 1_700_000_000_000)
        let since = Date(timeIntervalSince1970: 1_800_000_008)
        let events = try OpencodeDatabaseParser().parse(database: url, since: since).events
        XCTAssertTrue(events.contains { $0.command == "brew install --cask example-app" })
    }

    func testWithOnlyThePartTableTheCallsStillCount() throws {
        addPartTable()
        alter("ALTER TABLE session_message RENAME TO session_message_v3")
        let tools = try OpencodeDatabaseParser().parse(database: url, since: nil).events
            .filter { $0.kind == .toolCall }
        XCTAssertEqual(tools.map(\.tool), ["shell", "read"])
    }

    func testADatabaseWithoutTheTablesYetIsEmpty() throws {
        alter("DROP TABLE session_v2; DROP TABLE session_message")
        XCTAssertTrue(try OpencodeDatabaseParser().parse(database: url, since: nil).events.isEmpty)
    }

    // MARK: - Coverage

    /// Assistant turns that say they ended by calling tools, with nothing in
    /// `content` and no part rows: what the index looks like when opencode
    /// moves its parts somewhere the parser does not read.
    private func addTurnsThatCalledTools(_ count: Int, from start: Int = 1_800_000_100_000) {
        let rows = (0 ..< count).map { index in
            "('turn_\(index)', 'ses_1', 'assistant', \(100 + index), \(start + index * 1000), "
                + "\(start + index * 1000), '{\"content\":[],\"finish\":\"tool-calls\"}')"
        }
        alter("INSERT INTO session_message VALUES " + rows.joined(separator: ", "))
    }

    func testTurnsThatCalledToolsButShowNoneAreReported() throws {
        addTurnsThatCalledTools(4)
        let result = try OpencodeDatabaseParser().parse(database: url, since: nil)
        XCTAssertEqual(result.gaps, [CoverageGap(agent: .opencode, unread: 4, expected: 4)])
        XCTAssertFalse(result.events.isEmpty, "what can be read is still kept")
    }

    func testAMovedPartTableIsReported() throws {
        addPartTable()
        addTurnsThatCalledTools(3)
        alter("ALTER TABLE session_part RENAME TO session_part_v3")
        let gaps = try OpencodeDatabaseParser().parse(database: url, since: nil).gaps
        XCTAssertEqual(gaps, [CoverageGap(agent: .opencode, unread: 4, expected: 4)])
    }

    /// The scan keeps what it could read and says what it could not, instead of
    /// a silent partial index.
    func testTheScanReportsTheGapAndKeepsTheRest() throws {
        addTurnsThatCalledTools(4)
        let store = try EventStore(inMemory: true)
        let source = DatabaseSource(database: url, parser: OpencodeDatabaseParser())
        let report = try TranscriptScanner(store: store).scan(roots: [], databases: [source])
        XCTAssertEqual(report.coverageGaps, [CoverageGap(agent: .opencode, unread: 4, expected: 4)])
        XCTAssertTrue(report.failures.isEmpty)
        XCTAssertGreaterThan(report.eventsStored, 0)
    }

    func testReadablePartsAreNoGap() throws {
        addPartTable()
        XCTAssertEqual(try OpencodeDatabaseParser().parse(database: url, since: nil).gaps, [])
    }

    /// An interrupted turn can end on `tool-calls` with no call recorded
    /// (about 1.6 % of the turns in a real history): a few are not a gap.
    func testAFewTurnsWithoutCallsAreNoGap() throws {
        addPartTable()
        addTurnsThatCalledTools(2)
        XCTAssertEqual(try OpencodeDatabaseParser().parse(database: url, since: nil).gaps, [])
    }

    /// Only the latest turns count: years of readable history must not hide
    /// that the newest ones are unreadable.
    func testOldReadableHistoryDoesNotHideANewGap() throws {
        let readable = (0 ..< 40).map { index in
            "('old_\(index)', 'ses_1', 'assistant', \(200 + index), \(1_700_000_000_000 + index), "
                + "\(1_700_000_000_000 + index), '{\"finish\":\"tool-calls\",\"content\":"
                + "[{\"type\":\"tool\",\"name\":\"shell\",\"state\":{\"input\":{\"command\":\"ls\"}}}]}')"
        }
        alter("INSERT INTO session_message VALUES " + readable.joined(separator: ", "))
        addTurnsThatCalledTools(OpencodeDatabaseParser.recentTurns)
        let gaps = try OpencodeDatabaseParser().parse(database: url, since: nil).gaps
        XCTAssertEqual(gaps.first?.unread, OpencodeDatabaseParser.recentTurns)
    }

    // MARK: - The app's "continue" notes (R36)

    /// The reader's message is at 1_800_000_001_000 (msg_1).
    private func addContinue(
        at millis: Int,
        text: String = "The server restarted while you were working. "
            + "Continue from where you left off without repeating completed work.")
    {
        let data = #"{"metadata":{"notice":"restart"},"text":"\#(text)"}"#
        alter(
            "INSERT INTO session_message VALUES ('msg_c', 'ses_1', 'synthetic', 50, \(millis), \(millis), '\(data)')")
    }

    private func continueEvent() throws -> Event? {
        try OpencodeDatabaseParser().parse(database: url, since: nil).events.first { $0.role == .harness }
    }

    func testAContinueHoursAfterTheReaderIsUnattended() throws {
        addContinue(at: 1_800_000_001_000 + 3 * 3_600_000)
        let note = try XCTUnwrap(continueEvent())
        XCTAssertEqual(note.id, "opencode:msg_c:0")
        XCTAssertEqual(note.kind, .message)
        XCTAssertEqual(note.tool, AutoContinue.Mark.unattended.rawValue)
        XCTAssertTrue(note.preview?.hasPrefix("The server restarted") ?? false)
    }

    func testAContinueMinutesAfterTheReaderIsAttended() throws {
        addContinue(
            at: 1_800_000_001_000 + 5 * 60000,
            text: "The previous response was interrupted. Continue from where you left off.")
        XCTAssertEqual(try continueEvent()?.tool, AutoContinue.Mark.attended.rawValue)
    }

    /// The incident: the agent asked whether to install, the reader closed the
    /// question, and a day later the app said "continue".
    func testAContinueAfterADismissedQuestionSaysSo() throws {
        addPartTable()
        alter("""
        INSERT INTO session_part VALUES ('msg_5', 'ses_1', 5, 'tool', 'q1', 1800000006000, 1800000006000,
          '{"type":"tool","id":"q1","name":"question","state":{"status":"error",
            "input":{"questions":[{"question":"Shall I install it?"}]},
            "error":{"type":"aborted","message":"The user dismissed this question"}}}');
        """)
        addContinue(at: 1_800_000_001_000 + 25 * 3_600_000)
        XCTAssertEqual(try continueEvent()?.tool, AutoContinue.Mark.afterDismissal.rawValue)
    }

    func testAnAnsweredQuestionIsNoDismissal() {
        let answered: [String: Any] = ["name": "question", "state": ["status": "completed"]]
        let declined: [String: Any] = [
            "name": "question",
            "state": ["status": "error", "error": "Rejected by user"]
        ]
        XCTAssertFalse(OpencodeDatabaseParser.wasDismissed(answered))
        XCTAssertTrue(OpencodeDatabaseParser.wasDismissed(declined))
    }

    /// Background results and subagent reports are the agent's own work.
    func testOtherSyntheticMessagesAreNotRead() throws {
        alter("""
        INSERT INTO session_message VALUES ('msg_b', 'ses_1', 'synthetic', 51, 1800090000000, 1800090000000,
          '{"metadata":{"source":"shell"},"text":"<background-result kind=\\"shell\\">done</background-result>"}')
        """)
        XCTAssertNil(try continueEvent())
    }
}
