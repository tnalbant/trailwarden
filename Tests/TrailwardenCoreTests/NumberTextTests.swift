// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

@testable import TrailwardenCore
import XCTest

final class NumberTextTests: XCTestCase {
    private let turkish = Locale(identifier: "tr")
    private let english = Locale(identifier: "en")

    /// The compact forms come from the system with a no-break space.
    private func plain(_ text: String) -> String {
        text.replacingOccurrences(of: "\u{a0}", with: " ").replacingOccurrences(of: "\u{202f}", with: " ")
    }

    func testTokens() {
        XCTAssertEqual(NumberText.tokens(98100, locale: english), "98.1K")
        XCTAssertEqual(NumberText.tokens(3_000_000_000, locale: english), "3.0B")
        XCTAssertEqual(NumberText.tokens(999, locale: english), "999")
        XCTAssertEqual(
            plain(NumberText.tokens(98100, locale: turkish)),
            "98,1 bin",
            "\"B\" would read as a billion")
        XCTAssertEqual(plain(NumberText.tokens(3_000_000_000, locale: turkish)), "3,0 Mr")
        XCTAssertEqual(plain(NumberText.tokens(600_000_000, locale: turkish, rounded: true)), "600 Mn")
        XCTAssertEqual(NumberText.tokens(1_500_000_000, locale: english, rounded: true), "1.5B")
        XCTAssertEqual(NumberText.tokens(98100, locale: Locale(identifier: "de")), "98.100", "no short form")
    }

    func testDollars() {
        XCTAssertEqual(NumberText.dollars(1286.4, locale: turkish), "$1.286")
        XCTAssertEqual(NumberText.dollars(13.014, locale: turkish), "$13,01")
        XCTAssertEqual(NumberText.dollars(0.004, locale: turkish), "< $0,01")
        XCTAssertEqual(NumberText.dollars(0.004, locale: english), "< $0.01")
        XCTAssertEqual(NumberText.dollars(0, locale: english), "$0")
    }

    func testShares() {
        XCTAssertEqual(NumberText.share(1, of: 1000, locale: turkish), "<%1")
        XCTAssertEqual(NumberText.share(1, of: 1000, locale: english), "<1%")
        XCTAssertEqual(NumberText.share(74, of: 100, locale: turkish), "%74")
        XCTAssertEqual(NumberText.share(1, of: 0, locale: english), "")
    }

    func testCountsInTextsAreGrouped() {
        XCTAssertEqual(Localizer(language: .turkish).format(.countToolCalls, 23392), "23.392 araç çağrısı")
        XCTAssertEqual(Localizer(language: .english).format(.countToolCalls, 23392), "23,392 tool calls")
        XCTAssertEqual(Localizer(language: .english).format(.countToolCalls, 1), "1 tool call")
    }
}
