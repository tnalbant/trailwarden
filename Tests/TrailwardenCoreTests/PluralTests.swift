// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

@testable import TrailwardenCore
import XCTest

/// A count of one reads as one in every language: "1 message", never
/// "1 messages" or "1 hallazgos críticos". The localizer picks the singular
/// text itself, so a call site cannot forget it.
final class PluralTests: XCTestCase {
    private let languages: [AppLanguage] = [.english, .turkish, .german, .spanish, .italian, .french]

    func testOneUsesTheSingularTextInEveryLanguage() {
        for language in languages {
            let localizer = Localizer(language: language)
            for key in UIString.allCases {
                guard let one = key.singular else { continue }
                XCTAssertEqual(
                    localizer.format(key, 1), localizer.text(one),
                    "\(language) \(key) with 1")
            }
        }
    }

    func testOtherCountsKeepThePluralText() {
        let english = Localizer(language: .english)
        XCTAssertEqual(english.format(.messagesToday, 2), "2 messages")
        XCTAssertEqual(english.format(.messagesToday, 0), "0 messages")
    }

    func testTheCountsTheAuditFound() {
        XCTAssertEqual(Localizer(language: .english).format(.messagesToday, 1), "1 message")
        XCTAssertEqual(Localizer(language: .english).format(.eventCount, 1), "1 event")
        XCTAssertEqual(
            Localizer(language: .spanish).format(.inboxWaiting, 1),
            "1 hallazgo crítico espera revisión →")
        XCTAssertEqual(
            Localizer(language: .german).format(.inboxWaiting, 1),
            "1 kritischer Fund wartet auf Prüfung →")
    }

    func testASingularTextHasNoPlaceholder() {
        // The singular is shown as written; a `%d` left in it would print the
        // count's argument where the text already says "1".
        for language in languages {
            let table = Localizer.table(for: language)
            for key in UIString.allCases {
                guard let one = key.singular, let text = table[one] else { continue }
                XCTAssertFalse(text.contains("%d"), "\(language) \(one): \(text)")
            }
        }
    }

    func testTurkishSharesNeedNoSuffix() {
        // "%30'i" is wrong Turkish: the suffix follows how the number is read.
        let text = Localizer(language: .turkish).format(.modeUnattendedShare, 30)
        XCTAssertFalse(text.contains("'"), text)
    }
}
