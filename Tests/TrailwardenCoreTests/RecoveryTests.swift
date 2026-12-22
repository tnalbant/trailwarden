// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

@testable import TrailwardenCore
import XCTest

final class RecoveryTests: XCTestCase {
    /// The catalogue plus the checks that live outside it.
    private func allRuleIDs() throws -> [String] {
        try RuleCatalog.builtIn().map(\.id) + ["R29", "R30"] + SequenceRules.ids
    }

    private func event(
        risk: [String],
        command: String? = nil,
        paths: [String] = [],
        cwd: String? = nil) -> Event
    {
        Event(
            id: "event-1",
            ts: Date(timeIntervalSince1970: 1_700_000_000),
            agent: .claudeCode,
            sessionId: "session-1",
            kind: .toolCall,
            cwd: cwd,
            tool: "Bash",
            command: command,
            paths: paths,
            risk: risk.map { RiskHit(ruleId: $0, severity: .warn, message: "m") })
    }

    func testEveryRuleHasRecoveryInEveryLanguage() throws {
        let ids = try allRuleIDs()
        XCTAssertTrue(ids.contains("R1") && ids.contains("R28") && ids.contains("R30") && ids.contains("R33"))
        for id in ids {
            XCTAssertNotNil(RuleRecovery.table[id], "\(id) is missing from the recovery table")
            for language in AppLanguage.translated {
                let steps = RuleRecovery.steps(forRule: id, language: language)
                XCTAssertFalse(steps.isEmpty, "\(id)/\(language.rawValue) has no steps")
                for step in steps {
                    XCTAssertFalse(
                        step.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                        "\(id)/\(language.rawValue) has a blank step")
                }
            }
        }
        for language in AppLanguage.translated {
            let words = RuleRecovery.sentences(language)
            for step in RecoveryStepID.allCases {
                XCTAssertNotNil(words[step], "\(language.rawValue) misses \(step.rawValue)")
            }
        }
    }

    func testCommandsAreLanguageIndependent() throws {
        for id in try allRuleIDs() {
            let reference = RuleRecovery.steps(forRule: id, language: .english).map(\.command)
            for language in AppLanguage.translated {
                XCTAssertEqual(RuleRecovery.steps(forRule: id, language: language).map(\.command), reference)
            }
        }
    }

    func testFamiliesCarryTheirCommands() {
        let git = RuleRecovery.steps(forRule: "R10", language: .english).compactMap(\.command)
        XCTAssertTrue(git.contains("cd <cwd> && git reflog") && git.contains("cd <cwd> && git status"))
        XCTAssertTrue(RuleRecovery.steps(forRule: "R1", language: .english)
            .contains { $0.command == "tmutil listlocalsnapshots /" })
        XCTAssertTrue(RuleRecovery.steps(forRule: "R13", language: .english)
            .contains { $0.command == "launchctl bootout gui/$(id -u) <plist>" })
        XCTAssertTrue(RuleRecovery.steps(forRule: "R10", language: .english)
            .contains { $0.command == "cd <cwd> && git restore -- <path>" })
        XCTAssertFalse(RuleRecovery.steps(forRule: "R9", language: .english)
            .contains { $0.command?.contains("git restore") == true })
    }

    func testSecretStepsAreTextOnly() {
        for id in ["R4", "R12", "R27", "R29"] {
            let steps = RuleRecovery.steps(forRule: id, language: .english)
            XCTAssertTrue(steps.contains { $0.text.lowercased().contains("key or password") })
            XCTAssertTrue(steps.allSatisfy { $0.command == nil || !$0.command!.contains("security ") })
        }
        XCTAssertTrue(RuleRecovery.steps(forRule: "R29", language: .english).allSatisfy { $0.command == nil })
    }

    func testProtectionRuleSendsYouToTheDenyList() {
        let steps = RuleRecovery.steps(forRule: "R30", language: .english)
        XCTAssertTrue(steps[0].text.contains("deny list"))
        XCTAssertTrue(steps.contains { $0.command == "cd <cwd> && git status" })
    }

    func testPlaceholdersAreFilled() {
        let step = RecoveryStep(text: "t", command: "git restore <path>")
        let inside = event(
            risk: ["R9"],
            paths: ["/Users/demo/dev/app/src/a.swift"],
            cwd: "/Users/demo/dev/app")
        XCTAssertEqual(step.filled(for: inside).command, "git restore src/a.swift")

        let outside = event(risk: ["R9"], paths: ["/Users/demo/notes.txt"], cwd: "/tmp/other")
        XCTAssertTrue(step.filled(for: outside).command?.hasPrefix("git restore ") == true)

        let plist = event(
            risk: ["R13"],
            command: "cp a.plist /Users/demo/Library/LaunchAgents/test.example.plist",
            cwd: "/Users/demo/dev/app")
        let boot = RecoveryStep(text: "t", command: "launchctl bootout gui/$(id -u) <plist>")
        XCTAssertTrue(boot.filled(for: plist).command?
            .hasSuffix("/Library/LaunchAgents/test.example.plist") == true)

        let cwdStep = RecoveryStep(text: "t", command: "cd <cwd>")
        XCTAssertEqual(cwdStep.filled(for: inside).command, "cd ~/dev/app")
    }

