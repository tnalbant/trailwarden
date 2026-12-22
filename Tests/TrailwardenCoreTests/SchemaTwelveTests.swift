// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

@testable import TrailwardenCore
import XCTest

/// Schema 12: rows are written only when they changed, the one-hour cache writes
/// are counted apart, old records are masked again when the shapes of a secret
/// grow, and the space deleted rows leave is given back.
final class SchemaTwelveTests: XCTestCase {
    private var url: URL!

    override func setUpWithError() throws {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("trailwarden-schema12-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        url = folder.appendingPathComponent("trailwarden.sqlite")
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: url.deletingLastPathComponent())
    }

    private func run(_ store: EventStore, _ sql: String) throws {
        _ = try store.prepareRowStatement(sql).step()
    }

    private func number(_ store: EventStore, _ sql: String) throws -> Int {
        let statement = try store.prepareRowStatement(sql)
        XCTAssertTrue(try statement.step())
        return statement.int(0) ?? 0
    }

    private func event(
        _ id: String = "e", command: String? = "ls", preview: String? = "ls", paths: [String] = [],
        risk: [RiskHit] = [], raw: String? = nil, usage: TokenCount? = nil) -> Event
    {
        Event(
            id: id, ts: Date(timeIntervalSince1970: 1000), agent: .claudeCode, sessionId: "s",
            kind: .toolCall,
            tool: "Bash", command: command, paths: paths, preview: preview, risk: risk, rawJSON: raw,
            usage: usage)
    }

    // MARK: - Writing

    func testReadingTheSameEventsAgainWritesNothing() throws {
        let store = try EventStore(url: url)
        let events = (0 ..< 20).map { event("e\($0)", command: "ls \($0)") }
        try store.insert(events: events)
        let before = try number(store, "SELECT total_changes()")
        let rowids = try number(store, "SELECT SUM(rowid) FROM events")
        try store.insert(events: events)
        // Only the session row is derived again.
        XCTAssertLessThanOrEqual(try number(store, "SELECT total_changes()") - before, 1)
        XCTAssertEqual(try number(store, "SELECT SUM(rowid) FROM events"), rowids)
    }

    func testAChangedEventIsReplacedInTheSearchIndexToo() throws {
        let store = try EventStore(url: url)
        try store.insert(events: [event(command: "echo walnut", preview: "walnut", risk: [
            RiskHit(ruleId: "R1", severity: .critical, message: "m")
        ])])
        try store.insert(events: [event(command: "echo chestnut", preview: nil)])
        XCTAssertEqual(try store.search("walnut").count, 0)
        XCTAssertEqual(try store.search("chestnut").map(\.command), ["echo chestnut"])
        XCTAssertEqual(try store.eventCount(), 1)
        XCTAssertEqual(try store.sessions().first?.criticalCount, 0)
        try run(store, "INSERT INTO events_fts(events_fts, rank) VALUES('integrity-check', 1)")
    }

    func testANewWarningDoesNotTouchTheSearchIndex() throws {
        let store = try EventStore(url: url)
        try store.insert(events: [event()])
        let before = try number(store, "SELECT total_changes()")
        try store.replaceRisk(["e": [RiskHit(ruleId: "R1", severity: .critical, message: "m")]])
        // The event and its session row, and nothing in the search tables.
        XCTAssertEqual(try number(store, "SELECT total_changes()") - before, 2)
        XCTAssertEqual(try store.search("ls").count, 1)
    }

    // MARK: - One-hour cache writes

    func testOneHourCacheWritesAreCountedApartAndCostMore() throws {
        let count = try XCTUnwrap(ClaudeCodeParser.usage([
            "model": "claude-opus-5-6",
            "usage": [
                "input_tokens": 0, "output_tokens": 0, "cache_creation_input_tokens": 1_000_000,
                "cache_creation": ["ephemeral_1h_input_tokens": 600_000, "ephemeral_5m_input_tokens": 400_000]
            ]
        ]))
        XCTAssertEqual(count.cacheWrite, 1_000_000)
        XCTAssertEqual(count.cacheWriteHour, 600_000)
        // $5 for five minutes, $8 for an hour.
        let price = try XCTUnwrap(PriceTable.builtIn.price(for: "claude-opus-5-6"))
        XCTAssertEqual(price.cost(of: count), 0.4 * 5 + 0.6 * 8, accuracy: 0.000001)

        let store = try EventStore(url: url)
        try store.insert(events: [event(usage: count)])
        XCTAssertEqual(try store.event(id: "e")?.usage, count)
    }

    func testTheHourPartIsNeverMoreThanTheWhole() {
        XCTAssertEqual(TokenCount(cacheWrite: 5, cacheWriteHour: 9).cacheWriteHour, 5)
        var sum = TokenCount(cacheWrite: 5, cacheWriteHour: 5)
        sum.add(TokenCount(cacheWrite: 3))
        XCTAssertEqual(sum.cacheWriteHour, 5)
        XCTAssertEqual(sum.processed, 8, "the hour part is inside the cache writes")
    }

