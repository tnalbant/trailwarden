// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

@testable import TrailwardenCore
import XCTest

/// Every warning reads as a plain "what happened" headline; a rule added
/// without one would read as a rule name next to headlines.
final class RuleHeadlineTests: XCTestCase {
    private let languages: [AppLanguage] = [.english, .turkish, .german, .spanish, .italian, .french]

    /// Every rule that can raise a finding: the catalogue, the settings-file
    /// scan, the protection check and the sequence rules.
    private func everyRuleID() throws -> [String] {
        try RuleCatalog.builtIn().map(\.id)
            + [AgentSettingsScan.ruleID, ProtectionCheck.ruleID]
            + SequenceRules.ids
    }

    func testEveryRuleHasAHeadlineInEveryLanguage() throws {
        let ids = try everyRuleID()
        XCTAssertEqual(Set(ids).count, 35)
        for id in ids {
            for language in languages {
                let headline = RuleHeadline.text(forRule: id, language: language) ?? ""
                XCTAssertFalse(headline.isEmpty, "\(id) has no \(language.rawValue) headline")
                XCTAssertLessThanOrEqual(
                    headline.count, RuleHeadline.maxLength, "\(id)/\(language.rawValue): \(headline)")
                XCTAssertFalse(headline.contains(id), "\(id)/\(language.rawValue)")
            }
        }
    }

    func testEveryLocalizedRuleHasAHeadlineAndNoHeadlineIsOrphaned() {
        XCTAssertEqual(Set(RuleHeadline.entries.keys), Set(RuleLocalization.allEntries.keys))
    }

    /// Two warnings with one headline could not be told apart in a notification.
    func testHeadlinesAreDistinctInEachLanguage() {
        for language in languages {
            let all = RuleHeadline.entries.values.compactMap { $0[language] }
            XCTAssertEqual(Set(all).count, all.count, language.rawValue)
        }
    }

    func testNoTurkishLettersLeakIntoOtherLanguages() {
        let turkishOnly = CharacterSet(charactersIn: "ığşİ")
        for (id, texts) in RuleHeadline.entries {
            for language in languages where language != .turkish {
                XCTAssertNil(
                    texts[language]?.rangeOfCharacter(from: turkishOnly),
                    "\(id)/\(language.rawValue)")
            }
        }
    }

    func testAFindingReadsAsItsHeadlineAndTheRuleNameStaysForTechnicalDetails() {
        let hit = RiskHit(ruleId: "R35", severity: .critical, message: "m")
        let turkish = Localizer(language: .turkish)
        XCTAssertEqual(
            EventPresentation.ruleTitle(hit, localizer: turkish),
            "Program kuruldu ve hemen açıldı")
        XCTAssertEqual(
            EventPresentation.technicalTitle(ruleId: "R35", localizer: turkish),
            "Kurulup hemen açıldı")
        let unknown = RiskHit(ruleId: "X9", severity: .warn, message: "m")
        XCTAssertEqual(EventPresentation.ruleTitle(unknown, localizer: turkish), "X9")
    }
}
