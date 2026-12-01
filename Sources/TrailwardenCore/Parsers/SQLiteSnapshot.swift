// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import Foundation
import SQLite3

/// Opens another app's database read-only.
///
/// `mode=ro` reads a consistent snapshot while the app writes (WAL). But a
/// read-only connection to a WAL database needs its `-wal` and `-shm` files,
/// and cannot create them: SQLite deletes both when the owning app closes the
/// database cleanly, and the open then fails with "unable to open database
/// file", which reads as a broken source although nothing is wrong. With no
/// `-wal` file every change is in the main file and no writer has it open in
/// WAL mode, so that file is read as it is (`immutable=1`). Never while a
/// `-wal` file exists: immutable ignores the WAL and would miss the newest rows.
enum SQLiteSnapshot {
    static func open(_ url: URL) throws -> OpaquePointer {
        if let handle = try open(url, query: "mode=ro") {
            return handle
        }
        if !FileManager.default.fileExists(atPath: url.path + "-wal"),
           let handle = try open(url, query: "immutable=1")
        {
            return handle
        }
        throw TranscriptError.unreadable(url.lastPathComponent)
    }

    /// The handle once the schema can be read; nil when SQLite cannot open the
    /// file this way (`SQLITE_CANTOPEN`); an error when it is not a database.
    private static func open(_ url: URL, query: String) throws -> OpaquePointer? {
        var handle: OpaquePointer?
        guard sqlite3_open_v2(
            "file:\(url.path)?\(query)",
            &handle,
            SQLITE_OPEN_READONLY | SQLITE_OPEN_URI,
            nil) == SQLITE_OK, let handle
        else {
            sqlite3_close(handle)
            throw TranscriptError.unreadable(url.lastPathComponent)
        }
        // The open itself is lazy; reading the schema is what touches the files.
        let status = sqlite3_exec(handle, "SELECT 1 FROM sqlite_master LIMIT 1", nil, nil, nil)
        if status == SQLITE_OK {
            return handle
        }
        sqlite3_close(handle)
        guard status & 0xFF == SQLITE_CANTOPEN else {
            throw TranscriptError.unreadable(url.lastPathComponent)
        }
        return nil
    }
}
