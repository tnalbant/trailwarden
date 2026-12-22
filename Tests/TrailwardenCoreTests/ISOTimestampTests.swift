// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

@testable import TrailwardenCore
import XCTest

final class ISOTimestampTests: XCTestCase {
    /// The same instant to the last bit as the formatter it stands in for: event
    /// times are compared and stored.
    func testAgreesWithTheFormatter() throws {
        let formatter = ClaudeCodeParser.fractionalFormatter()
        var seconds = 0.0
        while seconds < 4_000_000_000 {
            let text = formatter.string(from: Date(timeIntervalSince1970: seconds + 0.123))
            let expected = try XCTUnwrap(formatter.date(from: text))
            XCTAssertEqual(
                ISOTimestamp.date(text)?.timeIntervalSinceReferenceDate,
                expected.timeIntervalSinceReferenceDate,
                text)
            seconds += 1_234_567.891
        }
        for millisecond in 0 ..< 1000 {
            let text = "2026-02-28T23:59:59." + String(format: "%03d", millisecond) + "Z"
            XCTAssertEqual(ISOTimestamp.date(text), formatter.date(from: text), text)
        }
        XCTAssertNotNil(ISOTimestamp.date("2028-02-29T00:00:00.000Z"))
    }

    func testLeavesEveryOtherFormToTheFormatter() {
        for text in [
            "2026-01-31T09:05:07Z", "2026-01-31T09:05:07.123456Z", "2026-01-31T09:05:07.123+0300",
            "2026-02-29T09:05:07.123Z", "2026-13-01T09:05:07.123Z", "2026-01-31 09:05:07.123Z",
            "2026-01-31T24:05:07.123Z", "2026-01-3xT09:05:07.123Z", ""
        ] {
            XCTAssertNil(ISOTimestamp.date(text), text)
        }
    }
}
