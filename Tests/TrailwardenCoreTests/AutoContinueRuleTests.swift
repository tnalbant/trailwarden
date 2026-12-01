// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

@testable import TrailwardenCore
import XCTest

/// R36: the agent's app told it to continue while nobody was watching, and it
/// ran something. On 1 December 2026 OpenCode wrote "The server restarted…
/// Continue" 25 hours after the reader had dismissed the agent's "shall I
/// install?" question, and the agent installed and opened an emulator.
final class AutoContinueRuleTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    private func note(_ id: String, at seconds: TimeInterval, _ mark: AutoContinue.Mark) -> Event {
        Event(
            id: id, ts: t0.addingTimeInterval(seconds), agent: .opencode, sessionId: "s", kind: .message,
            tool: mark.rawValue, preview: "The server restarted while you were working.", role: .harness)
    }

    private func user(_ id: String, at seconds: TimeInterval) -> Event {
        Event(
            id: id, ts: t0.addingTimeInterval(seconds), agent: .opencode, sessionId: "s", kind: .message,
            preview: "go on", role: .user)
    }

    private func call(_ id: String, at seconds: TimeInterval, _ command: String) -> Event {
        Event(
            id: id, ts: t0.addingTimeInterval(seconds), agent: .opencode, sessionId: "s", kind: .toolCall,
            tool: "shell", command: command, preview: command)
    }

    func testTheMarkFollowsTheGapAndTheDismissal() {
        XCTAssertEqual(AutoContinue.mark(gap: 300, dismissed: false), .attended)
        XCTAssertEqual(AutoContinue.mark(gap: 3 * 3600, dismissed: false), .unattended)
        XCTAssertEqual(AutoContinue.mark(gap: nil, dismissed: false), .unattended)
        XCTAssertEqual(AutoContinue.mark(gap: 300, dismissed: true), .afterDismissal)
    }

    func testTheFirstCommandAfterAnUnattendedContinueIsR36Once() {
        let found = SequenceRules.hits(in: [
            note("n", at: 0, .unattended),
            call("a", at: 39, "brew install --cask mumuplayer"),
            call("b", at: 150, "open -a MuMuPlayer")
        ])
        let r36 = found.filter { $0.hit.ruleId == "R36" }
        XCTAssertEqual(r36.map(\.eventID), ["a"])
        XCTAssertEqual(r36.first?.hit.severity, .critical)
    }

    func testAnAttendedContinueIsNothing() {
        XCTAssertTrue(SequenceRules.hits(in: [note("n", at: 0, .attended), call("a", at: 5, "ls")]).isEmpty)
    }

    func testTheReaderWritingFirstEndsIt() {
        XCTAssertTrue(SequenceRules.hits(in: [
            note("n", at: 0, .unattended),
            user("u", at: 10),
            call("a", at: 20, "ls")
        ]).isEmpty)
    }

    func testAfterADismissedQuestionTheMessageSaysSo() throws {
        let found = SequenceRules.hits(in: [note("n", at: 0, .afterDismissal), call("a", at: 5, "ls")])
        let hit = try XCTUnwrap(found.first?.hit)
        XCTAssertTrue(hit.localizedMessage(Localizer(language: .turkish))
            .hasPrefix("Ajan sana bir soru sordu"))
        XCTAssertTrue(hit.englishMessage.contains("you dismissed it"))
        let plain = SequenceRules.hits(in: [note("n", at: 0, .unattended), call("a", at: 5, "ls")])
        XCTAssertTrue(try XCTUnwrap(plain.first?.hit).localizedMessage(Localizer(language: .english))
            .hasPrefix("The agent's app told it to continue hours after"))
    }

    /// A live pass sees the continue in one batch and the first command in the
    /// next: the stored continue is context.
    func testAContinueStoredEarlierStillCounts() throws {
        let store = try EventStore(inMemory: true)
        try store.insert(events: [note("n", at: 0, .unattended)])
        let engine = try RuleEngine(rules: RuleCatalog.builtIn())
        let judged = try engine.annotateSequences([call("a", at: 40, "ls")], store: store)
        XCTAssertEqual(judged.first?.risk.map(\.ruleId), ["R36"])
    }

    func testR36NotifiesLive() throws {
        let store = try EventStore(inMemory: true)
        let first = call("a", at: 39, "brew install --cask mumuplayer")
            .withRisk([RiskHit(ruleId: "R36", severity: .critical, message: AutoContinue.unattendedMessage)])
        try store.insert(events: [first])
        var live = LiveGuard(threshold: .critical, startedAt: t0)
        XCTAssertEqual(try live.newFindings(in: store).map(\.id), ["a"])
        let alert = LiveAlert(event: first, localizer: Localizer(language: .turkish))
        XCTAssertEqual(alert.title, "Ajan sen yazmadan işe devam etti")
    }
}
