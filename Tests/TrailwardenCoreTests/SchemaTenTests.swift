// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

@testable import TrailwardenCore
import XCTest

/// Schema 10 adds message roles, edit diffs, quota samples and a search index that also covers paths.
final class SchemaTenTests: XCTestCase {
    private var temporaryDirectory: URL!

    override func setUpWithError() throws {
        temporaryDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("trailwarden-schema10-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: temporaryDirectory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: temporaryDirectory)
    }

    private func run(_ store: EventStore, _ sql: String) throws {
        _ = try store.prepareRowStatement(sql).step()
    }

    /// Writes a schema 9 file: the ten-only columns and table are gone, the old
    /// three-column search index and its triggers are back.
    private func makeSchemaNineFile(prepare: (EventStore) throws -> Void = { _ in }) throws -> URL {
        let url = temporaryDirectory.appendingPathComponent("trailwarden.sqlite")
        let store = try EventStore(url: url)
        try prepare(store)
        try run(store, "DROP TABLE quota_samples")
        for trigger in ["events_ai", "events_ad", "events_au"] {
            try run(store, "DROP TRIGGER \(trigger)")
        }
        try run(store, "DROP TABLE events_fts")
        try run(store, "ALTER TABLE events DROP COLUMN role")
        try run(store, "ALTER TABLE events DROP COLUMN diff")
        try run(store, """
        CREATE VIRTUAL TABLE events_fts USING fts5(
            preview, command, tool,
            content = 'events', content_rowid = 'rowid', tokenize = 'unicode61')
        """)
        try run(store, """
        CREATE TRIGGER events_ai AFTER INSERT ON events BEGIN
            INSERT INTO events_fts(rowid, preview, command, tool)
            VALUES (new.rowid, new.preview, new.command, new.tool);
        END
        """)
        try run(store, """
        CREATE TRIGGER events_ad AFTER DELETE ON events BEGIN
            INSERT INTO events_fts(events_fts, rowid, preview, command, tool)
            VALUES ('delete', old.rowid, old.preview, old.command, old.tool);
        END
        """)
        try run(store, """
        CREATE TRIGGER events_au AFTER UPDATE ON events BEGIN
            INSERT INTO events_fts(events_fts, rowid, preview, command, tool)
            VALUES ('delete', old.rowid, old.preview, old.command, old.tool);
            INSERT INTO events_fts(rowid, preview, command, tool)
            VALUES (new.rowid, new.preview, new.command, new.tool);
        END
        """)
        try run(store, "INSERT INTO events_fts(events_fts) VALUES('rebuild')")
        try run(store, "PRAGMA user_version = 9")
        return url
    }

    private func tableExists(_ store: EventStore, _ name: String) throws -> Bool {
        let statement = try store.prepareRowStatement(
            "SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = ?")
        try statement.bind([.text(name)])
        return try statement.step()
    }

    private func count(_ store: EventStore, _ sql: String) throws -> Int {
        let statement = try store.prepareRowStatement(sql)
        XCTAssertTrue(try statement.step())
        return statement.int(0) ?? 0
    }

    func testSchemaNineIndexGainsTheTenColumns() throws {
        let url = try makeSchemaNineFile()

        let store = try EventStore(url: url)
        XCTAssertEqual(try store.schemaVersion(), 10)
        XCTAssertEqual(EventStore.schemaVersion, 10)
        XCTAssertTrue(try store.columnExists("role", in: "events"))
        XCTAssertTrue(try store.columnExists("diff", in: "events"))
        XCTAssertTrue(try tableExists(store, "quota_samples"))
        XCTAssertTrue(try store.columnExists("window_minutes", in: "quota_samples"))
    }

    func testSearchIndexIsRebuiltWithPaths() throws {
        let url = try makeSchemaNineFile { store in
            try store.insert(events: [
                Event(
                    id: "p1", ts: Date(timeIntervalSince1970: 1_700_000_000), agent: .claudeCode,
                    sessionId: "s1", kind: .toolCall, tool: "Edit", paths: ["/Users/demo/app/settle.ts"],
                    preview: "edit a file")
            ])
        }

        let store = try EventStore(url: url)
        XCTAssertEqual(try store.events(matching: EventQuery(search: "settle")).map(\.id), ["p1"])
        XCTAssertEqual(try store.events(matching: EventQuery(search: "edit")).map(\.id), ["p1"])
    }

    func testANewIndexSearchesPathsToo() throws {
        let store = try EventStore(url: temporaryDirectory.appendingPathComponent("fresh.sqlite"))
        try store.insert(events: [
            Event(
                id: "p1", ts: Date(timeIntervalSince1970: 1_700_000_000), agent: .codex,
                sessionId: "s1", kind: .toolCall, tool: "Write", paths: ["/Users/demo/app/ledger.ts"])
        ])
        XCTAssertEqual(try store.events(matching: EventQuery(search: "ledger")).map(\.id), ["p1"])
        // An update and a delete keep the index in step.
        try run(store, "UPDATE events SET paths = '[\"/Users/demo/app/other.ts\"]' WHERE id = 'p1'")
        XCTAssertTrue(try store.events(matching: EventQuery(search: "ledger")).isEmpty)
        XCTAssertEqual(try store.events(matching: EventQuery(search: "other")).count, 1)
        try run(store, "DELETE FROM events WHERE id = 'p1'")
        XCTAssertTrue(try store.events(matching: EventQuery(search: "other")).isEmpty)
    }

    func testUpgradeKeepsDecisions() throws {
        let transcripts = temporaryDirectory.appendingPathComponent("transcripts", isDirectory: true)
        try FileManager.default.createDirectory(at: transcripts, withIntermediateDirectories: true)
        let line = #"{"type":"user","sessionId":"s1","timestamp":"2026-11-14T08:00:00.000Z","cwd":"/tmp/demo","#
            + #""message":{"role":"user","content":"prompt"}}"#
        try (line + "\n").write(
            to: transcripts.appendingPathComponent("s1.jsonl"), atomically: true, encoding: .utf8)
        let roots = [ScanRoot(directory: transcripts, parser: ClaudeCodeParser())]
        let goneSource = temporaryDirectory.appendingPathComponent("gone.jsonl").path

        let url = try makeSchemaNineFile { store in
            try store.insert(events: [
                Event(
                    id: "e1", ts: Date(timeIntervalSince1970: 1_700_000_000), agent: .claudeCode,
                    sessionId: "s-gone", kind: .toolCall, tool: "Bash", command: "ls", preview: "ls")
            ])
            try store.setReview(.expected, for: "event:e1:R1")
            try store.addAllowance(Allowance(ruleId: "R1", scope: .command("ls"), until: nil))
            try store.setSessionTitle(SessionTitle(text: "Kept title", source: .summary), for: "s-gone")
            let missing = try store.prepareRowStatement("""
            INSERT INTO scanned_files (path, agent, size, mtime, session_id, events, skipped, scanned_at, missing_since)
            VALUES (?, 'claude-code', 10, 0, 's-gone', 1, 0, 0, 1700000000)
            """)
            try missing.bind([.text(goneSource)])
            _ = try missing.step()
            try run(store, """
            INSERT INTO file_findings (finding_key, path, rule_id, severity, line, preview, found_at)
            VALUES ('file:~/a.env:R29:abc', '~/a.env', 'R29', 'critical', 3, 'KEY=***', 1700000000)
            """)
        }

        let store = try EventStore(url: url)
        XCTAssertEqual(try store.reviewStates(for: ["event:e1:R1"]), ["event:e1:R1": .expected])
        XCTAssertEqual(try store.allowances().count, 1)
        XCTAssertEqual(
            try count(store, "SELECT COUNT(*) FROM sessions WHERE id = 's-gone' AND title = 'Kept title'"), 1)
        XCTAssertEqual(
            try count(store, "SELECT COUNT(*) FROM scanned_files WHERE missing_since IS NOT NULL"), 1,
            "the deleted-source mark survives the reread request")
        XCTAssertEqual(try count(store, "SELECT COUNT(*) FROM file_findings"), 1)

        let scanner = TranscriptScanner(store: store, redactor: Redactor(level: .normal))
        XCTAssertEqual(try scanner.scan(roots: roots).filesParsed, 1, "the reread happens once")

        let reopened = try EventStore(url: url)
        XCTAssertEqual(try reopened.schemaVersion(), 10)
        let second = TranscriptScanner(store: reopened, redactor: Redactor(level: .normal))
        let report = try second.scan(roots: roots)
        XCTAssertEqual(report.filesParsed, 0, "a second launch does not read again")
        XCTAssertEqual(report.filesUnchanged, 1)
    }
}
