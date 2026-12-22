// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import Foundation
import SQLite3
@testable import TrailwardenCore
import XCTest

/// Opening an index while another connection writes (the scanner, a second
/// window, the MCP server) waits for the lock instead of failing at once.
final class StoreLockingTests: XCTestCase {
    private var temporaryDirectory: URL!

    override func setUpWithError() throws {
        temporaryDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("trailwarden-locking-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: temporaryDirectory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: temporaryDirectory)
    }

    /// Holds a write lock on `path` from another thread and releases it after
    /// `seconds`. Returns once the lock is held.
    private func holdWriteLock(on path: String, for seconds: Double) -> XCTestExpectation {
        let released = expectation(description: "lock released")
        let locked = DispatchSemaphore(value: 0)
        Thread.detachNewThread {
            var handle: OpaquePointer?
            sqlite3_open_v2(path, &handle, SQLITE_OPEN_READWRITE, nil)
            sqlite3_exec(handle, "BEGIN IMMEDIATE", nil, nil, nil)
            locked.signal()
            Thread.sleep(forTimeInterval: seconds)
            sqlite3_exec(handle, "COMMIT", nil, nil, nil)
            sqlite3_close_v2(handle)
            released.fulfill()
        }
        locked.wait()
        return released
    }

    func testOpenWaitsForAnotherWriter() throws {
        let url = temporaryDirectory.appendingPathComponent("trailwarden.sqlite")
        _ = try EventStore(url: url)

        let released = holdWriteLock(on: url.path, for: 0.4)
        let store = try EventStore(url: url)
        XCTAssertEqual(try store.schemaVersion(), EventStore.schemaVersion)
        wait(for: [released], timeout: 5)
    }

    func testUpgradeWaitsForAnotherWriter() throws {
        let url = temporaryDirectory.appendingPathComponent("trailwarden.sqlite")
        let old = try EventStore(url: url)
        _ = try old.prepareRowStatement("PRAGMA user_version = 9").step()

        let released = holdWriteLock(on: url.path, for: 0.4)
        let store = try EventStore(url: url)
        XCTAssertEqual(try store.schemaVersion(), EventStore.schemaVersion)
        wait(for: [released], timeout: 5)
    }

    /// A migration on a large index holds the lock longer than the usual 5 s
    /// wait (9 s for 256 000 events, measured): a second process opening the
    /// same index meanwhile waits for it instead of failing with "database is
    /// locked", and finds the index current.
    func testUpgradeOutwaitsAMigrationLongerThanTheUsualTimeout() throws {
        let url = temporaryDirectory.appendingPathComponent("trailwarden.sqlite")
        let old = try EventStore(url: url)
        _ = try old.prepareRowStatement("PRAGMA user_version = 9").step()

        let held = Double(SQLiteDatabase.busyTimeoutMilliseconds) / 1000 + 0.8
        let released = holdWriteLock(on: url.path, for: held)
        let store = try EventStore(url: url)
        XCTAssertEqual(try store.schemaVersion(), EventStore.schemaVersion)
        wait(for: [released], timeout: held + 5)
    }

    /// The app decides from this whether to open the index off the main thread:
    /// a missing or older index needs an upgrade, a current one does not, and
    /// asking creates no file.
    func testNeedsUpgradeTellsAnOldIndexFromACurrentOne() throws {
        let url = temporaryDirectory.appendingPathComponent("trailwarden.sqlite")
        XCTAssertTrue(EventStore.needsUpgrade(at: url))
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path), "asking must not create the index")

        let store = try EventStore(url: url)
        XCTAssertFalse(EventStore.needsUpgrade(at: url))

        _ = try store.prepareRowStatement("PRAGMA user_version = 9").step()
        XCTAssertTrue(EventStore.needsUpgrade(at: url))

