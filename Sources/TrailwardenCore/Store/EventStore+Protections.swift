// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import Foundation

public extension EventStore {
    /// Stores `snapshot` for `path` unless it hashes equal to the newest stored
    /// one and the file was not modified since Trailwarden last saw it. Returns
    /// true when a row was written.
    ///
    /// Equal content with a later `modifiedAt` means the file was rewritten while
    /// Trailwarden was not looking (an entry removed and put back, say): what it
    /// said in between is unknown, so the old row is not extended over that time
    /// and a new one starts now.
    internal func recordSnapshot(
        _ snapshot: ProtectionSnapshot,
        path: String,
        at: Date,
        modifiedAt: Date? = nil) throws -> Bool
    {
        let json = try snapshot.canonicalJSON()
        let digest = ProtectionReader.digest(of: json)
        let newest = try database.prepare("""
        SELECT digest, COALESCE(confirmed_at, captured_at) FROM protection_snapshots
        WHERE path = ? ORDER BY captured_at DESC LIMIT 1
        """)
        try newest.bind([.text(path)])
        if try newest.step(), newest.text(0) == digest,
           modifiedAt.map({ $0.timeIntervalSince1970 <= newest.double(1) ?? 0 }) ?? true
        {
            // Same content, not touched since: it is still in effect now.
            let confirm = try database.prepare("""
            UPDATE protection_snapshots SET confirmed_at = MAX(COALESCE(confirmed_at, captured_at), ?)
            WHERE path = ? AND captured_at = (SELECT MAX(captured_at) FROM protection_snapshots WHERE path = ?)
            """)
            try confirm.bind([.double(at.timeIntervalSince1970), .text(path), .text(path)])
            try confirm.step()
            return false
        }
        let insert = try database.prepare("""
        INSERT OR REPLACE INTO protection_snapshots (path, agent, captured_at, digest, snapshot, confirmed_at)
        VALUES (?,?,?,?,?,?)
        """)
        try insert.bind([
            .text(path), .text(snapshot.agent.rawValue), .double(at.timeIntervalSince1970),
            .text(digest), .text(json), .double(at.timeIntervalSince1970)
        ])
        try insert.step()
        return true
    }

    func hasSnapshots(path: String) throws -> Bool {
        let select = try database.prepare("SELECT 1 FROM protection_snapshots WHERE path = ? LIMIT 1")
        try select.bind([.text(path)])
        return try select.step()
    }

    /// Every snapshot of one settings file, oldest first.
    func snapshots(path: String) throws -> [(capturedAt: Date, snapshot: ProtectionSnapshot)] {
        let select = try database.prepare("""
        SELECT captured_at, snapshot FROM protection_snapshots WHERE path = ? ORDER BY captured_at
        """)
        try select.bind([.text(path)])
        var rows: [(capturedAt: Date, snapshot: ProtectionSnapshot)] = []
        while try select.step() {
            if let at = select.double(0), let json = select.text(1),
               let snapshot = try? JSONDecoder().decode(ProtectionSnapshot.self, from: Data(json.utf8))
            {
                rows.append((Date(timeIntervalSince1970: at), snapshot))
            }
        }
        return rows
    }

    /// The newest snapshot with `captured_at <= effectAt`, only while
    /// `effectAt <= confirmed_at` (NULL counts as `captured_at`): a snapshot is
    /// known to hold only until Trailwarden last saw the file unchanged.
    func snapshot(in effectAt: Date, path: String) throws -> ProtectionSnapshot? {
        let select = try database.prepare("""
        SELECT snapshot, COALESCE(confirmed_at, captured_at) FROM protection_snapshots
        WHERE path = ? AND captured_at <= ? ORDER BY captured_at DESC LIMIT 1
        """)
        try select.bind([.text(path), .double(effectAt.timeIntervalSince1970)])
        guard try select.step(), let json = select.text(0), let confirmed = select.double(1),
              effectAt.timeIntervalSince1970 <= confirmed
        else { return nil }
        return try? JSONDecoder().decode(ProtectionSnapshot.self, from: Data(json.utf8))
    }
}
