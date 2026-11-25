// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

@testable import TrailwardenCore
import XCTest

/// Deny entries in the shapes Claude Code and Gemini CLI document for their settings.
final class DenyPatternTests: XCTestCase {
    private let cwd = "/Users/demo/app"

    private func claude(_ entry: String) throws -> DenyPattern {
        try XCTUnwrap(DenyPattern(entry, agent: .claudeCode, cwd: cwd, root: cwd, home: "/Users/demo"))
    }

    func testClaudeBashPrefix() throws {
        let pattern = try claude("Bash(rm -rf:*)")
        XCTAssertTrue(pattern.matches(tool: "Bash", target: "rm -rf ./x"))
        XCTAssertFalse(pattern.matches(tool: "Bash", target: "rm ./x"))
        XCTAssertTrue(pattern.matches(tool: "Bash", target: "cd build && rm  -rf out"))
        XCTAssertFalse(pattern.matches(tool: "Bash", target: "echo rm -rf"))
        XCTAssertFalse(pattern.matches(tool: "Bash", target: "rm -rfx ./x"))
    }

    func testClaudeBashExact() throws {
        let pattern = try claude("Bash(git push)")
        XCTAssertTrue(pattern.matches(tool: "Bash", target: "git push"))
        XCTAssertFalse(pattern.matches(tool: "Bash", target: "git push --force"))
    }

    func testClaudeReadGlob() throws {
        let env = try claude("Read(./.env)")
        XCTAssertTrue(env.matches(tool: "Read", target: "/Users/demo/app/.env"))
        XCTAssertTrue(env.matches(tool: "Read", target: ".env"))
        XCTAssertFalse(env.matches(tool: "Read", target: "/Users/demo/app/.env.example"))
        XCTAssertFalse(env.matches(tool: "Read", target: "/Users/demo/other/.env"))
        XCTAssertFalse(env.matches(tool: "Bash", target: "/Users/demo/app/.env"))

        let secrets = try claude("Read(./secrets/**)")
        XCTAssertTrue(secrets.matches(tool: "Read", target: "/Users/demo/app/secrets/a/b.txt"))
        XCTAssertTrue(try claude("Read(~/.ssh/**)").matches(tool: "Read", target: "/Users/demo/.ssh/id_x"))
        XCTAssertTrue(try claude("Read(//etc/hosts)").matches(tool: "Read", target: "/etc/hosts"))
    }

    func testEditAndWriteEntriesStaySeparate() throws {
        let edit = try claude("Edit(./dist/**)")
        XCTAssertTrue(edit.matches(tool: "Edit", target: "/Users/demo/app/dist/a.js"))
        XCTAssertTrue(edit.matches(tool: "MultiEdit", target: "/Users/demo/app/dist/a.js"))
        XCTAssertFalse(edit.matches(tool: "Write", target: "/Users/demo/app/dist/a.js"))
        let write = try claude("Write(./dist/**)")
        XCTAssertTrue(write.matches(tool: "Write", target: "/Users/demo/app/dist/a.js"))
        XCTAssertFalse(write.matches(tool: "Edit", target: "/Users/demo/app/dist/a.js"))
    }

    func testRulesGuessNothing() throws {
        // `/x` is under the project folder in Claude's notation, never an absolute path.
        let rooted = try claude("Read(/etc/hosts)")
        XCTAssertFalse(rooted.matches(tool: "Read", target: "/etc/hosts"))
        XCTAssertTrue(rooted.matches(tool: "Read", target: "/Users/demo/app/etc/hosts"))
        // A folder entry without a glob matches the folder, not what is inside.
        let folder = try claude("Read(./secrets)")
        XCTAssertFalse(folder.matches(tool: "Read", target: "/Users/demo/app/secrets/a.txt"))
        // No folder to resolve a relative entry against: no match.
        let loose = try XCTUnwrap(DenyPattern("Read(./.env)", agent: .claudeCode))
        XCTAssertFalse(loose.matches(tool: "Read", target: "/Users/demo/app/.env"))
    }

