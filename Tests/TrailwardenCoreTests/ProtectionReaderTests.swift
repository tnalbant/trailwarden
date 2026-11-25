// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

@testable import TrailwardenCore
import XCTest

/// Synthetic settings files in the shapes Claude Code, Codex CLI and Gemini CLI
/// document for their user settings.
final class ProtectionReaderTests: XCTestCase {
    private var home: URL!

    override func setUpWithError() throws {
        home = FileManager.default.temporaryDirectory
            .appendingPathComponent("tw-protect-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: home)
    }

    /// Writes a settings file last modified before any refresh time these tests
    /// use: a file modified after Trailwarden last saw it is a new snapshot.
    @discardableResult
    private func write(_ relative: String, _ body: String) throws -> URL {
        let url = home.appendingPathComponent(relative)
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try body.write(to: url, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes(
            [.modificationDate: Date(timeIntervalSince1970: 1)], ofItemAtPath: url.path)
        return url
    }

    private let claudeJSON = """
    {
      "permissions": {
        "deny": ["Bash(rm -rf:*)", "Read(./.env)"],
        "allow": ["Bash(ls:*)"],
        "defaultMode": "acceptEdits"
      },
      "hooks": {
        "PreToolUse": [{"matcher": "Bash", "hooks": [{"type": "command", "command": "x"}]}, {"matcher": "Edit"}],
        "Stop": [{"hooks": []}]
      }
    }
    """

    func testReadsClaudeDenyAllowModeHooks() throws {
        let file = try write(".claude/settings.json", claudeJSON)
        let snap = try XCTUnwrap(ProtectionReader.read(file, agent: .claudeCode))
        XCTAssertEqual(snap.agent, .claudeCode)
        XCTAssertEqual(snap.deny, ["Bash(rm -rf:*)", "Read(./.env)"])
        XCTAssertEqual(snap.allow, ["Bash(ls:*)"])
        XCTAssertEqual(snap.mode, "acceptEdits")
        XCTAssertEqual(snap.hooks, ["PreToolUse": 2, "Stop": 1])
    }

    func testReadsCodexModes() throws {
        let both = try write(".codex/config.toml", """
        # comment
        model = "gpt-x"
        approval_policy = "on-request"
        sandbox_mode = "workspace-write"
        unknown_line_without_equals
        [profiles.fast]
        approval_policy = "never"
        """)
        let snap = try XCTUnwrap(ProtectionReader.read(both, agent: .codex))
        XCTAssertEqual(snap.mode, "on-request/workspace-write")
        XCTAssertTrue(snap.deny.isEmpty)

        let one = try write(".codex/other.toml", "sandbox_mode = \"read-only\"\n")
        XCTAssertEqual(ProtectionReader.read(one, agent: .codex)?.mode, "read-only")

        let none = try write(".codex/none.toml", "model = \"gpt-x\"\n")
        XCTAssertNil(ProtectionReader.read(none, agent: .codex)?.mode)
    }

    func testReadsGeminiExcludeTools() throws {
        let modern = try write(".gemini/settings.json", """
        {"tools": {"exclude": ["run_shell_command(rm)"], "core": ["read_file"]}}
        """)
        let snapNew = try XCTUnwrap(ProtectionReader.read(modern, agent: .gemini))
        XCTAssertEqual(snapNew.deny, ["run_shell_command(rm)"])
        XCTAssertEqual(snapNew.allow, ["read_file"])
        XCTAssertNil(snapNew.mode)

        let legacy = try write(".gemini/legacy.json", """
        {"excludeTools": ["run_shell_command(sudo)"], "coreTools": ["list_directory"]}
        """)
        let snapOld = try XCTUnwrap(ProtectionReader.read(legacy, agent: .gemini))
        XCTAssertEqual(snapOld.deny, ["run_shell_command(sudo)"])
        XCTAssertEqual(snapOld.allow, ["list_directory"])
    }

    func testValuesAreRedacted() throws {
        let secret = "ghp_" + String(repeating: "Q7w2", count: 9)
        let file = try write(".claude/settings.json", """
        {"permissions": {"allow": ["Bash(curl -H 'Authorization: token \(secret)' x)"]}}
        """)
        let snap = try XCTUnwrap(ProtectionReader.read(file, agent: .claudeCode))
        XCTAssertFalse(snap.allow.joined().contains(secret))
    }

    func testUnchangedSettingsWriteNoSnapshot() throws {
        try write(".claude/settings.json", claudeJSON)
        let store = try EventStore(inMemory: true)
        let t = Date(timeIntervalSince1970: 1000)
        XCTAssertEqual(try ProtectionReader.refresh(store: store, home: home, sessionCwds: [], now: t), 1)
        XCTAssertEqual(
            try ProtectionReader.refresh(store: store, home: home, sessionCwds: [], now: t + 60), 0)
        XCTAssertEqual(try store.snapshots(path: "~/.claude/settings.json").count, 1)
    }

    func testChangedSettingsWriteASecond() throws {
        try write(".claude/settings.json", claudeJSON)
        let store = try EventStore(inMemory: true)
        let t = Date(timeIntervalSince1970: 1000)
        _ = try ProtectionReader.refresh(store: store, home: home, sessionCwds: [], now: t)
        try write(".claude/settings.json", #"{"permissions": {"deny": ["Bash(rm -rf:*)"]}}"#)
        XCTAssertEqual(
            try ProtectionReader.refresh(store: store, home: home, sessionCwds: [], now: t + 60), 1)
        let rows = try store.snapshots(path: "~/.claude/settings.json")
        XCTAssertEqual(rows.count, 2)
        XCTAssertEqual(rows.last?.snapshot.deny, ["Bash(rm -rf:*)"])
    }

    func testMissingOrBrokenFilesAreSkipped() throws {
        try write(".claude/settings.json", "{ not json")
        try write(".gemini/settings.json", "[1, 2]")
        let store = try EventStore(inMemory: true)
        XCTAssertEqual(
            try ProtectionReader.refresh(store: store, home: home, sessionCwds: [], now: Date()),
            0)
        XCTAssertNil(ProtectionReader.read(home.appendingPathComponent("absent.json"), agent: .claudeCode))
    }

    func testSnapshotInEffectAt() throws {
        let store = try EventStore(inMemory: true)
        let t1 = Date(timeIntervalSince1970: 1000)
        let t2 = Date(timeIntervalSince1970: 2000)
        let path = "~/.claude/settings.json"
        try write(".claude/settings.json", claudeJSON)
        _ = try ProtectionReader.refresh(store: store, home: home, sessionCwds: [], now: t1)
        _ = try ProtectionReader.refresh(store: store, home: home, sessionCwds: [], now: t1 + 100)
        try write(".claude/settings.json", #"{"permissions": {"deny": ["X"]}}"#)
        _ = try ProtectionReader.refresh(store: store, home: home, sessionCwds: [], now: t2)
        _ = try ProtectionReader.refresh(store: store, home: home, sessionCwds: [], now: t2 + 100)

        XCTAssertNil(try store.snapshot(in: t1 - 1, path: path))
        XCTAssertEqual(try store.snapshot(in: t1 + 0.5, path: path)?.deny.count, 2)
        XCTAssertEqual(try store.snapshot(in: t1 + 100, path: path)?.deny.count, 2)
        // Between the last confirmation of the old file and the change: unknown.
        XCTAssertNil(try store.snapshot(in: t1 + 500, path: path))
        XCTAssertEqual(try store.snapshot(in: t2, path: path)?.deny, ["X"])
        XCTAssertEqual(try store.snapshot(in: t2 + 100, path: path)?.deny, ["X"])
        // After the last confirmation nothing is known.
        XCTAssertNil(try store.snapshot(in: t2 + 9999, path: path))
    }

    func testUnchangedRefreshExtendsConfirmation() throws {
        let store = try EventStore(inMemory: true)
        let path = "~/.claude/settings.json"
        try write(".claude/settings.json", claudeJSON)
        _ = try ProtectionReader.refresh(
            store: store, home: home, sessionCwds: [], now: Date(timeIntervalSince1970: 1000))
        XCTAssertNil(try store.snapshot(in: Date(timeIntervalSince1970: 1500), path: path))
        _ = try ProtectionReader.refresh(
            store: store, home: home, sessionCwds: [], now: Date(timeIntervalSince1970: 2000))
        XCTAssertNotNil(try store.snapshot(in: Date(timeIntervalSince1970: 1500), path: path))
        XCTAssertNil(try store.snapshot(in: Date(timeIntervalSince1970: 2001), path: path))
    }

    func testDeletedFileEndsTheSnapshot() throws {
        let store = try EventStore(inMemory: true)
        let path = "~/.claude/settings.json"
        let file = try write(".claude/settings.json", claudeJSON)
        _ = try ProtectionReader.refresh(
            store: store, home: home, sessionCwds: [], now: Date(timeIntervalSince1970: 1000))
        try FileManager.default.removeItem(at: file)
        XCTAssertEqual(try ProtectionReader.refresh(
            store: store, home: home, sessionCwds: [], now: Date(timeIntervalSince1970: 2000)), 1)
        XCTAssertTrue(try store.snapshot(in: Date(timeIntervalSince1970: 2500), path: path)?.deny
            .isEmpty ?? true)
        // Still missing: confirmed again, no new row.
        XCTAssertEqual(try ProtectionReader.refresh(
            store: store, home: home, sessionCwds: [], now: Date(timeIntervalSince1970: 3000)), 0)
        XCTAssertEqual(try store.snapshots(path: path).count, 2)
    }

    func testUnparsableFileEndsTheSnapshot() throws {
        let store = try EventStore(inMemory: true)
        let path = "~/.claude/settings.json"
        try write(".claude/settings.json", claudeJSON)
        _ = try ProtectionReader.refresh(
            store: store, home: home, sessionCwds: [], now: Date(timeIntervalSince1970: 1000))
        try write(".claude/settings.json", "{ broken")
        _ = try ProtectionReader.refresh(
            store: store, home: home, sessionCwds: [], now: Date(timeIntervalSince1970: 2000))
        _ = try ProtectionReader.refresh(
            store: store, home: home, sessionCwds: [], now: Date(timeIntervalSince1970: 3000))
        let later = try store.snapshot(in: Date(timeIntervalSince1970: 2100), path: path)
        XCTAssertEqual(later?.deny, [])
        XCTAssertEqual(later?.present, false)
    }

    func testAgentComesFromTheParentDirectory() throws {
        let store = try EventStore(inMemory: true)
        let cwd = home.appendingPathComponent(".codex/app").path
        try write(".codex/app/.claude/settings.json", claudeJSON)
        _ = try ProtectionReader.refresh(store: store, home: home, sessionCwds: [cwd], now: Date())
        let key = try XCTUnwrap(ProtectionReader.pathKeys(forCwd: cwd, home: home)
            .first { $0.hasSuffix("app/.claude/settings.json") })
        XCTAssertEqual(try store.snapshots(path: key).first?.snapshot.agent, .claudeCode)
        XCTAssertEqual(try store.snapshots(path: key).first?.snapshot.deny.count, 2)
    }

    func testPathKeysMatchWhatRefreshStores() throws {
        let store = try EventStore(inMemory: true)
        let cwd = home.appendingPathComponent("dev/app").path
        try write("dev/app/.claude/settings.json", claudeJSON)
        _ = try ProtectionReader.refresh(store: store, home: home, sessionCwds: [cwd], now: Date())
        let keys = ProtectionReader.pathKeys(forCwd: cwd, home: home)
        XCTAssertTrue(keys.contains("~/.claude/settings.json"))
        XCTAssertTrue(keys.contains("~/dev/app/.claude/settings.json"))
        XCTAssertEqual(try store.snapshots(path: "~/dev/app/.claude/settings.json").count, 1)
    }
}
