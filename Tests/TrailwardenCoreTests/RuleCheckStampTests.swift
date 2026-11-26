// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

@testable import TrailwardenCore
import XCTest

final class RuleCheckStampTests: XCTestCase {
    private func defaults() throws -> UserDefaults {
        let suite = "trailwarden-stamp-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { UserDefaults().removePersistentDomain(forName: suite) }
        return defaults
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
