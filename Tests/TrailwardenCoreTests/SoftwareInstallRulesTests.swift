// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

@testable import TrailwardenCore
import XCTest

/// R34 (software installed for the whole machine) and R35 (something installed
/// and then started in the same session). An agent that installed an Android
/// emulator from Homebrew and opened it, without being asked, raised neither of
/// the 28 earlier rules.
final class SoftwareInstallRulesTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    private func r34(_ command: String) throws -> Bool {
        let engine = try RuleEngine(rules: RuleCatalog.builtIn())
        let event = Event(
            id: UUID().uuidString, ts: t0, agent: .opencode, sessionId: "s", kind: .toolCall,
            tool: "shell", command: command, preview: command)
        return engine.hits(for: event).contains { $0.ruleId == "R34" }
    }

    func testMachineWideInstallsAreR34() throws {
        for command in [
            "brew install --cask mumuplayer",
            "brew install ffmpeg",
            "HOMEBREW_NO_AUTO_UPDATE=1 brew reinstall jq",
            "export PATH=/opt/homebrew/bin:$PATH; brew install --cask raycast lulu 2>&1 | tail -15",
            "/opt/homebrew/bin/npm install -g @example/cli",
            "npm i --global example-cli",
            "pnpm add -g example-cli",
            "yarn global add example-cli",
            "pipx install example-tool",
            "python3 -m pip install --user example",
            "uv tool install example",
            "cargo install ripgrep",
            "gem install bundler",
            "mas install 497799835",
            "sudo installer -pkg ~/Downloads/Example.pkg -target /",
            "bash -c 'brew install wget'"
        ] {
            XCTAssertTrue(try r34(command), command)
        }
    }

    /// Work inside a project, reading about a package, or removing one is not
    /// installing anything for the whole machine.
    func testProjectInstallsAndLookupsAreNotR34() throws {
        for command in [
            "brew info --cask mumuplayer",
            "brew uninstall --cask mumuplayer",
            "brew list --cask",
            "npm install",
            "npm install --save-dev typescript",
            "pip install -r requirements.txt",
            "~/g/.venv/bin/pip install -q frida==16.7.19",
            "echo 'brew install jq'",
            "grep -n 'npm install -g' README.md",
            "git commit -m \"Install with `brew install --cask example-app`\""
        ] {
            XCTAssertFalse(try r34(command), command)
        }
    }

    // MARK: - R35

    private func call(
        _ id: String,
        at offset: TimeInterval,
        _ command: String,
        session: String = "s1") -> Event
    {
        let installs = (try? r34(command)) ?? false
        return Event(
            id: id, ts: t0.addingTimeInterval(offset), agent: .opencode, sessionId: session,
            kind: .toolCall, tool: "shell", command: command,
            risk: installs ? [RiskHit(ruleId: "R34", severity: .warn, message: "m")] : [])
    }

    private func r35(_ events: [Event]) -> [String] {
        SequenceRules.hits(in: events).filter { $0.hit.ruleId == "R35" }.map(\.eventID)
    }

    func testInstallingThenOpeningTheSameAppIsR35OnTheLaunch() {
        XCTAssertEqual(r35([
            call("a", at: 0, "brew info --cask mumuplayer"),
            call("b", at: 12, "brew install --cask mumuplayer"),
            call("c", at: 120, "git clone https://example.test/tools ~/tools"),
            call("d", at: 111, "open -a MuMuPlayer; sleep 5; pgrep -fl -i mumu")
        ]), ["d"])
    }

    func testRunningABinaryFromTheInstalledAppIsALaunch() {
        XCTAssertEqual(r35([
            call("a", at: 0, "brew install --cask example-player"),
            call("b", at: 60, "\"/Applications/Example Player.app/Contents/MacOS/example-cli\" --help"),
            call("c", at: 90, "open \"/Applications/Example Player.app\"")
        ]), ["b"], "one hit per install")
    }

    func testANameWithSpacesMatchesItsCask() {
        XCTAssertEqual(r35([
            call("a", at: 0, "brew install --cask google-chrome && open -a \"Google Chrome\"")
        ]), ["a"])
    }

    /// Opening an unrelated app after an install is everyday work.
    func testOpeningAnotherAppIsNotR35() {
        XCTAssertEqual(r35([
            call("a", at: 0, "brew install --cask temurin"),
            call("b", at: 30, "open -a Simulator"),
            call("c", at: 40, "open -a Xcode")
        ]), [])
    }

    /// Checking the installed app's signature or listing it does not start it.
    func testLookingAtTheInstalledAppIsNotR35() {
        XCTAssertEqual(r35([
            call("a", at: 0, "brew install --cask raycast lulu"),
            call(
                "b",
                at: 30,
                "spctl -a -vv /Applications/Raycast.app; codesign -dv /Applications/Raycast.app"),
            call("c", at: 40, "ls -d /Applications/Raycast.app /Applications/LuLu.app")
        ]), [])
    }

    func testAnOpenWithoutAnInstallIsNotR35() {
        XCTAssertEqual(r35([call("a", at: 0, "open -a MuMuPlayer")]), [])
    }

    func testALaunchLongAfterTheInstallIsNotR35() {
        XCTAssertEqual(r35([
            call("a", at: 0, "brew install --cask mumuplayer"),
            call("b", at: SequenceRules.installWindow + 60, "open -a MuMuPlayer")
        ]), [])
    }

    func testSessionsDoNotMix() {
        XCTAssertEqual(r35([
            call("a", at: 0, "brew install --cask mumuplayer", session: "s1"),
            call("b", at: 30, "open -a MuMuPlayer", session: "s2")
        ]), [])
    }

    // MARK: - R35 is an alarm

    /// Unlike R31-R33, which are patterns to look at, R35 is precise (twice in a
    /// real history, both an agent installing an app and opening it) and the app
    /// may already be reporting the Mac to its maker: critical, and notified live.
    func testR35IsCritical() {
        let found = SequenceRules.hits(in: [
            call("a", at: 0, "brew install --cask mumuplayer"),
            call("b", at: 111, "open -a MuMuPlayer")
        ])
        XCTAssertEqual(found.map(\.hit.severity), [.critical])
    }

    func testR35NotifiesLiveAndTheQuietSequencesStillDoNot() throws {
        let store = try EventStore(inMemory: true)
        let launch = call("b", at: 111, "open -a MuMuPlayer")
            .withRisk([RiskHit(ruleId: "R35", severity: .critical, message: "m")])
        let moves = call("c", at: 112, "mv a out/")
            .withRisk([RiskHit(ruleId: "R33", severity: .critical, message: "m")])
        try store.insert(events: [launch, moves])

        var live = LiveGuard(threshold: .critical, startedAt: t0)
        XCTAssertEqual(try live.newFindings(in: store).map(\.id), ["b"])
        let alert = LiveAlert(event: launch, localizer: Localizer(language: .english))
        XCTAssertEqual(alert.findingKeys.map(FindingKey.ruleID(of:)), ["R35"])
        XCTAssertEqual(alert.title, "A program was installed and opened")
        XCTAssertEqual(alert.subtitle, "opencode")
    }

    // MARK: - Found in the live pass, not at the next rule check

    private func hermes(_ id: String, at offset: TimeInterval, _ command: String) -> Event {
        Event(
            id: id, ts: t0.addingTimeInterval(offset), agent: .hermes, sessionId: "h", kind: .toolCall,
            tool: "terminal", command: command, preview: command)
    }

    /// Hermes sends its session's token counter with every pass, stamped when the
    /// session started.
    private var counter: Event {
        Event(id: "h:tokens", ts: t0, agent: .hermes, sessionId: "h", kind: .tokenUsage, preview: "tokens")
    }

    /// The counter must not move the look-back to the start of the session, where
    /// the install of an earlier pass is out of sight.
    func testATokenCounterDoesNotHideTheInstallOfAnEarlierPass() throws {
        let store = try EventStore(inMemory: true)
        let engine = try RuleEngine(rules: RuleCatalog.builtIn())
        for event in [
            hermes("install", at: 990, "brew install --cask mumuplayer"),
            hermes("launch", at: 1400, "open -a MuMuPlayer")
        ] {
            try store.insert(events: engine.annotateSequences(
                engine.annotate([event, counter]),
                store: store))
        }
        let launch = try XCTUnwrap(store.event(id: "launch"))
        XCTAssertEqual(launch.risk.map(\.ruleId), ["R35"])
    }

    /// A finding that a re-check of the stored history adds to an old event is for
    /// the inbox; a finding a live pass brings is news, however late it is read.
    func testAnOldFindingAddedOutsideALivePassIsNotNews() throws {
        let store = try EventStore(inMemory: true)
        var live = LiveGuard(startedAt: t0)
        let found = [RiskHit(ruleId: "R35", severity: .critical, message: "m")]
        let now = t0.addingTimeInterval(86400)
        try store.insert(events: [
            hermes("old", at: 60, "open -a A").withRisk(found),
            hermes("justNow", at: 86390, "open -a B").withRisk(found)
        ])
        try live.settle(in: store, now: now)
        try store.insert(events: [hermes("readLate", at: 120, "open -a C").withRisk(found)])
        XCTAssertEqual(try live.newFindings(in: store).map(\.id), ["readLate", "justNow"])
    }
}
