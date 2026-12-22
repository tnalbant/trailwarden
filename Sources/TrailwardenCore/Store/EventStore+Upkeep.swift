// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import Foundation

/// What an index needs once in a while: old records masked by the shapes known
/// today and judged by today's rules, and the space of deleted rows given back.
public struct UpkeepReport: Sendable, Equatable {
    /// Stored events whose text was masked again; nil when that was not due.
    public var masked: Int?
    /// Stored events the changed built-in rules judged; nil when none changed.
    public var regraded: Int?
    public var compacted = false

    /// Something a reader sees may be different now.
    public var changedAnything: Bool {
        masked != nil || regraded != nil
    }
}

public extension EventStore {
    private static let upkeepLock = NSLock()

    /// `upkeep(rules:)` on a connection of its own, for a process that has other
    /// work to do meanwhile. One at a time: a second caller waits, and then finds
    /// nothing left to do. Call it off the main thread.
    static func upkeep(
        at url: URL,
        rules: () throws -> [Rule] = RulePreferences.effectiveRules) throws -> UpkeepReport
    {
        upkeepLock.lock()
        defer { upkeepLock.unlock() }
        return try EventStore(url: url).upkeep(rules: rules)
    }

    /// Slow only at the first start after an update that brought other rules or
    /// more shapes of a secret; otherwise a few lookups. Masked first, because the
    /// rules judge the stored text. `rules` should carry the reader's preferences.
    @discardableResult
    func upkeep(rules: () throws -> [Rule] = RulePreferences.effectiveRules) throws -> UpkeepReport {
        var report = UpkeepReport()
        report.masked = try maskAgainIfNeeded()
        if try rulesAreDue() {
            // Again when the reader allows something or changes a rule meanwhile.
            report.regraded = try reapplyCurrentRules(rules).events
            try setMetaValue(RuleCatalog.builtInFingerprint, for: Self.ruleCatalogueKey)
        }
        report.compacted = try compactIfWorthwhile()
        return report
    }

    /// Whether `upkeep` would go through the whole history; never for an index
    /// that holds none yet.
    func isUpkeepDue() throws -> Bool {
        guard try metaValue(Self.maskingKey) != Redactor.fingerprint || rulesAreDue() else { return false }
        return try database.prepare("SELECT 1 FROM events LIMIT 1").step()
    }

    private func rulesAreDue() throws -> Bool {
        try metaValue(Self.ruleCatalogueKey) != RuleCatalog.builtInFingerprint
            || metaValue(Self.rulesPendingKey) == "1"
    }

    // MARK: - Masking

    /// The `meta` key of the masking shapes every stored record went through.
    internal static let maskingKey = "masking"
    private static let maskingBatch = 2000

    /// Masks the stored records again when `Redactor` has other shapes than the
    /// ones they were stored with. Returns the number of events that changed, or
    /// nil when there was nothing to do. A pass that is interrupted starts over
    /// at the next call; masking what is masked changes nothing.
    @discardableResult
    func maskAgainIfNeeded() throws -> Int? {
        guard try metaValue(Self.maskingKey) != Redactor.fingerprint else { return nil }
        let redactor = Redactor()
        // What an update or a delete frees is overwritten with zeros, so the old
        // text does not stay readable in the file.
        try database.execute("PRAGMA secure_delete = ON")
        defer { try? database.execute("PRAGMA secure_delete = OFF") }

        var changed = 0
        var last = 0
        var isDone = false
        while !isDone {
            // Read and written under one lock, a fraction of a second: a scan in
            // another process cannot store a newer row in between.
            try database.transaction {
                guard let batch = try maskedBatch(after: last, redactor: redactor) else {
                    isDone = true
                    return
                }
                last = batch.last
                changed += batch.rows.count
                try write(batch.rows)
            }
        }
        let others = try maskOtherTexts(redactor)
        if changed + others > 0 {
            // Words taken out of the search index stay in its older segments.
            try database.execute("INSERT INTO events_fts(events_fts) VALUES('rebuild')")
            // Holes from before `secure_delete` may still hold the old text.
            try compactIfWorthwhile(minimumFreeBytes: 0, minimumShare: 0)
            try database.execute("PRAGMA wal_checkpoint(TRUNCATE)")
        }
        try setMetaValue(Redactor.fingerprint, for: Self.maskingKey)
        return changed
    }

    private struct MaskedRow {
        let rowid: Int
        /// In the order of `maskedColumns`.
        let texts: [String?]
    }

    private static let maskedColumns = [
        "cwd",
        "git_branch",
        "command",
        "paths",
        "preview",
        "raw_json",
        "diff"
    ]

