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

    /// "1 sessions · 12 events": a string with two counts cannot use the
    /// one-count singular, so each count is a counted phrase of its own.
    func testEveryCountInAStringWithSeveralPicksItsOwnSingular() {
        let english = Localizer(language: .english)
        func phrase(_ key: UIString, _ count: Int, _ localizer: Localizer = english) -> String {
            localizer.format(key, count)
        }
        XCTAssertEqual(
            english.format(.projectMeta, phrase(.countSessions, 1), phrase(.eventCount, 12)),
            "1 session · 12 events")
        XCTAssertEqual(
            english.format(
                .reportWork,
                phrase(.countToolCalls, 1),
                phrase(.countSessions, 1),
                phrase(.countProjects, 1)),
            "1 tool call in 1 session across 1 project")
        XCTAssertEqual(
            english.format(
                .reportWork,
                phrase(.countToolCalls, 6),
                phrase(.countSessions, 3),
                phrase(.countProjects, 2)),
            "6 tool calls in 3 sessions across 2 projects")
        let german = Localizer(language: .german)
        XCTAssertEqual(
            german.format(
                .reportWork,
                phrase(.countToolCalls, 1, german), phrase(.countSessions, 1, german), phrase(
                    .countProjects,
                    1,
                    german)),
            "1 Tool-Aufruf · 1 Sitzung · 1 Projekt")
        let spanish = Localizer(language: .spanish)
        XCTAssertEqual(
            spanish.format(
                .pricesSummary,
                phrase(.countModels, 1, spanish),
                0,
                phrase(.countOwnPrices, 1, spanish)),
            "1 modelo · 0 sin precio · 1 tuyo")
        XCTAssertEqual(
            german.format(.unpricedNote, "2,1 K", phrase(.fromModels, 1, german)),
            "2,1 K Token aus 1 Modell haben noch keinen Preis und fehlen in der Schätzung.")
        let french = Localizer(language: .french)
        XCTAssertEqual(
            french.format(.ruleLastChecked, "hier", phrase(.countRecords, 0, french)),
            "Dernière vérification : hier · 0 enregistrements")
    }

    /// The guard: no English text counts two nouns with bare `%d`s again.
    /// "The newest 200 of 5 000 events" is a cap, never one.
    func testNoStringCountsTwoNounsWithBareNumbers() throws {
        let counted = try NSRegularExpression(pattern: "%d \\p{L}")
        for key in UIString.allCases where key != .turnsCapped {
            guard let text = UITranslations.english[key] else { continue }
            let matches = counted.numberOfMatches(in: text, range: NSRange(text.startIndex..., in: text))
            XCTAssertLessThan(matches, 2, "\(key): \(text)")
        }
    }

    func testTurkishSharesNeedNoSuffix() {
        // "%30'i" is wrong Turkish: the suffix follows how the number is read.
        let text = Localizer(language: .turkish).format(.modeUnattendedShare, 30)
        XCTAssertFalse(text.contains("'"), text)
    }
}
