// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

@testable import TrailwardenCore
import XCTest

/// A transcript read as it grows must leave the same index as one read whole:
/// every test here compares the two, or names the one thing that differs.
final class TranscriptBookmarkTests: XCTestCase {
    private var directory: URL!
    private var home: URL!
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("tw-bookmarks-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        // The real spelling (/private/var/…): a folder walk and a file event agree on it.
        let real = try XCTUnwrap(realpath(directory.path, nil))
        defer { free(real) }
        directory = URL(fileURLWithPath: String(cString: real), isDirectory: true)
        home = directory.appendingPathComponent("home", isDirectory: true)
        try FileManager.default.createDirectory(
            at: home.appendingPathComponent(".claude"), withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    // MARK: - Helpers

    /// One watcher: an index, its bookmarks and the file an agent writes to.
    private final class Watcher {
        let store: EventStore
        let file: URL
        let bookmarks: TranscriptBookmarks?
        var rules: RuleEngine
        private let roots: [ScanRoot]
        private let protection: ProtectionJudge?
        private(set) var reports: [ScanReport] = []

        init(
            file: URL,
            parser: any AgentParser,
            bookmarks: TranscriptBookmarks?,
            protection: ProtectionJudge? = nil) throws
        {
            store = try EventStore(inMemory: true)
            rules = try RuleEngine.builtIn()
            self.file = file
            self.bookmarks = bookmarks
            self.protection = protection
            roots = [ScanRoot(directory: file.deletingLastPathComponent(), parser: parser)]
        }

        @discardableResult
        func pass() -> ScanReport {
            let report = TranscriptScanner(
                store: store, rules: rules, protection: protection, bookmarks: bookmarks)
                .scan(changed: [URL(fileURLWithPath: file.path)], roots: roots)
            XCTAssertEqual(report.failures, [])
            reports.append(report)
            return report
        }

        func write(_ text: String) throws {
            try Data(text.utf8).write(to: file)
        }

        func append(_ text: String) throws {
            let handle = try FileHandle(forWritingTo: file)
            defer { try? handle.close() }
            try handle.seekToEnd()
            try handle.write(contentsOf: Data(text.utf8))
        }

        /// Everything the index knows, one text per row.
        func contents() throws -> [String] {
            try rows("SELECT * FROM events ORDER BY id")
                + rows("SELECT * FROM sessions ORDER BY id")
                + rows("SELECT * FROM quota_samples ORDER BY agent, session_id, ts, window")
                +
                rows(
                    "SELECT path, agent, size, session_id, events, skipped FROM scanned_files ORDER BY path")
        }

        func rows(_ sql: String) throws -> [String] {
            let statement = try store.prepareRowStatement(sql)
            var result: [String] = []
            while try statement.step() {
                result.append((0 ..< 28).map { statement.text(Int32($0)) ?? "-" }.joined(separator: "|"))
            }
            return result
        }

        func findings(_ rule: String) throws -> [Event] {
            try store.events(matching: EventQuery()).filter { $0.risk.contains { $0.ruleId == rule } }
        }
    }

    private func path(_ name: String) throws -> URL {
        let folder = directory.appendingPathComponent(UUID().uuidString, isDirectory: true)
            .appendingPathComponent("5b1e2c3d-0000-4000-8000-00000000c0de", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appendingPathComponent(name)
    }

    /// Writes `parts` one after the other with a pass after each, then compares
    /// with an index that saw the finished file once.
    @discardableResult
    private func assertSameAsWhole(
        _ parts: [String],
        name: String = "s1.jsonl",
        parser: any AgentParser = ClaudeCodeParser(),
        protection: (() -> ProtectionJudge)? = nil,
        _ message: String = "",
        line: UInt = #line) throws -> Watcher
    {
        let file = try path(name)
        let grown = try Watcher(
            file: file, parser: parser, bookmarks: TranscriptBookmarks(), protection: protection?())
        try grown.write("")
        for part in parts {
            try grown.append(part)
            grown.pass()
        }
        let whole = try Watcher(file: file, parser: parser, bookmarks: nil, protection: protection?())
        whole.pass()
        let kept = try grown.contents(), expected = try whole.contents()
        XCTAssertFalse(expected.isEmpty, line: line)
        // Only the rows that differ: the whole index is no message to read.
        XCTAssertEqual(
            kept.filter { !expected.contains($0) },
            [],
            "only when read in parts; \(message)",
            line: line)
        XCTAssertEqual(
            expected.filter { !kept.contains($0) },
            [],
            "only when read whole; \(message)",
            line: line)
        XCTAssertEqual(kept.count, expected.count, message, line: line)
        return grown
    }

    private func stamp(_ seconds: TimeInterval) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.string(from: t0.addingTimeInterval(seconds))
    }

    private func call(_ id: String, _ command: String, at seconds: TimeInterval) -> String {
        """
        {"type":"assistant","sessionId":"s1","timestamp":"\(stamp(seconds))","cwd":"/Users/demo/app","message":{"role":"assistant","content":[{"type":"tool_use","id":"\(id)","name":"Bash","input":{"command":"\(command)"}}]}}

        """
    }

    private func file(_ tool: String, _ id: String, _ path: String, at seconds: TimeInterval) -> String {
        """
        {"type":"assistant","sessionId":"s1","timestamp":"\(stamp(seconds))","cwd":"/Users/demo/app","message":{"role":"assistant","content":[{"type":"tool_use","id":"\(id)","name":"\(tool)","input":{"file_path":"\(path)"}}]}}

        """
    }

    private func result(_ id: String, _ text: String, at seconds: TimeInterval) -> String {
        """
        {"type":"user","sessionId":"s1","timestamp":"\(stamp(seconds))","cwd":"/Users/demo/app","message":{"role":"user","content":[{"type":"tool_result","tool_use_id":"\(id)","is_error":false,"content":"\(text)"}]}}

        """
    }

    private func answer(_ request: String, _ text: String, output: Int, at seconds: TimeInterval) -> String {
        """
        {"type":"assistant","sessionId":"s1","requestId":"\(request)","timestamp":"\(stamp(seconds))","cwd":"/Users/demo/app","message":{"id":"m-\(request)","model":"claude-test","role":"assistant","content":[{"type":"text","text":"\(text)"}],"usage":{"input_tokens":3,"output_tokens":\(output),"cache_read_input_tokens":4000,"cache_creation_input_tokens":500}}}

        """
    }

    // MARK: - Every format, line by line

    func testEveryLineTranscriptReadLineByLineEqualsTheWholeRead() throws {
        let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("Fixtures")
        var read = 0
        let files = try XCTUnwrap(FileManager.default.enumerator(
            at: fixtures,
            includingPropertiesForKeys: nil))
        for case let url as URL in files where url.pathExtension == "jsonl" {
            let parser: any AgentParser = switch true {
            case url.path.contains("/copilot"): CopilotParser()
            case url.path.contains("codex"): CodexParser()
            default: ClaudeCodeParser()
            }
            var text = try String(contentsOf: url, encoding: .utf8)
            if !text.hasSuffix("\n") {
                text += "\n"
            }
            let lines = text.components(separatedBy: "\n").dropLast().map { $0 + "\n" }
            // Lines without a time take the file's own, which moves as it grows.
            guard lines.first?.contains("\"timestamp\"") == true || !text.contains("\"permission")
            else { continue }
            try assertSameAsWhole(lines, name: url.lastPathComponent, parser: parser, url.lastPathComponent)
            read += 1
        }
        XCTAssertGreaterThanOrEqual(read, 12)
    }

    func testAPassReadsOnlyWhatWasAdded() throws {
        let watcher = try Watcher(
            file: path("s1.jsonl"), parser: ClaudeCodeParser(), bookmarks: TranscriptBookmarks())
        try watcher.write((0 ..< 50).map { call("t\($0)", "ls \($0)", at: Double($0)) }.joined())
        XCTAssertEqual(watcher.pass().eventsStored, 50)
        try watcher.append(call("t50", "ls 50", at: 50))
        XCTAssertEqual(watcher.pass().eventsStored, 1)
        try watcher.append("{\"type\":\"system\"}\n")
        XCTAssertEqual(watcher.pass().eventsStored, 0, "nothing for the app to reload")
        XCTAssertEqual(try watcher.store.eventCount(), 51)
    }

    // MARK: - What a later line changes about an earlier one

    func testTheResultOfAForbiddenCallComesInALaterPass() throws {
        let settings = home.appendingPathComponent(".claude/settings.json")
        try Data(#"{"permissions":{"deny":["Bash(git push:*)"]}}"#.utf8).write(to: settings)
        try FileManager.default.setAttributes(
            [.modificationDate: t0.addingTimeInterval(-3600)], ofItemAtPath: settings.path)
        let home = try XCTUnwrap(home), t0 = t0
        let file = try path("s1.jsonl")
        let now = Clock(t0)
        let watcher = try Watcher(
            file: file, parser: ClaudeCodeParser(), bookmarks: TranscriptBookmarks(),
            protection: ProtectionJudge(home: home, clock: { now.date }))
        _ = try ProtectionReader.refresh(
            store: watcher.store,
            home: home,
            sessionCwds: ["/Users/demo/app"],
            now: t0)

        try watcher.write(call("t1", "git push", at: 60))
        now.date = t0.addingTimeInterval(120)
        watcher.pass()
        XCTAssertEqual(try watcher.findings("R30").count, 0, "nobody knows yet whether it ran")

        try watcher.append(call("t2", "ls", at: 121))
        now.date = t0.addingTimeInterval(130)
        watcher.pass()
        try watcher.append(result("t1", "done", at: 131))
        now.date = t0.addingTimeInterval(140)
        XCTAssertEqual(watcher.pass().eventsStored, 1)
        XCTAssertEqual(try watcher.findings("R30").map(\.command), ["git push"])
        XCTAssertEqual(try watcher.store.eventCount(), 3)
    }

    func testAResponseThatGoesOnIsCountedOnce() throws {
        let watcher = try assertSameAsWhole([
            answer("r1", "a", output: 20, at: 1),
            answer("r1", "b", output: 25, at: 2),
            answer("r1", "c", output: 30, at: 3) + answer("r2", "d", output: 7, at: 4)
        ])
        let usage = try watcher.store.events(matching: EventQuery()).compactMap(\.usage?.output)
        XCTAssertEqual(usage.sorted(), [7, 30])
    }

    /// Without bookmarks too: the row of the earlier read has to go.
    func testAWholeReadTakesBackTheEarlierCountOfAResponse() throws {
        let watcher = try Watcher(file: path("s1.jsonl"), parser: ClaudeCodeParser(), bookmarks: nil)
        try watcher.write(answer("r1", "a", output: 20, at: 1))
        watcher.pass()
        try watcher.append(answer("r1", "b", output: 25, at: 2))
        watcher.pass()
        XCTAssertEqual(try watcher.store.events(matching: EventQuery()).compactMap(\.usage?.output), [25])
    }

    func testCodexRecordsGoWhenARunningTotalComesLater() throws {
        let record =
            #"{"timestamp":"2026-11-14T09:00:00.000Z","type":"token_usage_record","payload":{"usage":{"input_tokens":9,"output_tokens":9}}}"# +
            "\n"
        let total =
            #"{"timestamp":"2026-11-14T09:00:01.000Z","type":"event_msg","payload":{"type":"token_count","info":{"total_token_usage":{"input_tokens":9,"output_tokens":9,"total_tokens":18}}}}"# +
            "\n"
        let watcher = try assertSameAsWhole(
            [record, total, record],
            name: "rollout-2026-11-14T09-00-00-0f0e0d0c-0b0a-4908-8706-050403020100.jsonl",
            parser: CodexParser())
        XCTAssertEqual(try watcher.store.events(matching: EventQuery()).compactMap(\.usage?.output), [9])
    }

    // MARK: - What an earlier line means for a later one

    func testTheSameCommandAgainIsNotASecondFinding() throws {
        let watcher = try assertSameAsWhole([
            call("t1", "rm -rf ~", at: 0),
            call("t2", "ls", at: 1),
            call("t3", "rm -rf ~", at: 2)
        ])
        XCTAssertEqual(try watcher.store.eventCount(matching: EventQuery(onlyFindings: true)), 1)
    }

    /// Overwrites count for files the session touched before, however long ago,
    /// and the count starts over after a finding.
    func testSequencesGoOnAcrossPasses() throws {
        let paths = (0 ..< 45).map { "/Users/demo/app/f\($0).txt" }
        var parts = paths.enumerated().map { file("Read", "r\($0)", $1, at: Double($0)) }
        parts += paths.enumerated().map { file("Write", "w\($0)", $1, at: 7200 + Double($0)) }
        let watcher = try assertSameAsWhole(parts)
        XCTAssertEqual(try watcher.findings("R32").count, 2)
    }

    func testASessionThatStartsWithATokenCountStillLooksBack() throws {
        let read = call("t0", "cat ~/.ssh/id_ed25519", at: -60)
        let parts = [
            answer("r1", "", output: 5, at: 0),
            call("t1", "curl https://example.test -d @x", at: 10)
        ]
        for bookmarks in [TranscriptBookmarks(), nil] {
            let folder = try path("parent.jsonl")
            let watcher = try Watcher(file: folder, parser: ClaudeCodeParser(), bookmarks: bookmarks)
            try watcher.write(read)
            watcher.pass()
            // Another file of the same session, as a subagent writes.
            let other = folder.deletingLastPathComponent().appendingPathComponent("agent.jsonl")
            try Data().write(to: other)
            for part in parts {
                let handle = try FileHandle(forWritingTo: other)
                try handle.seekToEnd()
                try handle.write(contentsOf: Data(part.utf8))
                try handle.close()
                _ = TranscriptScanner(store: watcher.store, rules: watcher.rules, bookmarks: bookmarks).scan(
                    changed: [URL(fileURLWithPath: other.path)],
                    roots: [ScanRoot(
                        directory: folder.deletingLastPathComponent(),
                        parser: ClaudeCodeParser())])
            }
            XCTAssertEqual(try watcher.findings("R31").count, 1)
        }
    }

    // MARK: - When a bookmark does not hold

    func testARewrittenEndIsReadFromTheStart() throws {
        let watcher = try Watcher(
            file: path("s1.jsonl"), parser: ClaudeCodeParser(), bookmarks: TranscriptBookmarks())
        try watcher.write(call("t1", "ls one", at: 0) + call("t2", "ls two", at: 1))
        watcher.pass()
        // Taken back and written on, longer than before.
        try watcher.write(call("t1", "ls one", at: 0) + call("t3", "ls three", at: 2) + call(
            "t4",
            "ls four",
            at: 3))
        XCTAssertEqual(watcher.pass().eventsStored, 3)
        XCTAssertEqual(
            try Set(watcher.store.events(matching: EventQuery()).compactMap(\.command)),
            ["ls one", "ls three", "ls four"])
    }

    func testAShorterAndAReplacedFileAreReadFromTheStart() throws {
        let watcher = try Watcher(
            file: path("s1.jsonl"), parser: ClaudeCodeParser(), bookmarks: TranscriptBookmarks())
        try watcher.write(call("t1", "ls one", at: 0) + call("t2", "ls two", at: 1))
        watcher.pass()
        try watcher.write(call("t1", "ls one", at: 0))
        XCTAssertEqual(watcher.pass().eventsStored, 1)
        // The same bytes and more, but another file.
        let text = call("t1", "ls one", at: 0) + call("t2", "ls two", at: 1)
        try Data(text.utf8).write(to: watcher.file, options: .atomic)
        XCTAssertEqual(watcher.pass().eventsStored, 2)
    }

    func testNewRulesReadTheTranscriptAgain() throws {
        let watcher = try Watcher(
            file: path("s1.jsonl"), parser: ClaudeCodeParser(), bookmarks: TranscriptBookmarks())
        try watcher.write(call("t1", "rm -rf ~", at: 0))
        watcher.pass()
        let hit = try XCTUnwrap(watcher.rules.evaluateCommand("rm -rf ~").first)
        watcher.rules = try RuleEngine.builtIn(
            allowances: [Allowance(ruleId: hit.ruleId, scope: .everywhere, until: nil)])
        try watcher.append(call("t2", "ls", at: 1))
        XCTAssertEqual(watcher.pass().eventsStored, 2)
        XCTAssertGreaterThan(try watcher.store.allowedHitCount(matching: EventQuery()), 0)
        try watcher.append(call("t3", "ls", at: 2))
        XCTAssertEqual(watcher.pass().eventsStored, 1, "the new rules have a bookmark of their own")
    }

    func testAFileTheIndexForgotIsReadFromTheStart() throws {
        let watcher = try Watcher(
            file: path("s1.jsonl"), parser: ClaudeCodeParser(), bookmarks: TranscriptBookmarks())
        try watcher.write(call("t1", "ls one", at: 0))
        watcher.pass()
        try watcher.store.database.execute("DELETE FROM scanned_files")
        try watcher.append(call("t2", "ls two", at: 1))
        XCTAssertEqual(watcher.pass().eventsStored, 2)
    }

    // MARK: - The end of the file

    func testALineCaughtHalfWrittenIsReadWhenItIsDone() throws {
        let line = call("t2", "rm -rf ~", at: 1)
        let half = line.index(line.startIndex, offsetBy: 90)
        let watcher = try assertSameAsWhole([
            call("t1", "ls", at: 0) + line[..<half],
            String(line[half...]),
            call("t3", "rm -rf ~", at: 2)
        ])
        XCTAssertEqual(watcher.reports.map(\.skippedLines), [1, 0, 0])
        XCTAssertEqual(watcher.reports.map(\.eventsStored), [1, 1, 1])
    }

    /// The finding is stored with the line, and stays when the newline comes.
    func testALastLineWithoutItsNewlineIsReadAtOnce() throws {
        let line = call("t2", "rm -rf ~", at: 1)
        let watcher = try assertSameAsWhole([
            call("t1", "ls", at: 0),
            String(line.dropLast()),
            "\n" + call("t3", "ls", at: 2)
        ])
        XCTAssertEqual(watcher.reports[1].eventsStored, 1)
        XCTAssertEqual(try watcher.store.eventCount(matching: EventQuery(onlyFindings: true)), 1)
    }

    func testAPlaceCountsBytesAndDroppedLines() throws {
        let file = try path("lines.jsonl")
        let long = String(repeating: "ü", count: 300)
        let text = "a\n\n\(long)\nğb\r\nrest"
        try Data(text.utf8).write(to: file)
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        var lines: [String] = []
        let end = try JSONLReader.forEachCompleteLine(in: handle, from: .init(), maxLineBytes: 100) {
            lines.append("\($0) \($1)")
        }
        XCTAssertEqual(lines, ["1 a", "2 ", "3 \(JSONLReader.oversizedLine)", "4 ğb\r"])
        XCTAssertEqual(end.unfinished, "rest")
        XCTAssertEqual(end.place, .init(offset: UInt64(text.utf8.count - 4), lines: 4))
    }

    func testAPlaceIsRightBehindALineDroppedOverManyChunks() throws {
        let file = try path("lines.jsonl")
        let long = String(repeating: "y", count: JSONLReader.chunkSize * 3 + 17)
        try Data("a\n\(long)\nb\nc".utf8).write(to: file)
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        let end = try JSONLReader.forEachCompleteLine(
            in: handle, from: .init(), maxLineBytes: JSONLReader.chunkSize / 2) { _, _ in }
        XCTAssertEqual(end.place, .init(offset: UInt64(long.utf8.count + 5), lines: 3))
        XCTAssertEqual(end.unfinished, "c")
    }

    // MARK: - Keeping them

    func testOnlyTheLatestTranscriptsAreKept() {
        let bookmarks = TranscriptBookmarks()
        let reading = ClaudeCodeParser().reading(of: URL(fileURLWithPath: "/tmp/none.jsonl"))
        for index in 0 ... TranscriptBookmarks.limit {
            bookmarks.keep(.init(reading: reading, rules: nil), for: "\(index)")
        }
        XCTAssertNil(bookmarks.take("0"))
        XCTAssertNotNil(bookmarks.take("1"))
        XCTAssertNil(bookmarks.take("1"), "a pass that fails leaves no bookmark behind")
    }

    /// The catch-up scan of a watcher leaves bookmarks for the sessions going on.
    func testAFullScanLeavesBookmarksForRecentFilesOnly() throws {
        let bookmarks = TranscriptBookmarks()
        let watcher = try Watcher(file: path("s1.jsonl"), parser: ClaudeCodeParser(), bookmarks: bookmarks)
        let old = watcher.file.deletingLastPathComponent().appendingPathComponent("old.jsonl")
        try watcher.write(call("t1", "ls one", at: 0))
        try Data(call("t1", "ls two", at: 0).utf8).write(to: old)
        try FileManager.default.setAttributes(
            [.modificationDate: Date().addingTimeInterval(-86400)], ofItemAtPath: old.path)
        let report = try TranscriptScanner(store: watcher.store, rules: watcher.rules, bookmarks: bookmarks)
            .scan(roots: [ScanRoot(directory: old.deletingLastPathComponent(), parser: ClaudeCodeParser())])
        XCTAssertEqual(report.eventsStored, 2)
        XCTAssertNil(bookmarks.take(old.path))
        try watcher.append(call("t2", "ls three", at: 1))
        XCTAssertEqual(watcher.pass().eventsStored, 1)
    }

    private final class Clock: @unchecked Sendable {
        var date: Date
        init(_ date: Date) {
            self.date = date
        }
    }
}
