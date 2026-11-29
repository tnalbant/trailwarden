// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import Foundation

/// A one-off repair for text the harness wrote that an earlier version took
/// for the user: Codex app `<external_…>` context became a session's title
/// ("<external_codex_apps_open_page>{…}") and counted as a prompt. A full
/// reread would fix it too, but costs minutes on a large index; this touches
/// only the rows concerned.
extension EventStore {
    static let harnessTitlesRepairKey = "repair.harness-titles-0.9"

    func needsHarnessTitlesRepair() throws -> Bool {
        try metaValue(Self.harnessTitlesRepairKey) == nil
    }

    func repairHarnessTitles() throws {
        let prefixes = SessionTitle.boilerplatePrefixes.filter { $0 != "<command-" }
        let unrole = try database.prepare("""
        UPDATE events SET role = NULL
        WHERE kind = 'message' AND role = 'user'
          AND substr(ltrim(lower(preview)), 1, length(?1)) = ?1
        """)
        for prefix in prefixes {
            try unrole.bind([.text(prefix)])
            try unrole.step()
        }

        var stale: [String] = []
        let titled = try database.prepare(
            "SELECT id, title FROM sessions WHERE title_source = ? AND title IS NOT NULL")
        try titled.bind([.text(SessionTitle.Source.firstMessage.rawValue)])
        while try titled.step() {
            if let id = titled.text(0), let title = titled.text(1),
               SessionTitle.fromFirstMessage(title) == nil
            {
                stale.append(id)
            }
        }
        let clear = try database.prepare("UPDATE sessions SET title = NULL, title_source = NULL WHERE id = ?")
        let prompts = try database.prepare("""
        SELECT preview FROM events
        WHERE session_id = ? AND kind = 'message' AND role = 'user' AND preview IS NOT NULL
        ORDER BY ts, id
        """)
        for id in stale {
            try clear.bind([.text(id)])
            try clear.step()
            try prompts.bind([.text(id)])
            while try prompts.step() {
                if let text = prompts.text(0), let title = SessionTitle.fromFirstMessage(text) {
                    try setSessionTitle(title, for: id)
                    break
                }
            }
        }
        try setMetaValue("1", for: Self.harnessTitlesRepairKey)
    }
}