        _ = try EventStore(url: url)
        _ = try store.prepareRowStatement("DELETE FROM meta WHERE key = 'reread.claude-shapes-0.5'").step()
        XCTAssertTrue(EventStore.needsUpgrade(at: url), "a pending one-off reread is an upgrade too")
    }

    /// Indexes read before the opencode parser knew `session_part` miss every
    /// opencode call since that change; opening one rereads opencode alone,
    /// once, and leaves the other agents' watermarks alone.
    func testAnIndexFromBeforeOpencodePartsRereadsOpencodeOnce() throws {
        let url = temporaryDirectory.appendingPathComponent("trailwarden.sqlite")
        let store = try EventStore(url: url)
        _ = try store.prepareRowStatement("DELETE FROM rereads").step()
        let ts = Date(timeIntervalSince1970: 1_700_000_000)
        try store.insert(events: [
            Event(id: "o1", ts: ts, agent: .opencode, sessionId: "s1", kind: .message, preview: "hi"),
            Event(id: "c1", ts: ts, agent: .claudeCode, sessionId: "s2", kind: .message, preview: "hi")
        ])
        _ = try store
            .prepareRowStatement("DELETE FROM meta WHERE key = '\(EventStore.opencodePartsRereadKey)'").step()
        XCTAssertTrue(EventStore.needsUpgrade(at: url))

        let reopened = try EventStore(url: url)
        XCTAssertNil(try reopened.latestTimestamp(agent: .opencode), "opencode is read in full once")
        XCTAssertEqual(try reopened.latestTimestamp(agent: .claudeCode), ts)
        XCTAssertFalse(EventStore.needsUpgrade(at: url))

        try reopened.markReread(agent: .opencode)
        XCTAssertEqual(try EventStore(url: url).latestTimestamp(agent: .opencode), ts, "and only once")
    }

    /// A session belongs to the folder it was started in, whatever folder its
    /// last event names; rows written before that was so are put right once.
    func testASessionKeepsTheFolderItWasStartedIn() throws {
        let url = temporaryDirectory.appendingPathComponent("trailwarden.sqlite")
        let store = try EventStore(url: url)
        let ts = Date(timeIntervalSince1970: 1_700_000_000)
        let folders = [nil, "/Users/demo/dev/aurora", "/Users/demo/dev/aurora/Sources", "/private/tmp/x"]
        try store.insert(events: folders.enumerated().map { index, folder in
            Event(
                id: "e\(index)", ts: ts.addingTimeInterval(Double(index)), agent: .claudeCode, sessionId: "s",
                kind: .message, cwd: folder, preview: "hi")
        })
        XCTAssertEqual(try store.sessions().map(\.cwd), ["/Users/demo/dev/aurora"])

        _ = try store.prepareRowStatement("UPDATE sessions SET cwd = '/private/tmp/x'").step()
        _ = try store
            .prepareRowStatement("DELETE FROM meta WHERE key = '\(EventStore.tokensByModelRereadKey)'").step()
        XCTAssertEqual(try EventStore(url: url).sessions().map(\.cwd), ["/Users/demo/dev/aurora"])
    }

    /// Indexes from before the counts per message and per model: opencode and
    /// Hermes are read in full once, and so is the transcript of an allowance
    /// window that still runs and was stored without its percentage, or of a
    /// recent limit that does not say which one it was.
    func testAnIndexFromBeforeTokensByModelRereadsBothDatabasesOnce() throws {
        let url = temporaryDirectory.appendingPathComponent("trailwarden.sqlite")
        let store = try EventStore(url: url)
        _ = try store.prepareRowStatement("DELETE FROM rereads").step()
        let ts = Date(timeIntervalSince1970: 1_700_000_000)
        for agent in [Agent.opencode, .hermes, .codex] {
            try store.insert(events: [
                Event(id: agent.rawValue, ts: ts, agent: agent, sessionId: "s", kind: .message, preview: "hi")
            ])
        }
        func window(_ session: String, used: Double?, resetsIn: TimeInterval) -> QuotaSample {
            QuotaSample(
                agent: .codex, sessionID: session, ts: Date().addingTimeInterval(resetsIn - 5000),
                window: .primary,
                usedPercent: used, windowMinutes: 43200, resetsAt: Date().addingTimeInterval(resetsIn),
                source: .codexRateLimits)
        }
        try store.insertQuota([
            window("running", used: nil, resetsIn: 900), window("over", used: nil, resetsIn: -900),
            window("known", used: 40, resetsIn: 1800)
        ])
        func limit(_ session: String, minutes: Int?, daysAgo: Double) -> QuotaSample {
            QuotaSample(
                agent: .claudeCode, sessionID: session, ts: Date().addingTimeInterval(-daysAgo * 86400),
                window: .limit, usedPercent: nil, windowMinutes: minutes, resetsAt: nil,
                source: .claudeLimitMessage)
        }
        try store.insertQuota([
            limit("unnamed", minutes: nil, daysAgo: 2), limit("old", minutes: nil, daysAgo: 8),
            limit("weekly", minutes: 10080, daysAgo: 1)
        ])
        for session in ["running", "over", "known", "unnamed", "old", "weekly"] {
            _ = try store.prepareRowStatement("""
            INSERT INTO scanned_files (path, agent, size, mtime, session_id, scanned_at)
            VALUES ('/Users/demo/.codex/\(session).jsonl', 'codex', 1, 1, '\(session)', 1)
            """).step()
        }
        _ = try store
            .prepareRowStatement("DELETE FROM meta WHERE key = '\(EventStore.tokensByModelRereadKey)'").step()
        XCTAssertTrue(EventStore.needsUpgrade(at: url))

        let reopened = try EventStore(url: url)
        XCTAssertFalse(EventStore.needsUpgrade(at: url))
        XCTAssertNil(try reopened.latestTimestamp(agent: .opencode))
        XCTAssertNil(try reopened.latestTimestamp(agent: .hermes))
        XCTAssertEqual(try reopened.latestTimestamp(agent: .codex), ts)
        let files = try reopened.prepareRowStatement("SELECT session_id FROM scanned_files ORDER BY 1")
        var left: [String?] = []
        while try files.step() {
            left.append(files.text(0))
        }
        XCTAssertEqual(left, ["known", "old", "over", "weekly"])
    }

    /// A second migration pass on an index that is already current changes
    /// nothing: no reread is requested, the search index is not rebuilt.
    func testMigratingACurrentIndexAgainIsANoOp() throws {
        let url = temporaryDirectory.appendingPathComponent("trailwarden.sqlite")
        let store = try EventStore(url: url)
        try store.recordScan(
            path: "/Users/demo/t.jsonl", agent: .claudeCode, size: 1, mtime: 1, sessionId: "s1", events: 1,
            skipped: 0)
        _ = try store.prepareRowStatement("DELETE FROM rereads").step()
        try store.insert(events: [
            Event(
                id: "e1", ts: Date(timeIntervalSince1970: 1_700_000_000), agent: .claudeCode,
                sessionId: "s1", kind: .message, preview: "kept in the index")
        ])

        try store.migrate()
        let reopened = try EventStore(url: url)

        let scanned = try reopened.prepareRowStatement("SELECT COUNT(*) FROM scanned_files")
        XCTAssertTrue(try scanned.step())
        XCTAssertEqual(scanned.int(0), 1, "no full reread on a current index")
        let rereads = try reopened.prepareRowStatement("SELECT COUNT(*) FROM rereads")
        XCTAssertTrue(try rereads.step())
        XCTAssertEqual(rereads.int(0), 0)
        XCTAssertEqual(try reopened.events(matching: EventQuery(search: "kept")).map(\.id), ["e1"])
    }
}
