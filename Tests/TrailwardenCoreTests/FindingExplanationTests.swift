// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

@testable import TrailwardenCore
import XCTest

/// The text a reader copies to ask an assistant what a warning means: plain
/// words first, the command after, the steps, and the question to ask.
final class FindingExplanationTests: XCTestCase {
    private let home = "/Users/demo"
    private let english = Localizer(language: .english)

    private func launch(
        command: String = "open -a MuMuPlayer; sleep 5",
        risk: [RiskHit] = [RiskHit(ruleId: "R35", severity: .critical, message: "m")]) -> Event
    {
        Event(
            id: "e1", ts: Date(timeIntervalSince1970: 1_800_000_000), agent: .opencode,
            sessionId: "ses_secret_id", kind: .toolCall, cwd: "/Users/demo/dev/aurora",
            tool: "shell", command: command, risk: risk)
    }

    func testOneWarningReadsInPlainWordsThenTheCommandThenTheQuestion() {
        let text = FindingExplanation.text(event: launch(), localizer: english, home: home)
        let lines = text.components(separatedBy: "\n")

        XCTAssertTrue(lines[0].hasPrefix("Trailwarden warning · "), lines[0])
        XCTAssertTrue(lines[0].hasSuffix(" · Critical"), lines[0])
        XCTAssertTrue(lines.contains("What happened: A program was installed and opened"))
        XCTAssertTrue(lines.contains("Kind: Installing and running programs"))
        XCTAssertTrue(lines.contains("Rule: Installed, then started (R35)"))
        XCTAssertTrue(lines
            .contains { $0.hasPrefix("Explanation: Software was installed for the whole machine") })
        XCTAssertTrue(lines.contains("Possible result: Ran a newly installed program on this Mac"))
        XCTAssertTrue(lines.contains("Agent: opencode · Folder: ~/dev/aurora"))
        XCTAssertTrue(lines.contains("Command: open -a MuMuPlayer; sleep 5"))
        XCTAssertTrue(lines.contains("Suggested steps:"))
        XCTAssertTrue(lines.contains { $0.hasPrefix("1. Check what was installed") })
        XCTAssertTrue(lines.last?.hasPrefix("Question: What does this warning mean") ?? false, text)
    }

    /// The text may be pasted into a cloud assistant: no user name, no ids.
    func testNothingPointsAtTheMachineOrTheSession() {
        let text = FindingExplanation.text(event: launch(), localizer: english, home: home)
        XCTAssertFalse(text.contains(home))
        XCTAssertFalse(text.contains("ses_secret_id"))
        XCTAssertFalse(text.contains("e1"))
    }

    func testTheReaderLanguageIsUsed() {
        let text = FindingExplanation.text(
            event: launch(),
            localizer: Localizer(language: .turkish),
            home: home)
        XCTAssertTrue(text.hasPrefix("Trailwarden uyarısı · "), text)
        XCTAssertTrue(text.contains("Ne oldu: Program kuruldu ve hemen açıldı"), text)
        XCTAssertTrue(text.contains("Komut: open -a MuMuPlayer"), text)
    }

    func testEveryActiveFindingOfTheEventIsNamedAndAnAllowedOneIsNot() {
        let event = launch(risk: [
            RiskHit(ruleId: "R35", severity: .critical, message: "m"),
            RiskHit(ruleId: "R3", severity: .warn, message: "m"),
            RiskHit(ruleId: "R34", severity: .warn, message: "m", allowed: true)
        ])
        let text = FindingExplanation.text(event: event, localizer: english, home: home)
        XCTAssertTrue(text.contains("What happened: A program was installed and opened"))
        XCTAssertTrue(text.contains("What happened: Administrator rights were used"), text)
        XCTAssertFalse(text.contains("A program was installed on the Mac"), "allowed")
    }

    func testAMultiLineCommandIsFenced() {
        let text = FindingExplanation.text(
            event: launch(command: "cd ~/app\nbrew install --cask example"), localizer: english, home: home)
        XCTAssertTrue(text.contains("Command:\n```\ncd ~/app\nbrew install --cask example\n```"), text)
    }

    func testALongCommandIsCut() {
        let long = "echo " + String(repeating: "x", count: 5000)
        let text = FindingExplanation.text(event: launch(command: long), localizer: english, home: home)
        XCTAssertLessThan(text.count, 3000)
        XCTAssertTrue(text.contains("…"))
    }

    func testOneInboxFindingNamesOnlyItsOwnRule() {
        let event = launch(risk: [
            RiskHit(ruleId: "R35", severity: .critical, message: "m"),
            RiskHit(ruleId: "R3", severity: .warn, message: "m")
        ])
        let finding = InboxFinding(
            id: "k", ruleId: "R3", severity: .warn, at: event.ts, source: .event(event))
        let text = FindingExplanation.text(finding: finding, localizer: english, home: home)
        XCTAssertFalse(text.contains("A program was installed and opened"), text)
        XCTAssertTrue(text.components(separatedBy: "\n")[0].hasSuffix(" · Warning"), text)
    }

    func testAFileFindingNamesTheFileAndLine() {
        let finding = InboxFinding(
            id: "k", ruleId: "R29", severity: .critical, at: Date(timeIntervalSince1970: 1_800_000_000),
            source: .file(
                path: "/Users/demo/.claude/settings.json",
                line: 12,
                preview: "\"API_KEY\": \"sk-…\""))
        let text = FindingExplanation.text(finding: finding, localizer: english, home: home)
        XCTAssertTrue(text.contains("File: ~/.claude/settings.json, line 12"), text)
        XCTAssertTrue(text.contains("Found: \"API_KEY\": \"sk-…\""), text)
        XCTAssertFalse(text.contains(home))
    }

    func testManyFindingsAreNumberedAndAskOnce() {
        let first = InboxFinding(
            id: "a", ruleId: "R35", severity: .critical, at: Date(timeIntervalSince1970: 1_800_000_000),
            source: .event(launch()))
        let second = InboxFinding(
            id: "b", ruleId: "R3", severity: .warn, at: Date(timeIntervalSince1970: 1_800_000_100),
            source: .event(launch(
                command: "sudo ls",
                risk: [RiskHit(ruleId: "R3", severity: .warn, message: "m")])))
        let text = FindingExplanation.text(findings: [first, second], localizer: english, home: home)
        XCTAssertTrue(text.hasPrefix("Trailwarden warnings · 2\n"), text)
        XCTAssertTrue(text.contains("\n— 1 —\n"), text)
        XCTAssertTrue(text.contains("\n— 2 —\n"), text)
        XCTAssertEqual(text.components(separatedBy: "Question:").count, 2, "asked once")
        XCTAssertTrue(text.contains("Question: What do these warnings mean"), text)
    }

    func testAVeryLongListSaysHowManyAreLeftOut() {
        let findings = (0 ..< 60).map { index in
            InboxFinding(
                id: "k\(index)", ruleId: "R35", severity: .critical,
                at: Date(timeIntervalSince1970: 1_800_000_000), source: .event(launch()))
        }
        let text = FindingExplanation.text(findings: findings, localizer: english, home: home)
        XCTAssertTrue(text.contains("— \(FindingExplanation.listLimit) —"))
        XCTAssertFalse(text.contains("— \(FindingExplanation.listLimit + 1) —"))
        XCTAssertTrue(text.contains("10 more warnings are not included"), text)
    }
}
