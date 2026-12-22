// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

@testable import TrailwardenCore
import XCTest

final class RuleCheckStampTests: XCTestCase {
    /// Kept in memory: a suite of its own leaves a file in the preferences folder
    /// of whoever runs the tests, even after its domain is removed.
    private final class MemoryDefaults: UserDefaults {
        private var values: [String: Any] = [:]
        override func data(forKey defaultName: String) -> Data? { values[defaultName] as? Data }
        override func set(_ value: Any?, forKey defaultName: String) { values[defaultName] = value }
    }

    private func defaults() throws -> UserDefaults {
        try XCTUnwrap(MemoryDefaults(suiteName: "trailwarden-stamp-memory"))
    }

    func testNothingIsStoredBeforeTheFirstCheck() throws {
        XCTAssertNil(try RuleCheckStamp.load(from: defaults()))
    }

    func testStampRoundTrips() throws {
        let store = try defaults()
        let stamp = RuleCheckStamp(date: Date(timeIntervalSince1970: 1_700_000_000), records: 4210)
        stamp.save(to: store)
        XCTAssertEqual(RuleCheckStamp.load(from: store), stamp)
    }

    func testGarbageIsIgnored() throws {
        let store = try defaults()
        store.set(Data("nope".utf8), forKey: RuleCheckStamp.defaultsKey)
        XCTAssertNil(RuleCheckStamp.load(from: store))
    }
}
