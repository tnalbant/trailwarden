// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

@testable import TrailwardenCore
import XCTest

/// How a session ran. Shapes pinned here: Claude Code 2.0 (`permission-mode`
/// records with `permissionMode`, `mode` records with `mode`) and Codex CLI
/// 0.60 (`turn_context` with `approval_policy` and `sandbox_policy` as an object
/// with `type`, or `mode`). Gemini CLI transcripts name no approval mode in the
/// format this version writes, so Gemini sessions have none. Fixtures are synthetic.
final class SessionModeTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("trailwarden-mode-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func fixture(_ path: String) -> URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures/\(path)")
    }

    func testClaudeMapping() {
        XCTAssertEqual(SessionMode.from(claude: "bypassPermissions"), .unattended)
        XCTAssertEqual(SessionMode.from(claude: "acceptEdits"), .auto)
        XCTAssertEqual(SessionMode.from(claude: "plan"), .default)
        XCTAssertEqual(SessionMode.from(claude: "default"), .default)
        XCTAssertNil(SessionMode.from(claude: "someFutureMode"))
    }

    func testClaudeAutoMapsToAuto() {
        XCTAssertEqual(SessionMode.from(claude: "auto"), .auto)
    }

    /// Claude Code 2.1.x writes `permissionMode` on `user` records; `mode`
    /// records carry `normal`, which is not a permission mode.
    func testClaudePermissionModeOnUserRecords() throws {
        let result = try ClaudeCodeParser().parse(file: fixture("modes/claude-user-records.jsonl"))
        XCTAssertEqual(result.modes.map(\.mode), [.auto])
        XCTAssertEqual(result.modes.first?.sessionID, "sess-mode-2")
    }

    func testCodexMapping() {
        XCTAssertEqual(SessionMode.from(codexApproval: "never", sandbox: "danger-full-access"), .unattended)
        XCTAssertEqual(SessionMode.from(codexApproval: "never", sandbox: "workspace-write"), .sandbox)
        XCTAssertEqual(SessionMode.from(codexApproval: "never", sandbox: "read-only"), .sandbox)
        for approval in ["on-request", "on-failure", "untrusted"] {
            XCTAssertEqual(SessionMode.from(codexApproval: approval, sandbox: "danger-full-access"), .default)
            XCTAssertEqual(SessionMode.from(codexApproval: approval, sandbox: nil), .default)
        }
        // Spelling variants of the same words.
        XCTAssertEqual(SessionMode.from(codexApproval: "never", sandbox: "dangerFullAccess"), .unattended)
        // Unknown or half-known stays unknown.
        XCTAssertNil(SessionMode.from(codexApproval: "never", sandbox: nil))
        XCTAssertNil(SessionMode.from(codexApproval: "never", sandbox: "something-new"))
        XCTAssertNil(SessionMode.from(codexApproval: nil, sandbox: "danger-full-access"))
        XCTAssertNil(SessionMode.from(codexApproval: "granular", sandbox: "read-only"))
    }

    func testGeminiYoloIsUnattended() {
        XCTAssertEqual(SessionMode.from(geminiApprovalMode: "yolo"), .unattended)
        XCTAssertEqual(SessionMode.from(geminiApprovalMode: "YOLO"), .unattended)
        XCTAssertNil(SessionMode.from(geminiApprovalMode: "default"))
    }

    func testStrongestWins() {
        XCTAssertEqual(SessionMode.strongest([.default, .sandbox, .auto, .unattended]), .unattended)
        XCTAssertEqual(SessionMode.strongest([.default, .sandbox, .auto]), .auto)
        XCTAssertEqual(SessionMode.strongest([.default, .sandbox]), .sandbox)
        XCTAssertEqual(SessionMode.strongest([.default]), .default)
        XCTAssertNil(SessionMode.strongest([]))
    }

    func testParsersReportModes() throws {
        let claude = try ClaudeCodeParser().parse(file: fixture("modes/claude-bypass.jsonl"))
        // The later `default` and the unknown value do not weaken the first reading.
        XCTAssertEqual(
            SessionMode.strongest(claude.modes.map(\.mode)), .unattended)
        XCTAssertTrue(claude.modes.allSatisfy { $0.sessionID == "sess-mode-1" })
        XCTAssertEqual(claude.modes.count, 2)

        let codex = try CodexParser().parse(file: fixture("modes/codex-object.jsonl"))
        XCTAssertEqual(codex.modes.map(\.mode), [.sandbox, .unattended])
        XCTAssertEqual(
            codex.modes.first?.sessionID,
            "codex-object") // Codex names the session after the rollout file
    }

    func testSessionModeStoredAndSurvivesRescan() throws {
        let store = try EventStore(url: directory.appendingPathComponent("db.sqlite"))
        let root = directory.appendingPathComponent("claude", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let file = root.appendingPathComponent("sess-mode-1.jsonl")
        try FileManager.default.copyItem(at: fixture("modes/claude-bypass.jsonl"), to: file)
        let scanner = TranscriptScanner(store: store, redactor: Redactor(level: .normal))
        let roots = [ScanRoot(directory: root, parser: ClaudeCodeParser())]

        _ = try scanner.scan(roots: roots)
        XCTAssertEqual(try store.sessions().first { $0.id == "sess-mode-1" }?.mode, .unattended)

        // A rescan from scratch reads the same records again.
        try store.requestFullReread()
        _ = try scanner.scan(roots: roots)
        XCTAssertEqual(try store.sessions().first { $0.id == "sess-mode-1" }?.mode, .unattended)

        let before = try XCTUnwrap(store.sessions().first { $0.id == "sess-mode-1" }).eventCount

        // The file grows with lines that carry no mode record: the mode stays.
        let more = try String(contentsOf: fixture("modes/claude-append.jsonl"), encoding: .utf8)
        let handle = try FileHandle(forWritingTo: file)
        try handle.seekToEnd()
        try handle.write(contentsOf: Data(more.utf8))
        try handle.close()
        _ = try scanner.scan(roots: roots)
        let session = try XCTUnwrap(store.sessions().first { $0.id == "sess-mode-1" })
        XCTAssertEqual(session.mode, .unattended)
        XCTAssertEqual(session.eventCount, before + 1)

        // A weaker reading arriving later never lowers it either.
        try store.recordSessionModes([SessionModeSample(sessionID: "sess-mode-1", mode: .default)])
        XCTAssertEqual(try store.sessions().first { $0.id == "sess-mode-1" }?.mode, .unattended)
    }

    func testShareOfUnattendedSessions() throws {
        let since = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-11-01T00:00:00Z"))
        let until = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-11-30T00:00:00Z"))
        let events = (1 ... 5).map { number in
            Event(
                id: "e\(number)",
                ts: since.addingTimeInterval(Double(number) * 60),
                agent: .claudeCode,
                sessionId: "s\(number)",
                kind: .toolCall,
                tool: "Bash",
                command: "ls")
        }
        // Four sessions know their mode, one never said: it stays out of the count.
        let modes: [String: SessionMode] = [
            "s1": .unattended, "s2": .unattended, "s3": .unattended, "s4": .default
        ]
        let card = ReportCard.build(from: events, since: since, until: until, modes: modes)
        XCTAssertEqual(card.sessions, 5)
        XCTAssertEqual(card.sessionsWithKnownMode, 4)
        XCTAssertEqual(card.unattendedSessions, 3)
        XCTAssertEqual(card.unattendedPercent, 75)

        let none = ReportCard.build(from: events, since: since, until: until)
        XCTAssertNil(none.unattendedPercent)
    }
}