    /// The next rows after `rowid` that masking changes, or nil at the end.
    private func maskedBatch(after rowid: Int, redactor: Redactor) throws -> (last: Int, rows: [MaskedRow])? {
        let select = try database.prepare("""
        SELECT rowid, \(Self.maskedColumns.joined(separator: ", ")) FROM events
        WHERE rowid > ? ORDER BY rowid LIMIT \(Self.maskingBatch)
        """)
        try select.bind([.int(rowid)])
        var rows: [MaskedRow] = []
        while try select.step() {
            guard let number = select.int(0) else { continue }
            rows.append(MaskedRow(rowid: number, texts: Self.maskedColumns.indices.map {
                select.text(Int32($0 + 1))
            }))
        }
        guard let last = rows.last?.rowid else { return nil }
        let masked = ParallelMap.map(rows, chunk: 64) { row -> MaskedRow? in
            let texts = zip(Self.maskedColumns, row.texts).map { column, text in
                column == "paths" ? text.map { Self.maskedPaths($0, redactor) } : text.map(redactor.redact)
            }
            return texts == row.texts ? nil : MaskedRow(rowid: row.rowid, texts: texts)
        }
        return (last, masked.compactMap(\.self))
    }

    /// `paths` is the JSON text of a list; each path is masked on its own.
    private static func maskedPaths(_ json: String, _ redactor: Redactor) -> String {
        guard json != "[]", let paths = try? JSONDecoder().decode([String].self, from: Data(json.utf8)) else {
            return json
        }
        let masked = paths.map(redactor.redact)
        guard masked != paths, let data = try? JSONEncoder().encode(masked) else { return json }
        return String(decoding: data, as: UTF8.self)
    }

    /// Called inside the transaction that read `rows`.
    private func write(_ rows: [MaskedRow]) throws {
        guard !rows.isEmpty else { return }
        let update = try database.prepare("""
        UPDATE events SET \(Self.maskedColumns.map { "\($0) = ?" }.joined(separator: ", ")) WHERE rowid = ?
        """)
        for row in rows {
            try update.bind(row.texts.map { $0.map { SQLValue.text($0) } ?? .null } + [.int(row.rowid)])
            try update.step()
        }
    }

    /// The other places that repeat a record's text. Returns how many changed.
    private func maskOtherTexts(_ redactor: Redactor) throws -> Int {
        var changed = 0
        for (table, column) in [
            ("sessions", "title"), ("sessions", "cwd"), ("sessions", "git_branch"), (
                "file_findings",
                "preview"),
            ("allowances", "value"), ("allowances", "id")
        ] {
            let select = try database
                .prepare("SELECT rowid, \(column) FROM \(table) WHERE \(column) IS NOT NULL")
            var texts: [(rowid: Int, text: String)] = []
            while try select.step() {
                guard let rowid = select.int(0), let text = select.text(1) else { continue }
                let masked = redactor.redact(text)
                if masked != text {
                    texts.append((rowid, masked))
                }
            }
            guard !texts.isEmpty else { continue }
            try database.transaction {
                let update = try database
                    .prepare("UPDATE OR REPLACE \(table) SET \(column) = ? WHERE rowid = ?")
                for (rowid, text) in texts {
                    try update.bind([.text(text), .int(rowid)])
                    try update.step()
                }
            }
            changed += texts.count
        }
        return changed
    }

    // MARK: - Space

    /// The bytes of the file that hold nothing: the pages of deleted rows.
    func freeBytes() throws -> Int {
        try pragma("freelist_count") * pragma("page_size")
    }

    private func pragma(_ name: String) throws -> Int {
        let statement = try database.prepare("PRAGMA \(name)")
        return try statement.step() ? (statement.int(0) ?? 0) : 0
    }

    /// Rewrites the file without its holes when they take at least
    /// `minimumFreeBytes` and `minimumShare` of it; 5 s for a 0.9 GB index on an
    /// M1. Skipped when the disk has no room for the second copy this needs, or
    /// when another process is writing: the next call tries again.
    @discardableResult
    func compactIfWorthwhile(minimumFreeBytes: Int = 64 << 20, minimumShare: Double = 0.2) throws -> Bool {
        let free = try freeBytes()
        let total = try pragma("page_count") * pragma("page_size")
        guard free > 0, free >= minimumFreeBytes, Double(free) >= Double(total) * minimumShare,
              hasRoom(for: 2 * (total - free)) else { return false }
        do {
            try database.execute("VACUUM")
        } catch {
            return false
        }
        // The new copy went through the write-ahead file, which keeps its size.
        try? database.execute("PRAGMA wal_checkpoint(TRUNCATE)")
        return true
    }

    /// Whether the volume of the index has `bytes` and a gigabyte to spare.
    private func hasRoom(for bytes: Int) -> Bool {
        guard let path = try? filePath(), !path.isEmpty else { return true }
        let values = try? URL(fileURLWithPath: path).deletingLastPathComponent()
            .resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        guard let available = values?.volumeAvailableCapacityForImportantUsage else { return false }
        return available > Int64(bytes) + 1 << 30
    }

    /// Where SQLite keeps this index; empty for one in memory.
    private func filePath() throws -> String {
        let statement = try database.prepare("SELECT file FROM pragma_database_list WHERE name = 'main'")
        return try statement.step() ? (statement.text(0) ?? "") : ""
    }
}
