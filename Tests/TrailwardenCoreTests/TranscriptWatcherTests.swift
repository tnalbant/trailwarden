// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

@testable import TrailwardenCore
import XCTest

final class TranscriptWatcherTests: XCTestCase {
    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("trailwarden-watcher-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    /// An agent installed while Trailwarden runs has no folder at launch.
    func testAFolderThatAppearsLaterIsWatched() throws {
        let first = root.appendingPathComponent("first", isDirectory: true)
        let later = root.appendingPathComponent("later", isDirectory: true)
        let isRead = expectation(description: "the new agent's file is reported")
        isRead.assertForOverFulfill = false
        let watcher = TranscriptWatcher(
            directories: [first, later], latency: 0.1, accepts: { $0.pathExtension == "jsonl" },
            handler: { urls in
                if urls.contains(where: { $0.lastPathComponent == "new.jsonl" }) {
                    isRead.fulfill()
                }
            })
        defer { watcher.stop() }

        XCTAssertFalse(watcher.start(), "no agent at all yet")
        XCTAssertEqual(watcher.addNewFolders(), [])

        try FileManager.default.createDirectory(at: first, withIntermediateDirectories: true)
        XCTAssertEqual(watcher.addNewFolders(), [first])
        XCTAssertTrue(watcher.isRunning)
        XCTAssertEqual(watcher.addNewFolders(), [], "only once")

        try FileManager.default.createDirectory(at: later, withIntermediateDirectories: true)
        XCTAssertEqual(watcher.addNewFolders(), [later])
        try Data("{}\n".utf8).write(to: later.appendingPathComponent("new.jsonl"))
        wait(for: [isRead], timeout: 20)
    }

    /// The look for new folders runs on a timer and may come right after `stop()`.
    func testAStoppedWatcherStaysStopped() {
        let watcher = TranscriptWatcher(
            directories: [root], latency: 0.1, accepts: { _ in true }, handler: { _ in })
        XCTAssertTrue(watcher.start())
        watcher.stop()
        XCTAssertEqual(watcher.addNewFolders(), [])
        XCTAssertFalse(watcher.isRunning)
        XCTAssertTrue(watcher.start(), "until it is started again")
        watcher.stop()
    }
}
