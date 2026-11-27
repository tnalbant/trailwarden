// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

@testable import TrailwardenCore
import XCTest

/// Screenshots are taken from the demo index, so a real transcript must never
/// land in it — whichever way it was opened (`TRAILWARDEN_DB`, `--db`, the
/// app's Rescan button, the live guard, `watch`). The index carries its own
/// mark, and the scanner refuses to read transcripts into a marked one.
final class DemoIndexTests: XCTestCase {
    private var directory: URL!
    private var files: URL!
    private var store: EventStore!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("trailwarden-demo-\(UUID().uuidString)", isDirectory: true)
        files = directory.appendingPathComponent("claude", isDirectory: true)
        try FileManager.default.createDirectory(at: files, withIntermediateDirectories: true)
        store = try EventStore(inMemory: true)
        let line = """
        {"type":"user","sessionId":"s1","timestamp":"2026-11-14T08:00:00.000Z","cwd":"/tmp/demo","gitBranch":"main","message":{"role":"user","content":"prompt"}}
        """
        try (line + "\n").write(to: transcript, atomically: true, encoding: .utf8)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private var transcript: URL {
        files.appendingPathComponent("s1.jsonl")
    }

    private var roots: [ScanRoot] {
        [ScanRoot(directory: files, parser: ClaudeCodeParser())]
    }

    private var scanner: TranscriptScanner {
        TranscriptScanner(store: store, redactor: Redactor(level: .normal))
    }

    private func markAsDemo() throws {
        try store.setMetaValue("1", for: EventStore.demoIndexKey)
    }

    func testAnOrdinaryIndexIsNotADemo() throws {
        XCTAssertFalse(store.isDemoIndex)
        _ = try scanner.scan(roots: roots)
        XCTAssertEqual(try store.eventCount(), 1)
    }

    func testAFullScanIntoADemoIndexIsRefused() throws {
        try markAsDemo()
        XCTAssertTrue(store.isDemoIndex)
        XCTAssertThrowsError(try scanner.scan(roots: roots)) { error in
            XCTAssertTrue(error is DemoIndexRefusal)
        }
        XCTAssertEqual(try store.eventCount(), 0)
    }

    func testALivePassIntoADemoIndexStoresNothing() throws {
        try markAsDemo()
        let report = scanner.scan(changed: [transcript], roots: roots)
        XCTAssertEqual(try store.eventCount(), 0)
        XCTAssertEqual(report.eventsStored, 0)
        XCTAssertFalse(report.failures.isEmpty, "the refusal is reported, not silent")
    }

    /// The seeder is what makes a demo index, so it is what must mark it.
    func testTheSeederMarksItsIndex() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let script = root.appendingPathComponent("scripts/seed-demo.py")
        let output = directory.appendingPathComponent("demo.sqlite")
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = ["python3", "-I", script.path, output.path]
        var environment = ProcessInfo.processInfo.environment
        environment["PYTHONPATH"] = nil
        process.environment = environment
        process.standardOutput = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        try XCTSkipIf(process.terminationStatus == 127, "no python3 on this machine")
        XCTAssertEqual(process.terminationStatus, 0)

        let seeded = try EventStore(url: output)
        XCTAssertTrue(seeded.isDemoIndex)
        XCTAssertGreaterThan(try seeded.eventCount(), 0, "the migration keeps the invented rows")
    }
}
