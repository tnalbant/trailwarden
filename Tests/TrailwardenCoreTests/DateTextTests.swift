// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import Foundation
@testable import TrailwardenCore
import XCTest

final class DateTextTests: XCTestCase {
    /// 22 Nov 2026, noon UTC: the same day in every time zone a test runs in.
    private let date = Date(timeIntervalSince1970: 1_795_348_800)
    private let english = Locale(identifier: "en")
    private let turkish = Locale(identifier: "tr")

    func testAxisDayFollowsTheGivenLanguage() {
        XCTAssertTrue(DateText.axisDay(date, locale: english).contains("Nov"))
        XCTAssertTrue(DateText.axisDay(date, locale: turkish).contains("Kas"))
    }

    func testDatesFollowTheGivenLanguage() {
        XCTAssertTrue(DateText.date(date, locale: english).contains("Nov"))
        XCTAssertTrue(DateText.date(date, locale: turkish).contains("Kas"))
        XCTAssertTrue(DateText.dateTime(date, locale: english).contains("Nov"))
        XCTAssertTrue(DateText.dateTime(date, locale: turkish).contains("Kas"))
    }

    func testDateTimeCarriesATime() {
        XCTAssertTrue(DateText.dateTime(date, locale: turkish).contains(":"))
        XCTAssertFalse(DateText.date(date, locale: turkish).contains(":"))
    }
}
