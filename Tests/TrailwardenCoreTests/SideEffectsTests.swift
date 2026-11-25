// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

@testable import TrailwardenCore
import XCTest

final class SideEffectsTests: XCTestCase {
    private let home = "/Users/demo"
    private let repo = "/Users/demo/dev/aurora"

    private func bash(_ command: String, cwd: String? = "/Users/demo/dev/aurora", id: String = "e") -> Event {
        Event(
            id: id, ts: Date(timeIntervalSince1970: 1_800_000_000), agent: .claudeCode, sessionId: "s",
            kind: .toolCall, cwd: cwd, tool: "Bash", command: command)
    }

    private func write(_ path: String, tool: String = "Write") -> Event {
        Event(
            id: "w", ts: Date(timeIntervalSince1970: 1_800_000_000), agent: .claudeCode, sessionId: "s",
            kind: .toolCall, cwd: repo, tool: tool, paths: [path], preview: path)
    }

    private func kinds(_ event: Event) -> [SideEffectKind] {
        SideEffects.classify(event, home: URL(fileURLWithPath: home)).map(\.kind)
    }

    func testPatchedPathsAlwaysCountAsWritesEvenWhenEveryCommandReads() {
        let event = Event(
            id: "p", ts: Date(timeIntervalSince1970: 1_800_000_000), agent: .codex, sessionId: "s",
            kind: .toolCall, cwd: repo, tool: "exec", command: "cat x", paths: ["/Users/demo/.zshrc"])
        XCTAssertEqual(kinds(event), [.shellStartup])
    }

    func testLaunchItem() {
        XCTAssertEqual(kinds(write("/Users/demo/Library/LaunchAgents/x.plist")), [.launchItem])
        XCTAssertEqual(kinds(bash("launchctl load -w ~/Library/LaunchAgents/x.plist")), [.launchItem])
        XCTAssertEqual(kinds(write("/Library/LaunchDaemons/x.plist")), [.launchItem])
        XCTAssertEqual(kinds(write(repo + "/Library/LaunchAgents/x.plist")), [])
        XCTAssertEqual(kinds(bash("launchctl list")), [])
    }

    func testCron() {
        XCTAssertEqual(kinds(bash("crontab -l | crontab -")), [.cron])
        XCTAssertEqual(kinds(bash("echo crontab")), [])
    }

    func testShellStartup() {
        XCTAssertEqual(kinds(write("/Users/demo/.zshrc", tool: "Edit")), [.shellStartup])
        XCTAssertEqual(kinds(bash("echo 'export A=1' >> ~/.zprofile")), [.shellStartup])
        XCTAssertEqual(kinds(write("/Users/demo/.config/fish/config.fish")), [.shellStartup])
        XCTAssertEqual(kinds(write(repo + "/.zshrc")), [])
        XCTAssertEqual(kinds(bash("cat ~/.zshrc")), [])
    }

    func testFdDuplicationDoesNotMakeAReadAWrite() {
        XCTAssertEqual(kinds(bash("cat ~/.zshrc 2>&1")), [])
        XCTAssertEqual(kinds(bash("ls ~/Library/LaunchAgents 2>&1")), [])
        XCTAssertEqual(kinds(bash("grep x ~/.zshrc 2>&1 | head")), [])
    }

    func testRedirectsToNullAndQuotedArrowsAreNotWrites() {
        XCTAssertEqual(kinds(bash("cat ~/.zshrc 2>/dev/null")), [])
        XCTAssertEqual(kinds(bash("ls ~/Library/LaunchAgents >/dev/null 2>&1")), [])
        XCTAssertEqual(kinds(bash("grep x ~/.zshrc 2> /dev/null")), [])
        XCTAssertEqual(kinds(bash("grep \"a>b\" ~/.zshrc")), [])
        XCTAssertEqual(kinds(bash("cat a 2>~/.zshrc")), [.shellStartup])
    }

    func testReadVerbWithOutputRedirectIsAWrite() {
        XCTAssertEqual(kinds(bash("cat a >> ~/.zprofile")), [.shellStartup])
        XCTAssertEqual(kinds(bash("tail x > ~/.bashrc")), [.shellStartup])
        XCTAssertEqual(kinds(bash("cat <<EOF >> ~/.zshrc\nexport A=1\nEOF")), [.shellStartup])
        XCTAssertEqual(kinds(bash("cat a &> ~/.zshrc")), [.shellStartup])
    }

    func testSecretsFolder() {
        XCTAssertEqual(kinds(bash("cat ~/.ssh/config")), [.secretsFolder])
        XCTAssertEqual(kinds(write("/Users/demo/.aws/credentials")), [.secretsFolder])
        XCTAssertEqual(kinds(bash("ls $HOME/.gnupg/")), [.secretsFolder])
        XCTAssertEqual(kinds(write("/Users/demo/.kube/config")), [.secretsFolder])
        XCTAssertEqual(kinds(write(repo + "/.ssh/known_hosts")), [])
    }

    func testAgentSettings() {
        XCTAssertEqual(kinds(write("/Users/demo/.claude/settings.json", tool: "Edit")), [.agentSettings])
        XCTAssertEqual(kinds(write("/Users/demo/.codex/config.toml")), [.agentSettings])
        XCTAssertEqual(kinds(write(repo + "/.claude/settings.json")), [])
    }

