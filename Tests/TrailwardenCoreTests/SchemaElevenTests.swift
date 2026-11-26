// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

@testable import TrailwardenCore
import XCTest

/// Schema 11 adds the session safety mode and the protection snapshot table.
final class SchemaElevenTests: XCTestCase {
    private var temporaryDirectory: URL!

    override func setUpWithError() throws {
        temporaryDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("trailwarden-schema11-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: temporaryDirectory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: temporaryDirectory)
    }

    private func run(_ store: EventStore, _ sql: String) throws {
        _ = try store.prepareRowStatement(sql).step()
    }

    private func count(_ store: EventStore, _ sql: String) throws -> Int {
        let statement = try store.prepareRowStatement(sql)
        XCTAssertTrue(try statement.step())
        return statement.int(0) ?? 0
    }

    private func tableExists(_ store: EventStore, _ name: String) throws -> Bool {
        let statement = try store.prepareRowStatement(
            "SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = ?")
        try statement.bind([.text(name)])
        return try statement.step()
    }

    /// A schema 10 file: the eleven-only column and table are gone.
    private func makeSchemaTenFile(prepare: (EventStore) throws -> Void = { _ in }) throws -> URL {
        let url = temporaryDirectory.appendingPathComponent("trailwarden.sqlite")
        let store = try EventStore(url: url)
        try prepare(store)
        try run(store, "DROP TABLE protection_snapshots")
        try run(store, "ALTER TABLE sessions DROP COLUMN mode")
        try run(store, "PRAGMA user_version = 10")
        return url
    }

    func testSchemaTenIndexGainsTheElevenTables() throws {
        let url = try makeSchemaTenFile()

        let store = try EventStore(url: url)
        XCTAssertEqual(try store.schemaVersion(), 11)
        XCTAssertEqual(EventStore.schemaVersion, 11)
        XCTAssertTrue(try store.columnExists("mode", in: "sessions"))
        XCTAssertTrue(try tableExists(store, "protection_snapshots"))
        for column in ["path", "agent", "captured_at", "digest", "snapshot", "confirmed_at"] {
            XCTAssertTrue(try store.columnExists(column, in: "protection_snapshots"), column)
        }
        // `mode` is nullable: a session row written without it is valid.
        try run(store, """
        INSERT INTO sessions (id, agent, started_at, ended_at) VALUES ('s-new', 'codex', 1, 2)
        """)
        XCTAssertEqual(
            try count(store, "SELECT COUNT(*) FROM sessions WHERE id = 's-new' AND mode IS NULL"),
            1)
        // The primary key is (path, captured_at).
        try run(store, """
        INSERT INTO protection_snapshots (path, agent, captured_at, digest, snapshot) VALUES ('~/.claude/settings.json', 'claude-code', 5, 'd', '{}')
        """)
        try run(store, """
        INSERT INTO protection_snapshots (path, agent, captured_at, digest, snapshot) VALUES ('~/.claude/settings.json', 'claude-code', 6, 'd', '{}')
        """)
        XCTAssertThrowsError(try run(store, """
        INSERT INTO protection_snapshots (path, agent, captured_at, digest, snapshot) VALUES ('~/.claude/settings.json', 'claude-code', 6, 'e', '{}')
        """))
    }

    func testMigrationIsRerunnable() throws {
        let store = try EventStore(url: temporaryDirectory.appendingPathComponent("a.sqlite"))
        try store.migrateToEleven()
        try store.migrateToEleven()
        XCTAssertTrue(try store.columnExists("mode", in: "sessions"))
    }

    func testUpgradeFromTenKeepsEverything() throws {
        let transcripts = temporaryDirectory.appendingPathComponent("transcripts", isDirectory: true)
        try FileManager.default.createDirectory(at: transcripts, withIntermediateDirectories: true)
        let line = #"{"type":"user","sessionId":"s1","timestamp":"2026-11-14T08:00:00.000Z","cwd":"/tmp/demo","#
            + #""message":{"role":"user","content":"prompt"}}"#
        try (line + "\n").write(
            to: transcripts.appendingPathComponent("s1.jsonl"), atomically: true, encoding: .utf8)
        let roots = [ScanRoot(directory: transcripts, parser: ClaudeCodeParser())]
        let goneSource = temporaryDirectory.appendingPathComponent("gone.jsonl").path

        let url = try makeSchemaTenFile { store in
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
            try run(store, """
            INSERT INTO quota_samples (agent, session_id, ts, window, used_percent, window_minutes, resets_at, source)
            VALUES ('codex', 's-gone', 1700000000, 'primary', 42.5, 300, 1700003600, 'codexRateLimits')
            """)
            try run(
                store,
                "UPDATE events SET role = 'assistant', diff = '@@ -1 +1 @@\n-a\n+b' WHERE id = 'e1'")
        }

        let store = try EventStore(url: url)
        XCTAssertEqual(try store.schemaVersion(), 11)
        XCTAssertEqual(try store.reviewStates(for: ["event:e1:R1"]), ["event:e1:R1": .expected])
        XCTAssertEqual(try store.allowances().count, 1)
        XCTAssertEqual(
            try count(store, "SELECT COUNT(*) FROM sessions WHERE id = 's-gone' AND title = 'Kept title'"), 1)
        XCTAssertEqual(
            try count(store, "SELECT COUNT(*) FROM scanned_files WHERE missing_since IS NOT NULL"), 1,
            "the deleted-source mark survives the reread request")
        XCTAssertEqual(try count(store, "SELECT COUNT(*) FROM file_findings"), 1)
        XCTAssertEqual(try count(store, "SELECT COUNT(*) FROM quota_samples WHERE used_percent = 42.5"), 1)
        XCTAssertEqual(
            try count(store, """
            SELECT COUNT(*) FROM events WHERE id = 'e1' AND role = 'assistant' AND diff LIKE '@@%'
            """), 1, "roles and diffs survive")
        XCTAssertEqual(
            try count(store, "SELECT COUNT(*) FROM sessions WHERE mode IS NOT NULL"), 0)

        let scanner = TranscriptScanner(store: store, redactor: Redactor(level: .normal))
        XCTAssertEqual(try scanner.scan(roots: roots).filesParsed, 1, "the reread happens once")

        let reopened = try EventStore(url: url)
        XCTAssertEqual(try reopened.schemaVersion(), 11)
        let second = TranscriptScanner(store: reopened, redactor: Redactor(level: .normal))
        let report = try second.scan(roots: roots)
        XCTAssertEqual(report.filesParsed, 0, "a second launch does not read again")
        XCTAssertEqual(report.filesUnchanged, 1)
    }

    private func rereadCount(_ store: EventStore) throws -> Int {
        try count(store, "SELECT COUNT(*) FROM rereads")
    }

    private func clearRereads(_ store: EventStore) throws {
        try run(store, "DELETE FROM rereads")
    }

    /// An index already at 11 and fully read before the Claude shape fixes
    /// gets one more reread; a second open does not.
    func testClaudeShapesRereadRunsOnceOnAnUpgradedIndex() throws {
        let url = temporaryDirectory.appendingPathComponent("v11.sqlite")
        let first = try EventStore(url: url)
        // A fresh index sets the key without a second reread of its own.
        XCTAssertNotNil(try first.metaValue("reread.claude-shapes-0.5"))
        try run(first, "DELETE FROM meta WHERE key = 'reread.claude-shapes-0.5'")
        try clearRereads(first)

        let second = try EventStore(url: url)
        XCTAssertEqual(try second.schemaVersion(), 11)
        XCTAssertGreaterThan(try rereadCount(second), 0)
        XCTAssertNotNil(try second.metaValue("reread.claude-shapes-0.5"))

        try clearRereads(second)
        let third = try EventStore(url: url)
        XCTAssertEqual(try rereadCount(third), 0)
    }
}