    // MARK: - Upgrade

    /// An index of schema 11: its update trigger, no hour column.
    private func makeSchemaElevenFile(_ events: [Event]) throws {
        let store = try EventStore(url: url)
        try store.insert(events: events)
        for agent in Agent.allCases {
            try store.markReread(agent: agent)
            try store.recordScan(
                path: "/tmp/\(agent.rawValue)", agent: agent, size: 1, mtime: 1, sessionId: nil, events: 1,
                skipped: 0)
        }
        try run(store, "ALTER TABLE events DROP COLUMN tok_cache_write_hour")
        try run(store, "DROP TRIGGER events_au")
        try run(store, """
        CREATE TRIGGER events_au AFTER UPDATE ON events BEGIN
            INSERT INTO events_fts(events_fts, rowid, preview, command, tool, paths)
            VALUES ('delete', old.rowid, old.preview, old.command, old.tool, old.paths);
            INSERT INTO events_fts(rowid, preview, command, tool, paths)
            VALUES (new.rowid, new.preview, new.command, new.tool, new.paths);
        END
        """)
        try run(store, "DROP INDEX idx_events_hits")
        try run(store, "DELETE FROM meta WHERE key = 'masking'")
        try run(store, "PRAGMA user_version = 11")
    }

    func testAnElevenIndexIsUpgradedAndOnlyClaudeIsReadAgain() throws {
        try makeSchemaElevenFile([event(preview: "walnut")])
        let store = try EventStore(url: url)
        XCTAssertEqual(try store.schemaVersion(), 12)
        XCTAssertTrue(try store.columnExists("tok_cache_write_hour", in: "events"))
        XCTAssertNil(try store.fileSignature(path: "/tmp/claude-code"))
        XCTAssertNotNil(try store.fileSignature(path: "/tmp/codex"))
        XCTAssertEqual(try number(store, "SELECT COUNT(*) FROM rereads"), 0)
        XCTAssertEqual(try store.search("walnut").count, 1)
        try store.insert(events: [event(preview: "chestnut")])
        XCTAssertEqual(try store.search("walnut").count, 0)
        XCTAssertEqual(try store.search("chestnut").count, 1)
    }

    // MARK: - Masking old records

    private let secret = "1234567890:" + String(repeating: "T", count: 35)

    func testOldRecordsAreMaskedOnceMore() throws {
        try makeSchemaElevenFile([
            event(
                "old",
                command: "curl https://api.example.test/bot\(secret)/x",
                preview: secret,
                paths: ["/tmp/\(secret)"],
                raw: secret),
            event("plain", command: "ls -la")
        ])
        let store = try EventStore(url: url)
        try run(store, "UPDATE sessions SET title = 'Send \(secret)'")
        XCTAssertEqual(try store.search("T" + String(repeating: "T", count: 34)).count, 1)

        XCTAssertEqual(try store.maskAgainIfNeeded(), 1)

        let old = try XCTUnwrap(store.event(id: "old"))
        for text in try [
            old.command,
            old.preview,
            old.paths.first,
            old.rawJSON,
            store.sessions().first?.title
        ] {
            XCTAssertEqual(text?.contains("[redacted:telegram-token]"), true, text ?? "nil")
            XCTAssertEqual(text?.contains(secret), false)
        }
        XCTAssertEqual(try store.event(id: "plain")?.command, "ls -la")
        XCTAssertEqual(try store.search(String(repeating: "T", count: 35)).count, 0)
        XCTAssertNil(try store.maskAgainIfNeeded(), "once is enough")

        // The bytes are gone from the files too, not only from the rows.
        for suffix in ["", "-wal"] {
            let path = url.path + suffix
            guard let data = FileManager.default.contents(atPath: path) else { continue }
            XCTAssertNil(data.range(of: Data(secret.utf8)), path)
        }
    }

    func testANewIndexHasNothingToMaskAgain() throws {
        let store = try EventStore(url: url)
        try store.insert(events: [event()])
        XCTAssertNil(try store.maskAgainIfNeeded())
    }

    // MARK: - Allowances

