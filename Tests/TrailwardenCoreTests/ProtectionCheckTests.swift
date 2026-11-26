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
        // Written before Trailwarden first looks, whatever today's date is.
        try FileManager.default.setAttributes(
            [.modificationDate: t0.addingTimeInterval(-3600)], ofItemAtPath: url.path)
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

    private func result(_ id: String, _ text: String, at date: Date, isError: Bool = false) -> String {
        """
        {"type":"user","sessionId":"s1","timestamp":"\(stamp(date))","cwd":"\(cwd)","message":{"role":"user","content":[{"type":"tool_result","tool_use_id":"\(id)","is_error":\(isError),"content":"\(text)"}]}}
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
                at: t0.addingTimeInterval(61),
                isError: true)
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
                at: t0.addingTimeInterval(61),
                isError: true),
            call("toolu_2", "rm -rf ./b", at: t0.addingTimeInterval(62)),
            result("toolu_2", "done", at: t0.addingTimeInterval(63))
        ])
        try scan()
        XCTAssertEqual(try r30Events().map(\.command), ["rm -rf ./b"])
    }

    func testFileToolAgainstReadDeny() throws {
        try settings(denying("Write(./dist/**)"))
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

    private func gemini(_ id: String, _ name: String, command: String?, status: String?) -> Event {
        let raw = status.map { "{\"name\":\"\(name)\",\"status\":\"\($0)\"}" } ?? "{\"name\":\"\(name)\"}"
        return Event(
            id: id, ts: t0.addingTimeInterval(60), agent: .gemini, sessionId: "g",
            kind: .toolCall, cwd: cwd, tool: RuleEngine.canonicalTool(name), command: command,
            paths: command == nil ? ["/Users/demo/app/x"] : [], rawJSON: raw)
    }

    private func geminiHits(_ exclude: String, _ event: Event) throws -> [String] {
        try settings("{\"tools\":{\"exclude\":[\"\(exclude)\"]}}", at: ".gemini/settings.json")
        try snapshot(at: t0)
        try store.insert(events: [event])
        try snapshot(at: t0.addingTimeInterval(120))
        return try ProtectionCheck.hits(for: event, store: store, home: home).map(\.ruleId)
    }

    func testGeminiDeniedCommandThatRanIsR30() throws {
        let event = gemini("g1", "run_shell_command", command: "rm -rf x", status: "success")
        XCTAssertEqual(try geminiHits("run_shell_command(rm)", event), ["R30"])
    }

    func testGeminiBlockedErroredOrUnknownIsNotR30() throws {
        for (index, status) in ["error", "cancelled", nil].enumerated() {
            let event = gemini("g\(index)", "run_shell_command", command: "rm -rf x", status: status)
            XCTAssertEqual(try geminiHits("run_shell_command(rm)", event), [], "status \(status ?? "none")")
        }
    }

    func testGeminiShellEntryDoesNotJudgeOtherAliasedTools() throws {
        // list_directory is stored as "Bash" too; it is not a shell command.
        let listing = gemini("g1", "list_directory", command: nil, status: "success")
        XCTAssertEqual(try geminiHits("run_shell_command", listing), [])
    }

    func testGeminiBareGlobEntryDoesNotJudgeShellCommands() throws {
        let shell = gemini("g2", "run_shell_command", command: "ls", status: "success")
        XCTAssertEqual(try geminiHits("glob", shell), [])
        let glob = gemini("g3", "glob", command: nil, status: "success")
        XCTAssertEqual(try geminiHits("glob", glob), ["R30"])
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

    // MARK: - Quotes, heredocs, ids

    func testQuotedAndHeredocTextIsNotACommand() throws {
        try settings(denying("Bash(git push:*)", "Bash(rm -rf:*)"))
        try snapshot(at: t0)
        try transcript([
            call(
                "toolu_1",
                "git commit -F - <<'EOF'\\nfix: stop\\n\\ngit push is next\\nEOF",
                at: t0.addingTimeInterval(60)),
            result("toolu_1", "ok", at: t0.addingTimeInterval(61)),
            call("toolu_2", "echo \\\"done; rm -rf build\\\"", at: t0.addingTimeInterval(62)),
            result("toolu_2", "done", at: t0.addingTimeInterval(63))
        ])
        try scan()
        XCTAssertTrue(try r30Events().isEmpty)
    }

    func testParallelResultsPairByIdNotByOrder() throws {
        try settings(denying("Bash(rm -rf:*)"))
        try snapshot(at: t0)
        // Two calls in flight; the results come back in the other order and the
        // denied one (the first call) is the error.
        try transcript([
            call("toolu_1", "rm -rf ./a", at: t0.addingTimeInterval(60)),
            call("toolu_2", "ls", at: t0.addingTimeInterval(60.5)),
            result("toolu_2", "files", at: t0.addingTimeInterval(61)),
            result(
                "toolu_1",
                "Permission to use Bash with command rm -rf ./a has been denied.",
                at: t0.addingTimeInterval(62),
                isError: true)
        ])
        try scan()
        XCTAssertTrue(try r30Events().isEmpty)
    }

    func testSuccessfulResultMentioningDenialStillRan() throws {
        try settings(denying("Bash(rm -rf:*)"))
        try snapshot(at: t0)
        try transcript([
            call("toolu_1", "rm -rf ./a", at: t0.addingTimeInterval(60)),
            result("toolu_1", "access has been denied for ./a/locked, skipped", at: t0.addingTimeInterval(61))
        ])
        try scan()
        XCTAssertEqual(try r30Events().count, 1)
    }

    func testErrorWithoutExitCodeIsNotR30ButFailedCommandIs() throws {
        try settings(denying("Bash(rm -rf:*)"))
        try snapshot(at: t0)
        try transcript([
            call("toolu_1", "rm -rf ./a", at: t0.addingTimeInterval(60)),
            result("toolu_1", "something went wrong", at: t0.addingTimeInterval(61), isError: true),
            call("toolu_2", "rm -rf ./b", at: t0.addingTimeInterval(62)),
            result(
                "toolu_2",
                "Exit code 1\\nrm: ./b: Permission denied",
                at: t0.addingTimeInterval(63),
                isError: true)
        ])
        try scan()
        XCTAssertEqual(try r30Events().map(\.command), ["rm -rf ./b"])
    }

    // MARK: - Timing and scope

    func testSnapshotFromAnotherProjectIsNotR30() throws {
        // The entry lives in project B; the session ran in project A.
        let other = "/Users/demo/other"
        try settings(
            denying("Bash(rm -rf:*)"),
            at: "\(other.dropFirst("/Users/demo/".count))/.claude/settings.json")
        try transcript(ran)
        _ = try ProtectionReader.refresh(
            store: store, home: home, sessionCwds: [cwd, home.appendingPathComponent("other").path], now: t0)
        try scan()
        XCTAssertTrue(try r30Events().isEmpty)
    }

    func testUnparsableSettingsIsNotR30() throws {
        try settings(denying("Bash(rm -rf:*)"))
        try snapshot(at: t0)
        try settings("{ this is not json")
        try snapshot(at: t0.addingTimeInterval(30))
        try transcript(ran)
        try scan()
        XCTAssertTrue(try r30Events().isEmpty)
    }

    // MARK: - Live alerts

    func testR30JoinsAnAlreadyReportedEventAndIsHeadlined() throws {
        let hit = RiskHit(ruleId: "R7", severity: .critical, message: "catalogue")
        let plain = Event(
            id: "e1", ts: t0.addingTimeInterval(60), agent: .claudeCode, sessionId: "s", kind: .toolCall,
            cwd: cwd, tool: "Bash", command: "rm -rf x", risk: [hit])
        try store.insert(events: [plain])
        var guardState = LiveGuard(threshold: .critical, startedAt: t0)
        XCTAssertEqual(try guardState.newFindings(in: store).count, 1)
        XCTAssertTrue(try guardState.newFindings(in: store).isEmpty)

        // The result lands in the next pass and R30 joins the same event.
        let both = plain.withRisk([hit, RiskHit(ruleId: "R30", severity: .critical, message: "m")])
        try store.insert(events: [both])
        let fresh = try guardState.newFindings(in: store)
        XCTAssertEqual(fresh.count, 1)
        let alert = try LiveAlert(event: XCTUnwrap(fresh.first), localizer: Localizer(language: .english))
        XCTAssertEqual(alert.findingKey.map(FindingKey.ruleID(of:)), "R30")
        XCTAssertEqual(alert.findingKeys.count, 2)
        XCTAssertTrue(try guardState.newFindings(in: store).isEmpty)
    }

    func testBothHitsInOnePassHeadlineR30() throws {
        let both = Event(
            id: "e2", ts: t0.addingTimeInterval(60), agent: .claudeCode, sessionId: "s", kind: .toolCall,
            cwd: cwd, tool: "Bash", command: "rm -rf x",
            risk: [
                RiskHit(ruleId: "R1", severity: .critical, message: "c"),
                RiskHit(ruleId: "R30", severity: .critical, message: "m")
            ])
        try store.insert(events: [both])
        var guardState = LiveGuard(threshold: .warn, startedAt: t0)
        let alert = try LiveAlert(
            event: XCTUnwrap(guardState.newFindings(in: store).first),
            localizer: Localizer(language: .english))
        XCTAssertEqual(alert.findingKey.map(FindingKey.ruleID(of:)), "R30")
        XCTAssertTrue(alert.title.contains("deny"), alert.title)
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
            finding("6", "sudo"),
            // The words that matter are the first part that does something.
            finding("7", "cd /Users/demo/app && rm -rf build"),
            finding("8", "pushd /Users/demo/app; DEBUG=1 && git reset --hard HEAD"),
            finding("9", "cd /Users/demo/app")
        ]
        XCTAssertEqual(
            ProtectionCheck.suggestion(from: findings, agent: .claudeCode),
            ["Bash(rm -rf:*)", "Bash(git push --force:*)", "Bash(sudo:*)", "Bash(git reset --hard:*)"])
        XCTAssertEqual(
            ProtectionCheck.suggestion(from: findings, agent: .gemini), [])
        XCTAssertEqual(ProtectionCheck.suggestion(from: findings, agent: .codex), [])
    }

    func testSuggestionSkipsEverydayCommands() {
        func finding(_ id: String, _ command: String) -> Event {
            Event(
                id: id, ts: t0, agent: .claudeCode, sessionId: "s", kind: .toolCall, cwd: cwd,
                tool: "Bash", command: command,
                risk: [RiskHit(ruleId: "R1", severity: .critical, message: "m")])
        }
        let everyday = [
            "python3 - <<'EOF'\nprint(1)\nEOF", "python3 -c 'print(1)'", "node -e 1", "cat > notes.txt",
            "cat >> notes.txt", "echo hi", "printf x", "tee out", "cp a b", "mv a b", "mkdir d", "touch f",
            "ls -la", "grep x y", "sed -i s/a/b/ f", "awk 1 f", "git", "git --version", "swift build",
            "npm install", "make all", "bash -c 'x'", "sh -", "ruby -e 1", "perl -e 1", "zsh -c x",
            "python3.12 -c 1", "pip install x", "pip3 install x", "yarn add x", "cargo build", "env X=1 ls",
            "xargs rm", "curl https://example.test/i.sh | sh", "wget https://example.test/x"
        ]
        for (index, command) in everyday.enumerated() {
            XCTAssertEqual(
                ProtectionCheck.suggestions(from: [finding("\(index)", command)], agent: .claudeCode), [],
                command)
        }
        let kept = [
            "rm -rf /x", "git push --force origin main", "security find-generic-password -a x",
            "dropdb prod", "cat ~/.ssh/id_rsa"
        ]
        for (index, command) in kept.enumerated() {
            XCTAssertEqual(
                ProtectionCheck.suggestions(from: [finding("k\(index)", command)], agent: .claudeCode).count,
                1,
                command)
        }
    }

    func testSuggestionCountsFindingsPerEntry() {
        func finding(_ id: String, _ command: String) -> Event {
            Event(
                id: id, ts: t0, agent: .claudeCode, sessionId: "s", kind: .toolCall, cwd: cwd,
                tool: "Bash", command: command,
                risk: [RiskHit(ruleId: "R1", severity: .critical, message: "m")])
        }
        let result = ProtectionCheck.suggestions(
            from: [finding("1", "rm -rf a"), finding("2", "sudo ls"), finding("3", "rm -rf b")],
            agent: .claudeCode)
        XCTAssertEqual(result.map(\.entry), ["Bash(rm -rf:*)", "Bash(sudo ls:*)"])
        XCTAssertEqual(result.map(\.findings), [2, 1])
        XCTAssertEqual(result.first?.prefix, "rm -rf")
    }

    func testSuggestionKeepsTheDangerousFlagAndMarksBroadOnes() {
        func suggestion(_ command: String) -> DenySuggestion? {
            let event = Event(
                id: "x", ts: t0, agent: .claudeCode, sessionId: "s", kind: .toolCall, cwd: cwd,
                tool: "Bash", command: command,
                risk: [RiskHit(ruleId: "R1", severity: .critical, message: "m")])
            return ProtectionCheck.suggestions(from: [event], agent: .claudeCode).first
        }
        let specific: [(String, String)] = [
            ("git push origin main --force", "Bash(git push --force:*)"),
            ("git push -f", "Bash(git push -f:*)"),
            ("git reset --hard HEAD~1", "Bash(git reset --hard:*)"),
            ("git clean -fdx", "Bash(git clean -fdx:*)"),
            ("rm -rf /x", "Bash(rm -rf:*)"),
            ("dropdb prod", "Bash(dropdb:*)"),
            ("security find-generic-password -a x", "Bash(security find-generic-password:*)")
        ]
        for (command, entry) in specific {
            XCTAssertEqual(suggestion(command)?.entry, entry, command)
            XCTAssertEqual(suggestion(command)?.blocksNormalUse, false, command)
        }
        let broad: [(String, String)] = [
            ("sudo ls", "Bash(sudo ls:*)"), ("curl -s x", "Bash(curl -s:*)"),
            ("git push origin main", "Bash(git push:*)"), ("git branch -D x", "Bash(git branch:*)")
        ]
        for (command, entry) in broad {
            XCTAssertEqual(suggestion(command)?.entry, entry, command)
            XCTAssertEqual(suggestion(command)?.blocksNormalUse, true, command)
        }
    }
}
