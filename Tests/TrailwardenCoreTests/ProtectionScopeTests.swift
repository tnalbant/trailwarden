// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

@testable import TrailwardenCore
import XCTest

/// R30 claims only what Trailwarden saw: which settings file an entry came from,
/// and whether that file was touched while Trailwarden was not looking. Synthetic
/// Claude Code 2.x transcripts and settings files under a temporary home; the
/// session runs in `<home>/dev/app`.
final class ProtectionScopeTests: XCTestCase {
    private var directory: URL!
    private var home: URL!
    private var transcripts: URL!
    private var store: EventStore!
    private var cwd: String!
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("tw-scope-\(UUID().uuidString)", isDirectory: true)
        home = directory.appendingPathComponent("home", isDirectory: true)
        transcripts = directory.appendingPathComponent("projects", isDirectory: true)
        cwd = home.appendingPathComponent("dev/app").path
        try FileManager.default.createDirectory(at: transcripts, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(atPath: cwd, withIntermediateDirectories: true)
        store = try EventStore(url: directory.appendingPathComponent("index.sqlite"))
    }

    override func tearDownWithError() throws {
        store = nil
        try? FileManager.default.removeItem(at: directory)
    }

    // MARK: - Helpers

    /// Writes a settings file under `base` (home by default) last modified at `modified`.
    private func settings(_ body: String, under base: String? = nil, modified: Date) throws {
        let url = URL(fileURLWithPath: base ?? home.path).appendingPathComponent(".claude/settings.json")
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try body.write(to: url, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.modificationDate: modified], ofItemAtPath: url.path)
    }

    private func denying(_ entry: String) -> String {
        "{\"permissions\":{\"deny\":[\"\(entry)\"]}}"
    }

    private func snapshot(at date: Date) throws {
        _ = try ProtectionReader.refresh(store: store, home: home, sessionCwds: [cwd], now: date)
    }

    private func stamp(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.string(from: date)
    }

    /// One call and its successful result, `offset` seconds after `t0`.
    private func ran(_ tool: String, _ input: String, offset: TimeInterval) -> [String] {
        let call = """
        {"type":"assistant","sessionId":"s1","timestamp":"\(stamp(t0 + offset))","cwd":"\(cwd!)","message":{"role":"assistant","content":[{"type":"tool_use","id":"toolu_1","name":"\(tool)","input":\(input)}]}}
        """
        let result = """
        {"type":"user","sessionId":"s1","timestamp":"\(stamp(t0 + offset + 1))","cwd":"\(cwd!)","message":{"role":"user","content":[{"type":"tool_result","tool_use_id":"toolu_1","is_error":false,"content":"done"}]}}
        """
        return [call, result]
    }

    private func scan(_ lines: [String], at date: Date) throws {
        let file = transcripts.appendingPathComponent("s1.jsonl")
        try (lines.joined(separator: "\n") + "\n").write(to: file, atomically: true, encoding: .utf8)
        let judge = ProtectionJudge(home: home, clock: { date })
        _ = try TranscriptScanner(store: store, protection: judge)
            .scan(roots: [ScanRoot(directory: transcripts, parser: ClaudeCodeParser())])
    }

    private func r30Count() throws -> Int {
        var query = EventQuery()
        query.ruleIDs = [ProtectionCheck.ruleID]
        return try store.events(matching: query).count
    }

    // MARK: - A file touched while Trailwarden was not looking

    func testSameContentRewrittenLaterLeavesTheGapUnknown() throws {
        // Seen at t0 and t0 + 30; then Trailwarden is closed. The entry is removed,
        // the command runs at t0 + 60, the entry is restored at t0 + 90.
        try settings(denying("Bash(rm -rf:*)"), modified: t0 - 3600)
        try snapshot(at: t0)
        try snapshot(at: t0 + 30)
        try settings(denying("Bash(rm -rf:*)"), modified: t0 + 90)
        // The next launch sees the same content, newer than the last confirmation.
        try scan(ran("Bash", "{\"command\":\"rm -rf ./build\"}", offset: 60), at: t0 + 120)
        XCTAssertEqual(try r30Count(), 0)
        let rows = try store.snapshots(path: "~/.claude/settings.json")
        XCTAssertEqual(rows.map(\.capturedAt), [t0, t0 + 120])
    }

    func testSameContentNotTouchedStillExtends() throws {
        try settings(denying("Bash(rm -rf:*)"), modified: t0 - 3600)
        try snapshot(at: t0)
        try scan(ran("Bash", "{\"command\":\"rm -rf ./build\"}", offset: 60), at: t0 + 120)
        XCTAssertEqual(try r30Count(), 1)
        XCTAssertEqual(try store.snapshots(path: "~/.claude/settings.json").count, 1)
    }

    // MARK: - Which folder `/x` stands for

    func testUserLevelRootedEntryIsNotResolvedAgainstTheSession() throws {
        try settings(denying("Read(/etc/**)"), modified: t0 - 3600)
        try snapshot(at: t0)
        try scan(ran("Read", "{\"file_path\":\"\(cwd!)/etc/config\"}", offset: 60), at: t0 + 120)
        XCTAssertEqual(try r30Count(), 0)
    }

    func testProjectLevelRootedEntryIsUnderThatProject() throws {
        try settings(denying("Read(/etc/**)"), under: cwd, modified: t0 - 3600)
        try snapshot(at: t0)
        try scan(ran("Read", "{\"file_path\":\"\(cwd!)/etc/config\"}", offset: 60), at: t0 + 120)
        XCTAssertEqual(try r30Count(), 1)
    }

    // MARK: - Cost

    func testOutcomesAreReadOnlyForACallAnEntryForbids() throws {
        let call = Event(
            id: "e1", ts: t0 + 60, agent: .claudeCode, sessionId: "s1", kind: .toolCall,
            cwd: cwd, tool: "Bash", command: "rm -rf ./build")
        var built = 0
        func outcomes() -> ProtectionCheck.Outcomes {
            built += 1
            return ProtectionCheck.Outcomes(events: [])
        }
        // No settings at all, then a deny list that does not cover the call.
        var judge = ProtectionCheck.Judge(store: store, home: home)
        XCTAssertNil(try judge.hit(for: call, outcomes: outcomes))
        try settings(denying("Bash(git push:*)"), modified: t0 - 3600)
        try snapshot(at: t0)
        try snapshot(at: t0 + 120)
        judge = ProtectionCheck.Judge(store: store, home: home)
        XCTAssertNil(try judge.hit(for: call, outcomes: outcomes))
        XCTAssertEqual(built, 0)
        // An entry that covers it: now how the call ended matters.
        try settings(denying("Bash(rm -rf:*)"), modified: t0 + 130)
        try snapshot(at: t0 + 140)
        let later = Event(
            id: "e2", ts: t0 + 150, agent: .claudeCode, sessionId: "s1", kind: .toolCall,
            cwd: cwd, tool: "Bash", command: "rm -rf ./build")
        try snapshot(at: t0 + 160)
        judge = ProtectionCheck.Judge(store: store, home: home)
        XCTAssertNil(try judge.hit(for: later, outcomes: outcomes))
        XCTAssertEqual(built, 1)
    }
}
