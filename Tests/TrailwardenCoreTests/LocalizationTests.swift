// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

@testable import TrailwardenCore
import XCTest

/// The translation tables are data, and data goes missing quietly: a key added
/// to English and forgotten in four other languages shows as an English sentence
/// in a German window, which is exactly the kind of thing nobody notices.
final class LocalizationTests: XCTestCase {
    private let languages = AppLanguage.translated

    func testEveryKeyIsTranslatedEverywhere() {
        for language in languages {
            let table = Localizer.table(for: language)
            let missing = UIString.allCases.filter { table[$0] == nil }
            XCTAssertTrue(
                missing.isEmpty,
                "\(language.rawValue) misses \(missing.map(\.rawValue))")
        }
    }

    func testNoTranslationIsBlank() {
        for language in languages {
            let table = Localizer.table(for: language)
            for key in UIString.allCases {
                let value = try? XCTUnwrap(table[key])
                XCTAssertFalse(
                    (value ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                    "\(language.rawValue)/\(key.rawValue) is blank")
            }
        }
    }

    func testFormatSpecifiersMatchEnglish() {
        // A translation that drops a %d crashes String(format:) at runtime, and a
        // translation that adds one prints garbage; the count has to agree.
        for language in languages where language != .english {
            let table = Localizer.table(for: language)
            for key in UIString.allCases {
                // A literal "%%" may move ("%%%d" in Turkish, "%d%%" in English); the
                // arguments themselves must keep their order and type.
                let reference = Self.specifiers(in: UITranslations.english[key] ?? "")
                let translated = Self.specifiers(in: table[key] ?? "")
                XCTAssertEqual(
                    reference.filter { $0 != "%%" }, translated.filter { $0 != "%%" },
                    "\(language.rawValue)/\(key.rawValue) has \(translated) instead of \(reference)")
                XCTAssertEqual(
                    reference.filter { $0 == "%%" }.count, translated.filter { $0 == "%%" }.count,
                    "\(language.rawValue)/\(key.rawValue) has \(translated) instead of \(reference)")
            }
        }
    }

    func testNoTurkishLettersLeakIntoOtherLanguages() {
        // ı, ğ, ş are Turkish-only in practice; a German or French sentence that
        // carries one came from a copy-paste, not a translation.
        let turkishOnly = CharacterSet(charactersIn: "ığşİ")
        for language in languages where language != .turkish {
            let table = Localizer.table(for: language)
            for key in UIString.allCases {
                let value = table[key] ?? ""
                XCTAssertNil(
                    value.rangeOfCharacter(from: turkishOnly),
                    "\(language.rawValue)/\(key.rawValue) still carries Turkish letters: \(value)")
            }
        }
    }

    func testEnglishIsTheFallbackForUnknownKeys() {
        let localizer = Localizer(language: .english)
        XCTAssertEqual(localizer.text(.today), "Today")
        XCTAssertEqual(localizer.format(.eventCount, 3), "3 events")
    }

    func testEveryRuleIsTranslatedInEveryLanguage() throws {
        // Every built-in rule, so a rule added later (R28) cannot ship in one language only.
        let ids = try RuleCatalog.builtIn().map(\.id) + [AgentSettingsScan.ruleID]
        XCTAssertGreaterThanOrEqual(ids.count, 29)
        for id in ids {
            for language in languages {
                let text = RuleLocalization.text(forRule: id, language: language)
                XCTAssertNotNil(text, "\(id) has no \(language.rawValue) text")
                XCTAssertFalse(text?.title.isEmpty ?? true, "\(id)/\(language.rawValue) title")
                XCTAssertFalse(text?.message.isEmpty ?? true, "\(id)/\(language.rawValue) message")
            }
        }
    }

    func testEveryRuleHasAConsequenceInEveryLanguage() throws {
        let rules = try RuleCatalog.builtIn()
        XCTAssertEqual(rules.count, 28)
        for rule in rules {
            XCTAssertFalse((rule.consequence ?? "").isEmpty, "\(rule.id) fallback")
        }
        for id in rules.map(\.id) + [AgentSettingsScan.ruleID] {
            for language in languages {
                let text = try XCTUnwrap(
                    RuleLocalization.text(forRule: id, language: language), "\(id) \(language)")
                XCTAssertFalse(text.consequence.isEmpty, "\(id) \(language)")
                XCTAssertNotEqual(text.consequence, text.title, "\(id) \(language)")
                XCTAssertLessThanOrEqual(text.consequence.count, 60, "\(id) \(language)")
                XCTAssertFalse(text.consequence.contains(id), "\(id) \(language)")
            }
        }
    }

    /// German talks to the reader as "du" everywhere ("öffne", "deine Agenten");
    /// a stray "Sie"/"Ihr" read as a different app. "Sie erscheinen" (they
    /// appear) is fine, so the check looks for the formal possessive and for an
    /// imperative with "Sie".
    func testGermanNeverSwitchesToTheFormalAddress() throws {
        let formal =
            try NSRegularExpression(
                pattern: "\\b(Ihnen|Ihr|Ihre|Ihren|Ihrem|Ihrer|Ihres)\\b|\\b\\p{L}+en Sie\\b")
        func count(_ text: String) -> Int {
            formal.numberOfMatches(in: text, range: NSRange(text.startIndex..., in: text))
        }
        XCTAssertEqual(count("Schalten Sie technische Details ein"), 1)
        XCTAssertEqual(count("Löscht Ihren Home-Ordner"), 1)
        XCTAssertEqual(count("Sie erscheinen, sobald ein Agent Token meldet."), 0)
        var texts = UIString.allCases.compactMap { UITranslations.german[$0] }
        let ids = try RuleCatalog.builtIn().map(\.id) + [AgentSettingsScan.ruleID]
        for id in ids {
            if let rule = RuleLocalization.text(forRule: id, language: .german) {
                texts += [rule.title, rule.message, rule.consequence]
            }
            texts += RuleRecovery.steps(forRule: id, language: .german).map(\.text)
        }
        for text in texts {
            XCTAssertEqual(count(text), 0, text)
        }
    }

    func testRuleTextDiffersBetweenLanguages() {
        // A title copied across languages without translating it is the failure
        // mode this catches: German must not be identical to English for all rules.
        let english = (1 ... 10).compactMap {
            RuleLocalization.text(forRule: "R\($0)", language: .english)?.title
        }
        let german = (1 ... 10).compactMap {
            RuleLocalization.text(forRule: "R\($0)", language: .german)?.title
        }
        XCTAssertEqual(english.count, 10)
        XCTAssertEqual(german.count, 10)
        XCTAssertNotEqual(english, german)
    }

    func testTheCatalogueRulesCarryTranslations() throws {
        // Read the shipped file rather than a copy: this is the one that ends up
        // in the app bundle, and a rule added there must not ship untranslated.
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Sources/TrailwardenCore/Resources/rules.json")
        let rules = try RuleCatalog.load(from: url)
        for rule in rules {
            XCTAssertNotNil(
                RuleLocalization.text(forRule: rule.id, language: .german),
                "\(rule.id) is in rules.json but has no German text")
        }
    }

    func testSystemLanguageResolution() {
        XCTAssertEqual(AppLanguage.resolve(.system, preferred: ["en-US"]), .english)
        XCTAssertEqual(AppLanguage.resolve(.system, preferred: ["de-AT"]), .german)
        XCTAssertEqual(AppLanguage.resolve(.system, preferred: ["tr"]), .turkish)
        XCTAssertEqual(AppLanguage.resolve(.system, preferred: ["es-419"]), .spanish)
        XCTAssertEqual(AppLanguage.resolve(.system, preferred: ["it-IT"]), .italian)
        XCTAssertEqual(AppLanguage.resolve(.system, preferred: ["fr-CA"]), .french)
        XCTAssertEqual(AppLanguage.resolve(.system, preferred: ["pt-BR"]), .english)
        XCTAssertEqual(AppLanguage.resolve(.system, preferred: []), .english)
        XCTAssertEqual(AppLanguage.resolve(.german, preferred: ["tr-TR"]), .german)
    }

    func testStoredChoiceWinsAndRoundTrips() {
        let store = LocalizationStore.defaultsKey
        let previous = UserDefaults.standard.string(forKey: store)
        defer {
            if let previous {
                UserDefaults.standard.set(previous, forKey: store)
            } else {
                UserDefaults.standard.removeObject(forKey: store)
            }
        }

        LocalizationStore.chosen = .french
        XCTAssertEqual(LocalizationStore.chosen, .french)
        XCTAssertEqual(LocalizationStore.current.language, .french)
        XCTAssertEqual(LocalizationStore.current.text(.today), "Aujourd'hui")
    }

    func testSeverityWordsAreLocalised() {
        for language in languages {
            let localizer = Localizer(language: language)
            for severity in [Severity.critical, .warn, .info] {
                XCTAssertFalse(localizer.severity(severity).isEmpty)
            }
        }
    }

    // MARK: - Helper

    func testFileTouchActionsAreTranslated() {
        let actions: [FileTouch.Action] = [.changed, .read, .command]
        for language in languages {
            let localizer = Localizer(language: language)
            for action in actions {
                let label = action.label(localizer)
                XCTAssertFalse(label.isEmpty, "\(language.rawValue)/\(action.rawValue) is empty")
                if language != .english {
                    XCTAssertNotEqual(
                        label, action.rawValue,
                        "\(language.rawValue)/\(action.rawValue) is still the raw value")
                }
            }
        }
    }

    private static func specifiers(in text: String) -> [String] {
        // "%d", "%@", "%.2f" — capture the conversion but not the width/precision.
        var found: [String] = []
        let chars = Array(text)
        var index = 0
        while index < chars.count {
            guard chars[index] == "%" else {
                index += 1
                continue
            }
            var cursor = index + 1
            while cursor < chars.count, "0123456789.-".contains(chars[cursor]) {
                cursor += 1
            }
            if cursor < chars.count {
                found.append("%" + String(chars[cursor]))
            }
            index = cursor + 1
        }
        return found
    }
}
