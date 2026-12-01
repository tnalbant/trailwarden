// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

@testable import TrailwardenCore
import XCTest

/// Every warning belongs to one of six kinds; none is left without one.
final class RuleFamilyTests: XCTestCase {
    private func everyRuleID() throws -> [String] {
        try RuleCatalog.builtIn().map(\.id)
            + [AgentSettingsScan.ruleID, ProtectionCheck.ruleID]
            + SequenceRules.ids
    }

    func testEveryRuleBelongsToExactlyOneShownFamily() throws {
        let ids = try everyRuleID()
        XCTAssertEqual(Set(ids).count, 36)
        for id in ids {
            XCTAssertNotEqual(RuleFamily.of(ruleId: id), .other, "\(id) has no family")
        }
        let listed = RuleFamily.members.values.flatMap(\.self)
        XCTAssertEqual(listed.count, Set(listed).count, "a rule is in two families")
        XCTAssertEqual(Set(listed), Set(ids), "a family names a rule that does not exist")
    }

    func testEveryShownFamilyHasRulesAndOtherHasNone() {
        for family in RuleFamily.shown {
            XCTAssertFalse(RuleFamily.members[family, default: []].isEmpty, family.rawValue)
        }
        XCTAssertNil(RuleFamily.members[.other])
        XCTAssertEqual(RuleFamily.of(ruleId: "X9"), .other)
    }

    func testFamilyNamesAreTranslated() {
        XCTAssertEqual(RuleFamily.deletion.name(Localizer(language: .turkish)), "Silme")
        XCTAssertEqual(
            RuleFamily.software.name(Localizer(language: .english)),
            "Installing and running programs")
    }
}