    /// The quick way has to give what running every rule again gives.
    func testAnAllowanceIsAppliedWithoutRunningTheRulesAgain() throws {
        let store = try EventStore(url: url)
        let commands = [
            "rm -rf ~/Documents",
            "rm -rf ~/Documents; cat ~/.ssh/id_rsa",
            "cat ~/.ssh/id_rsa",
            "ls"
        ]
        let events = ["/tmp/a", "/tmp/a/sub", "/tmp/b"].flatMap { folder in
            commands.enumerated().map { index, command in
                Event(
                    id: "\(folder)-\(index)", ts: Date(timeIntervalSince1970: Double(1000 + index)),
                    agent: .codex,
                    sessionId: folder, kind: .toolCall, cwd: folder, tool: "Bash", command: command, risk: [],
                    rawJSON: nil)
            }
        }
        try store.insert(events: RuleEngine.builtIn().annotate(events))
        let rule = try XCTUnwrap(store.event(id: "/tmp/a-2")?.risk.first?.ruleId)
        func risks() throws -> [String: [RiskHit]] {
            try Dictionary(uniqueKeysWithValues: store.eventsForReevaluation().map { ($0.id, $0.risk) })
        }
        let before = try risks()

        let allowance = Allowance(ruleId: rule, scope: .projectRule(project: "/tmp/a"), until: nil)
        try store.addAllowance(allowance)
        XCTAssertEqual(try store.reapplyAllowances(for: rule), 4, "two commands in two folders")
        let quick = try risks()
        XCTAssertNotEqual(quick, before)
        XCTAssertEqual(
            try RuleEngine.grading(store, rules: RuleCatalog.builtIn()).reapply(to: store).changed,
            0)
        XCTAssertEqual(try risks(), quick)

        try store.removeAllowance(id: allowance.id)
        XCTAssertEqual(try store.reapplyAllowances(for: rule), 4)
        XCTAssertEqual(try risks(), before)

        let plan = try store
            .prepareRowStatement("EXPLAIN QUERY PLAN SELECT id FROM events WHERE risk <> '[]'")
        XCTAssertTrue(try plan.step())
        XCTAssertEqual(plan.text(3)?.contains("idx_events_hits"), true)
    }

    // MARK: - Upkeep

    func testUpkeepJudgesTheHistoryOnceAndAfterAnInterruptedRuleChange() throws {
        let store = try EventStore(url: url)
        XCTAssertFalse(try store.isUpkeepDue(), "nothing stored, nothing to go through")
        try store.insert(events: [event(command: "rm -rf ~/Documents")])
        let rules = try RuleCatalog.builtIn()
        XCTAssertTrue(try store.isUpkeepDue())
        XCTAssertEqual(try EventStore.upkeep(at: url) { rules }.regraded, 1)
        XCTAssertEqual(try store.event(id: "e")?.risk.isEmpty, false)
        XCTAssertFalse(try store.isUpkeepDue())
        XCTAssertFalse(try store.upkeep { rules }.changedAnything)

        // The app quit after a rule was switched off and before the run ended.
        try store.rulesChanged()
        XCTAssertTrue(try store.isUpkeepDue())
        XCTAssertEqual(try store.upkeep { [] }.regraded, 1)
        XCTAssertEqual(try store.event(id: "e")?.risk, [])
        XCTAssertFalse(try store.isUpkeepDue())
    }

    func testADayIsCountedWhole() throws {
        let store = try EventStore(url: url)
        let critical = [RiskHit(ruleId: "R1", severity: .critical, message: "m")]
        let allowed = [RiskHit(ruleId: "R1", severity: .critical, message: "m", allowed: true)]
        let warning = [RiskHit(ruleId: "R9", severity: .warn, message: "m")]
        let hits: [Int: [RiskHit]] = [0: critical, 1: warning, 2: allowed]
        let events = (0 ..< 1500).map { (index: Int) -> Event in
            let kind: EventKind = index % 3 == 0 ? .message : .toolCall
            return Event(
                id: "e\(index)", ts: Date(timeIntervalSince1970: Double(index)), agent: .codex,
                sessionId: "s",
                kind: kind, risk: hits[index % 100] ?? [], rawJSON: nil)
        }
        try store.insert(events: events)
        let day = try store.dayCounts(since: Date(timeIntervalSince1970: 300))
        XCTAssertEqual(day.critical, 12)
        XCTAssertEqual(day.warnings, 12)
        XCTAssertEqual(day.messages, 400)
    }

    // MARK: - Space

    func testSpaceOfDeletedRowsIsGivenBack() throws {
        let store = try EventStore(url: url)
        let long = String(repeating: "ordinary text ", count: 140)
        try store.insert(events: (0 ..< 2000).map { event("e\($0)", preview: long, raw: long) })
        XCTAssertFalse(try store.compactIfWorthwhile(minimumFreeBytes: 1 << 20), "nothing is free yet")
        try run(store, "DELETE FROM events WHERE rowid % 4 > 0")
        let before = try store.freeBytes()
        XCTAssertGreaterThan(before, 1 << 20)
        XCTAssertFalse(try store.compactIfWorthwhile(minimumFreeBytes: 1 << 30), "too little to be worth it")
        let rowids = try number(store, "SELECT SUM(rowid) FROM events")
        XCTAssertTrue(try store.compactIfWorthwhile(minimumFreeBytes: 1 << 20))
        // The search index knows a record by its row number alone.
        XCTAssertEqual(try number(store, "SELECT SUM(rowid) FROM events"), rowids)
        try run(store, "INSERT INTO events_fts(events_fts, rank) VALUES('integrity-check', 1)")
        XCTAssertLessThan(try store.freeBytes(), before / 10)
        XCTAssertEqual(try store.eventCount(), 500)
        XCTAssertEqual(try store.integrityCheck(), "ok")
    }
}