    func testUnfillablePlaceholdersStayAndSpacesAreQuoted() {
        let step = RecoveryStep(text: "t", command: "git restore <path>")
        XCTAssertEqual(step.filled(for: event(risk: ["R9"])).command, "git restore <path>")
        let spaced = event(
            risk: ["R9"],
            paths: ["/Users/demo/dev/app/my file.txt"],
            cwd: "/Users/demo/dev/app")
        XCTAssertEqual(step.filled(for: spaced).command, "git restore 'my file.txt'")
        let plain = RecoveryStep(text: "t", command: nil)
        XCTAssertEqual(plain.filled(for: spaced), plain)
    }

    func testAStartupFileNamedInACommandFillsTheStep() {
        let localizer = Localizer(language: .english)
        for (command, expected) in [
            ("echo 'export PATH=$PATH:~/bin' >> ~/.zshrc", "less ~/.zshrc"),
            ("sed -i '' 's/a/b/' $HOME/.zshenv", "less ~/.zshenv"),
            ("cat ~/.zshrc", "less <path>")
        ] {
            let steps = RuleRecovery.steps(
                for: event(risk: ["R14"], command: command, cwd: "/Users/demo/dev/app"),
                localizer: localizer)
            XCTAssertTrue(steps.contains { $0.command == expected }, command)
        }
    }

    func testEventStepsAreMergedOnce() {
        let both = event(risk: ["R9", "R10"], paths: ["a.txt"], cwd: "/Users/demo/dev/app")
        let steps = RuleRecovery.steps(for: both, localizer: Localizer(language: .english))
        XCTAssertEqual(Set(steps.map(\.text)).count, steps.count)
        XCTAssertTrue(steps.contains { $0.command == "cd ~/dev/app && git restore -- a.txt" })
    }

    func testGitCommandsFailClosedWithoutAProject() {
        let steps = RuleRecovery.steps(
            for: event(risk: ["R10"], paths: ["a.txt"]),
            localizer: Localizer(language: .english))
        XCTAssertTrue(steps.compactMap(\.command).contains("cd <cwd> && git status"))
    }

    func testDaemonsGetTheirOwnStep() {
        let localizer = Localizer(language: .english)
        let daemon = event(risk: ["R13"], paths: ["/Library/LaunchDaemons/test.example.plist"])
        let commands = RuleRecovery.steps(for: daemon, localizer: localizer).compactMap(\.command)
        XCTAssertTrue(commands
            .contains("sudo launchctl bootout system /Library/LaunchDaemons/test.example.plist"))
        XCTAssertFalse(commands.contains { $0.contains("gui/") })
        let agent = event(risk: ["R13"], paths: ["/Users/demo/Library/LaunchAgents/test.example.plist"])
        let agentCommands = RuleRecovery.steps(for: agent, localizer: localizer).compactMap(\.command)
        XCTAssertTrue(agentCommands.contains { $0.hasPrefix("launchctl bootout gui/") })
        XCTAssertFalse(agentCommands.contains { $0.contains("sudo") })
    }

    func testUITabNameFollowsTheInterface() {
        for language in AppLanguage.translated {
            let tab = Localizer(language: language).text(.insightsTab)
            let text = RuleRecovery.steps(forRule: "R30", language: language)[0].text
            XCTAssertTrue(text.contains(tab), "\(language.rawValue) names the wrong tab")
            XCTAssertFalse(text.contains("{insights}"))
        }
    }

    func testNothingIsExecuted() throws {
        let directory = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/TrailwardenCore/Localization")
        let files = try FileManager.default.contentsOfDirectory(atPath: directory.path)
            .filter { $0.hasPrefix("RuleRecovery") && $0.hasSuffix(".swift") }
        XCTAssertGreaterThanOrEqual(files.count, 7)
        let forbidden = ["Process", "NSTask", "posix_spawn", "system(", "NSAppleScript"]
        for file in files {
            let source = try String(contentsOf: directory.appendingPathComponent(file), encoding: .utf8)
            for word in forbidden {
                XCTAssertFalse(source.contains(word), "\(file) contains \(word)")
            }
        }
    }
}
