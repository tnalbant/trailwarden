// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

@testable import TrailwardenCore
import XCTest

/// A line longer than the limit is never held in memory: its bytes are dropped
/// up to the next newline and the parsers get a line they count as skipped.
/// Line numbers stay physical, so the event ids after it do not move.
final class JSONLReaderTests: XCTestCase {
    private var files: [URL] = []

    override func tearDown() {
        for file in files {
            try? FileManager.default.removeItem(at: file)
        }
    }

    private func file(_ data: Data) throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("jsonl-\(UUID().uuidString).jsonl")
        try data.write(to: url)
        files.append(url)
        return url
    }

    private func lines(of url: URL, limit: Int) throws -> [(Int, String)] {
        var seen: [(Int, String)] = []
        try JSONLReader.forEachLine(at: url, maxLineBytes: limit) { seen.append(($0, $1)) }
        return seen
    }

    func testALineOverTheLimitAcrossManyChunksIsDroppedAndCounted() throws {
        let long = String(repeating: "y", count: JSONLReader.chunkSize * 3 + 17)
        let url = try file(Data("a\n\(long)\nb\n".utf8))
        let seen = try lines(of: url, limit: JSONLReader.chunkSize / 2)
        XCTAssertEqual(seen.map(\.0), [1, 2, 3])
        XCTAssertEqual(seen.map(\.1), ["a", JSONLReader.oversizedLine, "b"])
    }

    func testALineOverTheLimitInsideOneChunkIsDroppedToo() throws {
        let url = try file(Data("a\n\(String(repeating: "z", count: 500))\nb".utf8))
        let seen = try lines(of: url, limit: 100)
        XCTAssertEqual(seen.map(\.1), ["a", JSONLReader.oversizedLine, "b"])
    }

    func testAnOversizedLastLineWithoutANewlineIsCounted() throws {
        let long = String(repeating: "x", count: JSONLReader.chunkSize * 2)
        let url = try file(Data("a\n\(long)".utf8))
        let seen = try lines(of: url, limit: JSONLReader.chunkSize / 2)
        XCTAssertEqual(seen.map(\.0), [1, 2])
        XCTAssertEqual(seen.last?.1, JSONLReader.oversizedLine)
    }

    func testALineAtTheLimitIsRead() throws {
        let exact = String(repeating: "k", count: 300)
        let url = try file(Data("\(exact)\nb\n".utf8))
        XCTAssertEqual(try lines(of: url, limit: 300).map(\.1), [exact, "b"])
    }

    /// The marker is not JSON, so every parser's own "skipped" count takes it.
    func testTheMarkerIsNotJSON() {
        XCTAssertNil(try? JSONSerialization.jsonObject(with: Data(JSONLReader.oversizedLine.utf8)))
        XCTAssertFalse(JSONLReader.oversizedLine.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }

    /// Far above any real line (the largest seen was under 2 MB; an inline
    /// screenshot is a few MB), far below a runaway file.
    func testTheDefaultLimitLeavesRoomForRealLines() {
        XCTAssertEqual(JSONLReader.maxLineBytes, 32 << 20)
    }
}
