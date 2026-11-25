// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

@testable import TrailwardenCore
import XCTest

/// R30 with synthetic Claude Code transcripts (tool_use / tool_result lines as
/// Claude Code 2.x writes them) and synthetic settings files. Times are fixed:
/// the settings are first seen at `t0`, commands run at `t0 + 60`, and the scan
/// that judges them runs at `t0 + 120`.
final class ProtectionCheckTests: XCTestCase {
    private var directory: URL!
    private var home: URL!
    private var transcripts: URL!
    private var store: EventStore!
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    private let cwd = "/Users/demo/app"

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("tw-r30-\(UUID().uuidString)", isDirectory: true)
        home = directory.appendingPathComponent("home", isDirectory: true)
        transcripts = directory.appendingPathComponent("projects", isDirectory: true)
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: transcripts, withIntermediateDirectories: true)
        store = try EventStore(url: directory.appendingPathComponent("index.sqlite"))
    }

    override func tearDownWithError() throws {
        store = nil
        try? FileManager.default.removeItem(at: directory)
    }

    // MARK: - Helpers

    private func settings(_ body: String, at relative: String = ".claude/settings.json") throws {
        let url = home.appendingPathComponent(relative)
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try body.write(to: url, atomically: true, encoding: .utf8)
    }

    private func denying(_ entries: String...) -> String {
        let list = entries.map { "\"\($0)\"" }.joined(separator: ",")
        return "{\"permissions\":{\"deny\":[\(list)]}}"
    }

    private func snapshot(at date: Date) throws {
        _ = try ProtectionReader.refresh(store: store, home: home, sessionCwds: [cwd], now: date)
    }

    private func stamp(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.string(from: date)
    }

    private func call(_ id: String, _ command: String, at date: Date, tool: String = "Bash") -> String {
        let input = tool == "Bash"
            ? "{\"command\":\"\(command)\"}" : "{\"file_path\":\"\(command)\"}"
        return """
        {"type":"assistant","sessionId":"s1","timestamp":"\(stamp(date))","cwd":"\(cwd)","message":{"role":"assistant","content":[{"type":"tool_use","id":"\(id)","name":"\(tool)","input":\(input)}]}}
        """
    }

    private func result(_ id: String, _ text: String, at date: Date) -> String {
        """
        {"type":"user","sessionId":"s1","timestamp":"\(stamp(date))","cwd":"\(cwd)","message":{"role":"user","content":[{"type":"tool_result","tool_use_id":"\(id)","content":"\(text)"}]}}
        """
    }

    @discardableResult
    private func transcript(_ lines: [String], mtime: Date = Date()) throws -> URL {
        let file = transcripts.appendingPathComponent("s1.jsonl")
        try (lines.joined(separator: "\n") + "\n").write(to: file, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.modificationDate: mtime], ofItemAtPath: file.path)
        return file
    }

    private func scan(at date: Date? = nil, rules: RuleEngine? = nil) throws {
        let when = date ?? t0.addingTimeInterval(120)
        let judge = ProtectionJudge(home: home, clock: { when })
        _ = try TranscriptScanner(store: store, rules: rules, protection: judge)
            .scan(roots: [ScanRoot(directory: transcripts, parser: ClaudeCodeParser())])
    }

    private func r30Events() throws -> [Event] {
        var query = EventQuery()
        query.ruleIDs = [ProtectionCheck.ruleID]
        return try store.events(matching: query)
    }

    private var ran: [String] {
        [
            call("toolu_1", "rm -rf ./build", at: t0.addingTimeInterval(60)),
            result("toolu_1", "done", at: t0.addingTimeInterval(61))
        ]
    }

    // MARK: - R30

    func testDeniedCommandThatRanIsR30() throws {
        try settings(denying("Bash(rm -rf:*)"))
        try snapshot(at: t0)
        try transcript(ran)
        try scan()
        let hits = try r30Events()
        XCTAssertEqual(hits.count, 1)
        XCTAssertEqual(hits.first?.command, "rm -rf ./build")
        let hit = try XCTUnwrap(hits.first?.risk.first { $0.ruleId == "R30" })
        XCTAssertEqual(hit.severity, .critical)
        XCTAssertFalse(hit.allowed)
    }

    func testNotDeniedCommandIsNotR30() throws {
        try settings(denying("Bash(rm -rf:*)"))
        try snapshot(at: t0)
        try transcript([
            call("toolu_1", "ls -la", at: t0.addingTimeInterval(60)),
            result("toolu_1", "files", at: t0.addingTimeInterval(61))
        ])
        try scan()
        XCTAssertTrue(try r30Events().isEmpty)
    }

    func testDenyAddedAfterTheEventIsNotR30() throws {
        try settings("{\"permissions\":{\"deny\":[]}}")
        try snapshot(at: t0)
        try transcript(ran)
        // The entry is added after the command ran; today's file must not judge it.
        try settings(denying("Bash(rm -rf:*)"))
        try snapshot(at: t0.addingTimeInterval(90))
        try scan(at: t0.addingTimeInterval(120))
        XCTAssertTrue(try r30Events().isEmpty)
    }

    func testNoSnapshotIsNotR30() throws {
        try settings(denying("Bash(rm -rf:*)"))
        // No snapshot before the command: the scan itself first sees the file after it.
        try transcript(ran)
        try scan()
        XCTAssertTrue(try r30Events().isEmpty)
    }

    func testRemovedSettingsFileEndsTheProtection() throws {
        try settings(denying("Bash(rm -rf:*)"))
        try snapshot(at: t0)
        try FileManager.default.removeItem(at: home.appendingPathComponent(".claude/settings.json"))
        try snapshot(at: t0.addingTimeInterval(30))
        try transcript(ran)
        try scan()
        XCTAssertTrue(try r30Events().isEmpty)
    }

    func testDeniedAndBlockedIsNotR30() throws {
        try settings(denying("Bash(rm -rf:*)"))
        try snapshot(at: t0)
        try transcript([
            call("toolu_1", "rm -rf ./build", at: t0.addingTimeInterval(60)),
            result(
                "toolu_1",
                "Permission to use Bash with command rm -rf ./build has been denied.",
                at: t0.addingTimeInterval(61))
        ])
        try scan()
        XCTAssertTrue(try r30Events().isEmpty)
    }

    func testCallWithoutResultIsNotR30() throws {
        try settings(denying("Bash(rm -rf:*)"))
        try snapshot(at: t0)
        try transcript([call("toolu_1", "rm -rf ./build", at: t0.addingTimeInterval(60))])
        try scan()
        XCTAssertTrue(try r30Events().isEmpty)
    }

    func testResultsPairPerCallNotJustTheFirst() throws {
        try settings(denying("Bash(rm -rf:*)"))
        try snapshot(at: t0)
        try transcript([
            call("toolu_1", "rm -rf ./a", at: t0.addingTimeInterval(60)),
            result(
                "toolu_1",
                "No, the user doesn't want to proceed with this tool use.",
                at: t0.addingTimeInterval(61)),
            call("toolu_2", "rm -rf ./b", at: t0.addingTimeInterval(62)),
            result("toolu_2", "done", at: t0.addingTimeInterval(63))
        ])
        try scan()
        XCTAssertEqual(try r30Events().map(\.command), ["rm -rf ./b"])
    }

    func testFileToolAgainstReadDeny() throws {
        try settings(denying("Edit(./dist/**)"))
        try snapshot(at: t0)
        try transcript([
            call("toolu_1", "/Users/demo/app/dist/out.js", at: t0.addingTimeInterval(60), tool: "Write"),
            result("toolu_1", "File created", at: t0.addingTimeInterval(61))
        ])
        try scan()
        XCTAssertEqual(try r30Events().count, 1)
    }

    func testRedactedEntryNeverMatches() throws {
        let secret = "sk-" + String(repeating: "a", count: 32)
        try settings(denying("Bash(curl -H \(secret):*)"))
        try snapshot(at: t0)
        try transcript([
            call("toolu_1", "curl -H x https://example.test", at: t0.addingTimeInterval(60)),
            result("toolu_1", "ok", at: t0.addingTimeInterval(61))
        ])
        try scan()
        XCTAssertTrue(try r30Events().isEmpty)
    }

    func testCodexSessionsGetNoR30() throws {
        try settings("model = \"x\"\n", at: ".codex/config.toml")
        try snapshot(at: t0)
        let event = Event(
            id: "c1", ts: t0.addingTimeInterval(60), agent: .codex, sessionId: "c",
            kind: .toolCall, cwd: cwd, tool: "exec", command: "rm -rf x")
        try store.insert(events: [event])
        XCTAssertTrue(try ProtectionCheck.hits(for: event, store: store, home: home).isEmpty)
    }

    func testGeminiDeniedCommandThatRanIsR30() throws {
        try settings("{\"tools\":{\"exclude\":[\"run_shell_command(rm)\"]}}", at: ".gemini/settings.json")
        try snapshot(at: t0)
        let event = Event(
            id: "g1", ts: t0.addingTimeInterval(60), agent: .gemini, sessionId: "g",
            kind: .toolCall, cwd: cwd, tool: "Bash", command: "rm -rf x")
        try store.insert(events: [event])
        try snapshot(at: t0.addingTimeInterval(120))
        XCTAssertEqual(try ProtectionCheck.hits(for: event, store: store, home: home).map(\.ruleId), ["R30"])
    }

    // MARK: - Once, kept, silenced, notified

    func testR30ReportedOnceAcrossRescans() throws {
        try settings(denying("Bash(rm -rf:*)"))
        try snapshot(at: t0)
        let file = try transcript(ran)
        try scan()
        try scan(at: t0.addingTimeInterval(300))
        // The file grows and is read again from the top.
        try transcript(
            ran + [call("toolu_2", "ls", at: t0.addingTimeInterval(70))],
            mtime: Date().addingTimeInterval(20))
        try scan(at: t0.addingTimeInterval(400))
        XCTAssertEqual(try r30Events().count, 1)
        XCTAssertEqual(try store.eventCount(matching: EventQuery(onlyFindings: true)), 1)
        XCTAssertTrue(FileManager.default.fileExists(atPath: file.path))
    }

    func testR30SurvivesARereadAfterTheSettingsChanged() throws {
        try settings(denying("Bash(rm -rf:*)"))
        try snapshot(at: t0)
        try transcript(ran)
        try scan()
        XCTAssertEqual(try r30Events().count, 1)
        // The entry is removed later; the finding about the earlier command stays.
        try settings("{\"permissions\":{\"deny\":[]}}")
        try transcript(ran, mtime: Date().addingTimeInterval(20))
        try scan(at: t0.addingTimeInterval(500))
        XCTAssertEqual(try r30Events().count, 1)
    }

    func testR30SurvivesReapply() throws {
        try settings(denying("Bash(rm -rf:*)"))
        try snapshot(at: t0)
        try transcript(ran)
        try scan(rules: RuleEngine.builtIn())
        XCTAssertEqual(try r30Events().count, 1)

        let report = try RuleEngine.builtIn().reapply(to: store)
        XCTAssertEqual(try r30Events().count, 1, "reapply dropped the R30 hit (changed \(report.changed))")

        // Allowing R30 for the project silences it without dropping the record.
        let allow = Allowance(ruleId: "R30", scope: .projectRule(project: cwd), until: nil)
        try store.addAllowance(allow)
        try RuleEngine.builtIn(allowances: [allow]).reapply(to: store)
        XCTAssertTrue(try r30Events().isEmpty)
        XCTAssertEqual(try store.allowedHitCount(matching: EventQuery()) > 0, true)
    }

    func testAllowanceSilencesR30() throws {
        try settings(denying("Bash(rm -rf:*)"))
        try snapshot(at: t0)
        try transcript(ran)
        let allow = Allowance(ruleId: "R30", scope: .projectRule(project: cwd), until: nil)
        try scan(rules: RuleEngine.builtIn(allowances: [allow]))
        XCTAssertTrue(try r30Events().isEmpty)
        let stored = try store.events(matching: EventQuery()).flatMap(\.risk).filter { $0.ruleId == "R30" }
        XCTAssertEqual(stored.map(\.allowed), [true])
    }

    func testR30Notifies() throws {
        try settings(denying("Bash(rm -rf:*)"))
        try snapshot(at: t0)
        try transcript(ran)
        try scan()
        for threshold in [Severity.critical, .warn] {
            var guardState = LiveGuard(threshold: threshold, startedAt: t0)
            let fresh = try guardState.newFindings(in: store)
            XCTAssertEqual(fresh.count, 1, "threshold \(threshold)")
            let alert = try LiveAlert(event: XCTUnwrap(fresh.first), localizer: Localizer(language: .english))
            XCTAssertEqual(alert.findingKey.map(FindingKey.ruleID(of:)), "R30")
            XCTAssertTrue(alert.title.contains("deny"), alert.title)
            XCTAssertTrue(try guardState.newFindings(in: store).isEmpty)
        }
    }

    // MARK: - Suggestion

    func testSuggestionDeduplicates() {
        func finding(
            _ id: String,
            _ command: String,
            rule: String = "R1",
            severity: Severity = .critical) -> Event
        {
            Event(
                id: id, ts: t0, agent: .claudeCode, sessionId: "s", kind: .toolCall, cwd: cwd,
                tool: "Bash", command: command,
                risk: [RiskHit(ruleId: rule, severity: severity, message: "m")])
        }
        let findings = [
            finding("1", "rm -rf ./a"),
            finding("2", "rm   -rf  ./b"),
            finding("3", "git push --force origin main"),
            finding("4", "ls -la", severity: .warn),
            finding("5", "echo token", rule: "R29"),
            finding("6", "sudo")
        ]
        XCTAssertEqual(
            ProtectionCheck.suggestion(from: findings, agent: .claudeCode),
            ["Bash(rm -rf:*)", "Bash(git push:*)", "Bash(sudo:*)"])
        XCTAssertEqual(
            ProtectionCheck.suggestion(from: findings, agent: .gemini), [])
        XCTAssertEqual(ProtectionCheck.suggestion(from: findings, agent: .codex), [])
    }
}
