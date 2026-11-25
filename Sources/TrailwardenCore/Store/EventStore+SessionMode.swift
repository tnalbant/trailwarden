// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import Foundation

/// `sessions.mode`: how the session ran. `refreshSession` leaves it alone.
extension EventStore {
    /// Merges what a parse saw into the stored mode. The loosest mode ever
    /// seen wins, so a rescan or an append that sees no mode record, or a
    /// weaker one, never nulls or weakens it.
    func recordSessionModes(_ samples: [SessionModeSample]) throws {
        guard !samples.isEmpty else { return }
        let seen = Dictionary(grouping: samples, by: \.sessionID)
        try database.transaction {
            let read = try database.prepare("SELECT mode FROM sessions WHERE id = ?")
            let write = try database.prepare("UPDATE sessions SET mode = ? WHERE id = ?")
            for (id, group) in seen {
                try read.bind([.text(id)])
                guard try read.step() else { continue }
                let stored = read.text(0).flatMap(SessionMode.init(rawValue:))
                guard let merged = SessionMode.strongest(group.map(\.mode) + (stored.map { [$0] } ?? [])),
                      merged != stored else { continue }
                try write.bind([.text(merged.rawValue), .text(id)])
                try write.step()
            }
        }
    }
}
