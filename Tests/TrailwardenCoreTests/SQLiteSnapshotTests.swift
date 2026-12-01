// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import SQLite3
@testable import TrailwardenCore
import XCTest

/// Another app's database is opened read-only. In WAL mode a read-only
/// connection needs the `-wal` and `-shm` files beside it, and SQLite builds
/// other than Apple's delete both when the app that owns the database closes it
/// cleanly.
final class SQLiteSnapshotTests: XCTestCase {
    private var url: URL!

    override func setUpWithError() throws {
        url = FileManager.default.temporaryDirectory
            .appendingPathComponent("snapshot-\(UUID().uuidString).db")
    }

    override func tearDownWithError() throws {
        for suffix in ["", "-wal", "-shm"] {
            try? FileManager.default.removeItem(atPath: url.path + suffix)
        }
    }

    private func writer() -> OpaquePointer? {
        var handle: OpaquePointer?
        XCTAssertEqual(sqlite3_open(url.path, &handle), SQLITE_OK)
        return handle
    }

    private func exec(_ handle: OpaquePointer?, _ sql: String) {
        XCTAssertEqual(sqlite3_exec(handle, sql, nil, nil, nil), SQLITE_OK, sql)
    }

    /// What another SQLite build leaves after a clean close: the database alone.
    private func closeLikeAnotherSQLite(_ handle: OpaquePointer?) {
        sqlite3_close(handle)
        for suffix in ["-wal", "-shm"] {
            try? FileManager.default.removeItem(atPath: url.path + suffix)
        }
    }

    private func count(_ handle: OpaquePointer) -> Int {
        var statement: OpaquePointer?
        XCTAssertEqual(sqlite3_prepare_v2(handle, "SELECT COUNT(*) FROM t", -1, &statement, nil), SQLITE_OK)
        defer { sqlite3_finalize(statement) }
        XCTAssertEqual(sqlite3_step(statement), SQLITE_ROW)
        return Int(sqlite3_column_int(statement, 0))
    }

    func testAClosedWALDatabaseWithoutItsSideFilesIsRead() throws {
        let handle = writer()
        exec(handle, "PRAGMA journal_mode=WAL; CREATE TABLE t (x); INSERT INTO t VALUES (1)")
        closeLikeAnotherSQLite(handle)

        let snapshot = try SQLiteSnapshot.open(url)
        defer { sqlite3_close(snapshot) }
        XCTAssertEqual(count(snapshot), 1)
    }

    /// While the owner runs, its newest rows are in the WAL: the snapshot must
    /// see them, which an `immutable` open would not.
    func testAnOpenWritersRowsInTheWALAreSeen() throws {
        let handle = writer()
        defer { sqlite3_close(handle) }
        exec(handle, "PRAGMA journal_mode=WAL; PRAGMA wal_autocheckpoint=0; CREATE TABLE t (x)")
        exec(handle, "INSERT INTO t VALUES (1); INSERT INTO t VALUES (2)")

        let snapshot = try SQLiteSnapshot.open(url)
        defer { sqlite3_close(snapshot) }
        XCTAssertEqual(count(snapshot), 2)
    }

    func testANonDatabaseIsUnreadable() throws {
        try Data("not a database".utf8).write(to: url)
        XCTAssertThrowsError(try SQLiteSnapshot.open(url))
    }

    /// The parsers use it: an opencode database its app closed cleanly is read.
    func testOpencodeLeftInWALModeIsRead() throws {
        let handle = writer()
        exec(handle, """
        PRAGMA journal_mode=WAL;
        CREATE TABLE session_message (id TEXT, session_id TEXT, type TEXT, seq INTEGER,
            time_created INTEGER, time_updated INTEGER, data TEXT);
        INSERT INTO session_message VALUES ('m1', 's1', 'user', 1, 1800000000000, 1800000000000,
            '{"text":"hello"}');
        """)
        closeLikeAnotherSQLite(handle)

        let events = try OpencodeDatabaseParser().parse(database: url, since: nil).events
        XCTAssertEqual(events.map(\.preview), ["hello"])
    }
}