    func testRootedEntryNeedsTheSettingsProjectFolder() throws {
        // A user-level file has no project folder: `/x` there says nothing Trailwarden can judge.
        XCTAssertNil(DenyPattern("Read(/etc/**)", agent: .claudeCode, cwd: cwd, home: "/Users/demo"))
        // A project-level file's `/x` is under that project's folder, not the session's.
        let project = try XCTUnwrap(DenyPattern(
            "Read(/etc/**)", agent: .claudeCode, cwd: "/Users/demo/app/sub", root: cwd, home: "/Users/demo"))
        XCTAssertTrue(project.matches(tool: "Read", target: "/Users/demo/app/etc/config"))
        XCTAssertFalse(project.matches(tool: "Read", target: "/Users/demo/app/sub/etc/config"))
        XCTAssertFalse(project.matches(tool: "Read", target: "/etc/config"))
        // Other spellings do not depend on the folder of the settings file.
        XCTAssertNotNil(DenyPattern("Read(//etc/hosts)", agent: .claudeCode, home: "/Users/demo"))
        XCTAssertNotNil(DenyPattern("Read(~/.ssh/**)", agent: .claudeCode, home: "/Users/demo"))
    }

    func testQuotesAndHeredocsAreNotCommands() throws {
        let push = try claude("Bash(git push:*)")
        XCTAssertFalse(push.matches(
            tool: "Bash", target: "git commit -F - <<'EOF'\nmsg\ngit push is next\nEOF"))
        XCTAssertFalse(try claude("Bash(rm -rf:*)").matches(
            tool: "Bash",
            target: "echo \"done; rm -rf build\""))
        XCTAssertTrue(push.matches(tool: "Bash", target: "git add . && git push origin main"))
    }

    func testBareToolName() throws {
        XCTAssertTrue(try claude("WebFetch").matches(tool: "WebFetch", target: ""))
        XCTAssertFalse(try claude("WebFetch").matches(tool: "Bash", target: "curl x"))
        XCTAssertTrue(try claude("Bash").matches(tool: "run_shell_command", target: "ls"))
        let gemini = try XCTUnwrap(DenyPattern("web_fetch", agent: .gemini))
        XCTAssertTrue(gemini.matches(tool: "web_fetch", target: ""))
        // Gemini's names are exact: a shell entry is not a glob entry.
        let glob = try XCTUnwrap(DenyPattern("glob", agent: .gemini))
        XCTAssertFalse(glob.matches(tool: "run_shell_command", target: "ls"))
        let shell = try XCTUnwrap(DenyPattern("run_shell_command", agent: .gemini))
        XCTAssertFalse(shell.matches(tool: "glob", target: "*.swift"))
        XCTAssertFalse(shell.matches(tool: "list_directory", target: "/Users/demo"))
    }

    func testGeminiShellPrefix() throws {
        let pattern = try XCTUnwrap(DenyPattern("run_shell_command(rm)", agent: .gemini))
        XCTAssertTrue(pattern.matches(tool: "run_shell_command", target: "rm -rf x"))
        XCTAssertTrue(pattern.matches(tool: "run_shell_command", target: "rm x"))
        XCTAssertFalse(pattern.matches(tool: "run_shell_command", target: "rmdir x"))
        XCTAssertFalse(pattern.matches(tool: "glob", target: "rm x"))
    }

    func testNothingToJudge() {
        XCTAssertNil(DenyPattern("Bash(rm:*)", agent: .codex))
        XCTAssertNil(DenyPattern("", agent: .claudeCode))
        XCTAssertNil(DenyPattern("WebFetch(domain:example.test)", agent: .claudeCode))
        XCTAssertNil(DenyPattern("Bash(curl [redacted:token]:*)", agent: .claudeCode))
    }

    func testBracketsAreLiteral() throws {
        let pattern = try claude("Read(./a[bc].txt)")
        XCTAssertFalse(pattern.matches(tool: "Read", target: "/Users/demo/app/ab.txt"))
        XCTAssertTrue(pattern.matches(tool: "Read", target: "/Users/demo/app/a[bc].txt"))
    }

    func testWildcardCommand() throws {
        let pattern = try claude("Bash(npm run *:prod)")
        XCTAssertTrue(pattern.matches(tool: "Bash", target: "npm run build:prod"))
        XCTAssertFalse(pattern.matches(tool: "Bash", target: "npm run build:dev"))
    }
}