    func testGlobalInstall() {
        for command in [
            "npm i -g typescript", "npm install -g typescript", "pnpm add -g tsx",
            "yarn global add tsx", "pip install --user rich", "pipx install httpie",
            "brew install jq", "gem install bundler", "cargo install ripgrep"
        ] {
            XCTAssertEqual(kinds(bash(command)), [.globalInstall], command)
        }
        XCTAssertEqual(kinds(bash("npm install typescript")), [])
        XCTAssertEqual(kinds(bash("pip install rich")), [])
    }

    func testDeleteOutside() {
        XCTAssertEqual(kinds(bash("rm -rf /Users/demo/Downloads/old")), [.deleteOutside])
        XCTAssertEqual(kinds(bash("rm -rf ../other")), [.deleteOutside])
        XCTAssertEqual(kinds(bash("rm -rf build dist ./tmp")), [])
        XCTAssertEqual(kinds(bash("rm -rf " + repo + "/build")), [])
        XCTAssertEqual(kinds(write("/Users/demo/old.txt", tool: "delete_file")), [.deleteOutside])
        XCTAssertEqual(kinds(write(repo + "/old.txt", tool: "delete_file")), [])
    }

    func testNoCwdMeansNoDeleteOutside() {
        XCTAssertEqual(kinds(bash("rm -rf /Users/demo/Downloads/old", cwd: nil)), [])
    }

    func testWritesInsideTheProjectAreNotSideEffects() {
        XCTAssertEqual(kinds(write(repo + "/Sources/App.swift")), [])
        XCTAssertEqual(kinds(bash("echo hi > notes.txt")), [])
    }

    func testDisplayIsHomeShortened() {
        let effects = SideEffects.classify(write("/Users/demo/.zshrc"), home: URL(fileURLWithPath: home))
        XCTAssertEqual(effects.first?.display, "~/.zshrc")
        XCTAssertEqual(effects.first?.eventID, "w")
    }

    func testForSessionListsEffectsInOrder() throws {
        let store = try EventStore(inMemory: true)
        try store.insert(events: [
            bash("brew install jq", id: "a"),
            bash("echo hi", id: "b"),
            write("/Users/demo/.zshrc")
        ])
        let effects = try SideEffects.forSession("s", in: store, home: URL(fileURLWithPath: home))
        XCTAssertEqual(Set(effects.map(\.kind)), [.globalInstall, .shellStartup])
        XCTAssertEqual(effects.count, 2)
    }

    /// Writes are decided per command of a line: a read in one segment and a
    /// harmless write in another is not a write to the file that was read.
    func testWritesAreDecidedPerSegment() {
        XCTAssertEqual(kinds(bash("source ~/.zshrc && npm test")), [])
        XCTAssertEqual(kinds(bash(". ~/.zshrc; npm test")), [])
        XCTAssertEqual(kinds(bash("cat ~/.zshrc; npm i")), [])
        XCTAssertEqual(kinds(bash("jq . ~/.claude/settings.json")), [])
        XCTAssertEqual(kinds(bash("plutil -p ~/.codex/config.toml | sort | uniq")), [])
        XCTAssertEqual(kinds(bash("shasum ~/.zshrc; md5 ~/.zprofile; cmp ~/.zshrc ~/.bashrc")), [])
        XCTAssertEqual(kinds(bash("cut -d= -f1 ~/.zshrc")), [])
        XCTAssertEqual(kinds(bash("echo x >> ~/.zshrc && npm test")), [.shellStartup])
        XCTAssertEqual(kinds(bash("cat ~/.zshrc > ~/.bashrc")), [.shellStartup])
        XCTAssertEqual(kinds(bash("npm test && cp new.json ~/.claude/settings.json")), [.agentSettings])
    }

    func testEchoedPathsAndHeredocBodiesAreNotWrites() {
        XCTAssertEqual(kinds(bash("echo 'see ~/.zshrc' && npm test")), [])
        XCTAssertEqual(kinds(bash("cat <<EOF > notes.md\ncopy ~/.zshrc first\nEOF")), [])
        XCTAssertEqual(kinds(bash("cat <<'EOF' >> ~/.zshrc\nexport A=1\nEOF")), [.shellStartup])
    }

    func testDeletingTemporaryFilesIsNotOutside() {
        XCTAssertEqual(kinds(bash("rm -rf /tmp/build-123")), [])
        XCTAssertEqual(kinds(bash("rm -rf /private/tmp/build-123 /var/folders/xy/T/abc")), [])
        XCTAssertEqual(kinds(bash("rm /private/var/folders/xy/T/abc")), [])
        XCTAssertEqual(kinds(bash("rm -rf /tmpfiles/x")), [.deleteOutside], "only the folder itself")
        XCTAssertEqual(kinds(write("/tmp/scratch.txt", tool: "delete_file")), [])
    }

    /// One context per run: the home folder and the agent-settings paths are
    /// worked out once, not per event.
    func testSharedContextClassifiesTheSame() {
        let context = SideEffects.Context(home: URL(fileURLWithPath: home))
        let events = [
            write("/Users/demo/.claude/settings.json", tool: "Edit"), bash("brew install jq"),
            bash("echo x >> ~/.zshrc")
        ]
        for event in events {
            XCTAssertEqual(
                SideEffects.classify(event, context: context),
                SideEffects.classify(event, home: URL(fileURLWithPath: home)))
        }
        XCTAssertEqual(SideEffects.classify(events[0], context: context).map(\.kind), [.agentSettings])
    }
}
