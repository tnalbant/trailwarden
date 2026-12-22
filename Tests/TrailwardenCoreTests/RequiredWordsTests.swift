// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

@testable import TrailwardenCore
import XCTest

/// The engine skips a rule whose words are not in the command. These tests hold
/// it to never skipping one that would have matched.
final class RequiredWordsTests: XCTestCase {
    func testWordsAMatchMustContain() {
        XCTAssertEqual(RequiredWords.of(#"\bgit\s+push\b"#), .all([.word("git"), .word("push")]))
        XCTAssertEqual(
            RequiredWords.of("(?:curl|wget) -O"),
            .all([.any([.word("curl"), .word("wget")]), .word(" -o")]))
        XCTAssertEqual(RequiredWords.of(#"\.claude/projects"#), .word(".claude/projects"))
        XCTAssertEqual(RequiredWords.of("(?-i:TRUNCATE) x+y"), .all([.word("truncate"), .word(" x")]))
        XCTAssertEqual(RequiredWords.of("(?<name>abc)"), .word("abc"))
    }

    func testOptionalAndNegativePartsPromiseNothing() {
        XCTAssertNil(RequiredWords.of("(?:sudo )?"))
        XCTAssertNil(RequiredWords.of("(?:sudo )*"))
        XCTAssertNil(RequiredWords.of("(?:sudo ){0,3}"))
        XCTAssertNil(RequiredWords.of("curl|[a-z]+"))
        XCTAssertEqual(RequiredWords.of("(?!main)push"), .word("push"))
        XCTAssertEqual(RequiredWords.of("(?<=main)push"), .word("push"))
        XCTAssertEqual(RequiredWords.of("pushy?"), .word("push"))
        XCTAssertEqual(RequiredWords.of("(?:rm ){2}x"), .word("rm "))
    }

    func testSyntaxItDoesNotKnowIsNeverSkipped() {
        for pattern in [#"\x72m -rf"#, #"\Qrm\E"#, #"\p{L}rm"#, "(?x) r m", "(?#rm)x", "rm{", "[]rm]",
                        "rm)"]
        {
            XCTAssertNil(RequiredWords.of(pattern), pattern)
        }
    }

    func testGlobWordsNeverSpanASlashOrTheHomeFolder() {
        XCTAssertEqual(RequiredWords.ofGlob("**/.config/gh/**"), .all([.word(".config"), .word("gh")]))
        XCTAssertEqual(RequiredWords.ofGlob("~/.zshrc"), .word(".zshrc"))
        XCTAssertNil(RequiredWords.ofGlob("**/*"))
    }

    func testScannerFindsOverlappingWords() throws {
        let words = ["id_rsa", "rsa", "sh", ".ssh", "ssh", "push", "he"]
        let scanner = LiteralScanner(words)
        let found = try XCTUnwrap(scanner.scan(["cat ~/.SSH/id_rsa", "x"]))
        XCTAssertEqual(
            words.indices.filter { found.contains($0) }.map { words[$0] },
            ["id_rsa", "rsa", "sh", ".ssh", "ssh"])
        let none = try XCTUnwrap(scanner.scan(["pus", "h i", ""]))
        XCTAssertFalse(words.indices.contains { none.contains($0) })
        XCTAssertNotNil(LiteralScanner([]).scan(["rm"]))
    }

    func testScannerHandlesMoreThanSixtyFourWords() throws {
        let words = (0 ..< 200).map { "word\($0)." }
        let found = try XCTUnwrap(LiteralScanner(words).scan(["a word3. and word77. and word199."]))
        XCTAssertEqual(words.indices.filter { found.contains($0) }, [3, 77, 199])
    }

    /// ICU matches the Kelvin sign and the long s against `k` and `s` when case
    /// does not matter, so a text with one of them is never ruled out.
    func testCharactersThatFoldIntoASCIIAreNotRuledOut() throws {
        let scanner = LiteralScanner(["task"])
        XCTAssertNil(scanner.scan(["tas\u{212A}"]))
        XCTAssertNil(scanner.scan(["ta\u{17F}k"]))
        XCTAssertNotNil(scanner.scan(["görev çalıştı"]))
        let rule = Rule(
            id: "X1", title: "t", severity: .warn, match: RuleMatch(tool: "Bash", commandRegex: "task"),
            message: "m")
        XCTAssertEqual(try RuleEngine(rules: [rule]).evaluateCommand("tas\u{212A}").count, 1)
    }

    /// Every command the rule tests know, judged with and without the shortcut.
    func testSkippingChangesNoAnswer() throws {
        let rules = try RuleCatalog.builtIn()
        let quick = try RuleEngine(rules: rules)
        let thorough = try RuleEngine(rules: rules, skipsHopelessRules: false)
        let corpus = try RuleCorpus.load()
        let examples = rules.compactMap(\.examples).flatMap { $0.matches + $0.ignores }
        let commands = corpus.benignBash + corpus.risky.map(\.command) + examples + [
            "cd ~/.config && cd gh && cat hosts.yml",
            "cd ~ && cd .ssh && cat k",
            "cat <<EOF > /tmp/x\nrm -rf ~\nEOF",
            "CAT ~/.SSH/ID_RSA; GIT PUSH --FORCE ORIGIN MAIN"
        ]
        for command in commands {
            for tool in ["Bash", "exec"] {
                XCTAssertEqual(
                    quick.evaluateCommand(command, tool: tool), thorough.evaluateCommand(command, tool: tool),
                    command)
            }
        }
        for file in corpus.benignFiles + [
            ("Read", "/Users/demo/.ssh/id_rsa"),
            ("Edit", "/Users/demo/.zshrc")
        ] {
            let event = Event(
                id: "e", ts: Date(timeIntervalSince1970: 1), agent: .claudeCode, sessionId: "s",
                kind: .toolCall,
                tool: file.0, paths: [file.1], risk: [], rawJSON: nil)
            XCTAssertEqual(quick.hits(for: event), thorough.hits(for: event), file.1)
        }
    }

    func testManyEventsAreJudgedInOrder() throws {
        let engine = try RuleEngine.builtIn()
        let events = (0 ..< 2000).map { index in
            Event(
                id: "e\(index)", ts: Date(timeIntervalSince1970: Double(index)), agent: .claudeCode,
                sessionId: "s", kind: .toolCall, tool: "Bash",
                command: index % 7 == 0 ? "sudo step \(index)" : "ls \(index)", risk: [], rawJSON: nil)
        }
        let steps = Steps()
        let hits = engine.hits(forEach: events) { steps.add($0) }
        XCTAssertEqual(hits, events.map { engine.hits(for: $0) })
        XCTAssertEqual(steps.values.last, 2000)
        XCTAssertEqual(steps.values, steps.values.sorted())
        XCTAssertEqual(engine.annotate(events).filter { !$0.risk.isEmpty }.count, 286)
    }

    private final class Steps: @unchecked Sendable {
        private(set) var values: [Int] = []
        func add(_ value: Int) {
            values.append(value)
        }
    }
}
