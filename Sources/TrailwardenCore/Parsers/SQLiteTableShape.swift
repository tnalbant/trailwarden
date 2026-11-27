// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import Foundation
import SQLite3

/// The columns one table of another app's database has, read before it is
/// queried. Hermes and opencode change their schema between releases; a column
/// the parser can do without reads as NULL, and a table that lacks what the
/// parser needs is left out, instead of one failed `prepare` dropping the whole
/// agent from the scan.
struct SQLiteTableShape {
    let columns: Set<String>

    /// `PRAGMA table_info` returns no rows for a table that does not exist.
    var exists: Bool {
        !columns.isEmpty
    }

    init(_ handle: OpaquePointer, table: String) throws {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(handle, "PRAGMA table_info(\(table))", -1, &statement, nil) == SQLITE_OK,
              let statement
        else {
            throw TranscriptError.unreadable(sqlite3_errmsg(handle).map { String(cString: $0) } ?? "schema")
        }
        defer { sqlite3_finalize(statement) }
        var names = Set<String>()
        while sqlite3_step(statement) == SQLITE_ROW {
            if let name = sqlite3_column_text(statement, 1) {
                names.insert(String(cString: name))
            }
        }
        columns = names
    }

    func has(_ required: [String]) -> Bool {
        required.allSatisfy(columns.contains)
    }

    /// Whether a parser has anything to read. True when one table has what it
    /// needs; false when none of the tables exists yet (the app has not run);
    /// an error when tables exist but none holds what the parser knows, a
    /// format change the scan should report rather than show as no history.
    static func anythingToRead(
        _ tables: [(shape: SQLiteTableShape, usable: Bool)],
        in file: URL) throws -> Bool
    {
        if tables.contains(where: \.usable) {
            return true
        }
        guard tables.contains(where: \.shape.exists) else { return false }
        throw TranscriptError.unreadable("\(file.lastPathComponent) (unknown table layout)")
    }

    /// The column, or `fallback` (an SQL expression) when the table lacks it.
    func column(_ name: String, or fallback: String = "NULL") -> String {
        columns.contains(name) ? name : fallback
    }
}
