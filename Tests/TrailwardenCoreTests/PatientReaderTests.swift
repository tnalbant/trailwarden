// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

@testable import TrailwardenCore
import XCTest

final class PatientReaderTests: XCTestCase {
    /// Stands in for macOS asking about the Desktop folder: a read below it does
    /// not come back until `answer()`.
    private final class Dialog: @unchecked Sendable {
        private let condition = NSCondition()
        private var isAnswered = false
        private(set) var reads = 0

        func answer() {
            condition.lock()
            isAnswered = true
            condition.broadcast()
            condition.unlock()
        }

        func load(_ file: URL) -> Data? {
            if file.path.contains("/Desktop/") {
                condition.lock()
                reads += 1
                // The limit keeps a broken test from hanging the whole run.
                let limit = Date().addingTimeInterval(20)
                while !isAnswered, condition.wait(until: limit) {}
                condition.unlock()
            }
            return try? Data(contentsOf: file)
        }
    }

    private var home: URL!
    private var project: URL!
    private var file: URL!
    private var dialog: Dialog!
    private let start = Date(timeIntervalSince1970: 1_790_000_000)

    override func setUpWithError() throws {
        home = FileManager.default.temporaryDirectory
            .appendingPathComponent("patient-\(UUID().uuidString)").standardizedFileURL
        project = home.appendingPathComponent("Desktop/app")
        file = project.appendingPathComponent(".claude/settings.json")
        dialog = Dialog()
        try FileManager.default.createDirectory(
            at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        dialog.answer()
        try FileManager.default.removeItem(at: home)
    }

    private func reader() -> PatientReader {
        let dialog = dialog!
        return PatientReader(patience: 0.2, home: home, load: { dialog.load($0) })
    }

    private func storedFindings(_ store: EventStore) throws -> Int {
        let count = try store.database.prepare("SELECT COUNT(*) FROM file_findings")
        return try count.step() ? count.int(0) ?? 0 : 0
    }

    func testAFileThatDoesNotOpenIsLeftForLater() throws {
        try "{}".write(to: file, atomically: true, encoding: .utf8)
        let reader = reader()
        let began = Date()
        XCTAssertEqual(reader.read(file), .waiting)
        // One answer covers the whole folder: no second wait, no second question.
        let sibling = home.appendingPathComponent("Desktop/other/.claude/settings.json")
        for _ in 0 ..< 50 {
            XCTAssertEqual(reader.read(sibling), .waiting)
        }
        XCTAssertEqual(dialog.reads, 1)
        XCTAssertLessThan(Date().timeIntervalSince(began), 5)
        // Another folder is not held up.
        XCTAssertEqual(reader.read(home.appendingPathComponent(".claude/settings.json")), .unreadable)

        dialog.answer()
        let deadline = Date().addingTimeInterval(10)
        while reader.read(file) == .waiting, Date() < deadline {
            usleep(20000)
        }
        XCTAssertEqual(reader.read(file), .content(Data("{}".utf8)))
        XCTAssertEqual(reader.read(sibling), .unreadable)
    }

    func testWhatIsKnownStaysWhileAFileIsWaiting() throws {
        let store = try EventStore(url: home.appendingPathComponent("index.sqlite"))
        let secret = "sk-" + String(repeating: "a", count: 32)
        try "{\"permissions\":{\"deny\":[\"Bash(rm:*)\"],\"allow\":[\"Bash(curl -H \(secret))\"]}}"
            .write(to: file, atomically: true, encoding: .utf8)
        let cwds = [project.path]
        XCTAssertEqual(
            try ProtectionReader.refresh(store: store, home: home, sessionCwds: cwds, now: start), 1)
        try AgentSettingsScan.refresh(store: store, home: home, sessionCwds: cwds, now: start)
        XCTAssertEqual(try storedFindings(store), 1)

        let reader = reader()
        let outcome = try ProtectionReader.refreshed(
            store: store, home: home, sessionCwds: cwds, now: start + 60, reader: reader)
        XCTAssertTrue(outcome.isWaiting)
        XCTAssertEqual(outcome.written, 0)
        try AgentSettingsScan.refresh(
            store: store, home: home, sessionCwds: cwds, now: start + 60, reader: reader)
        XCTAssertEqual(try storedFindings(store), 1)
    }
}
