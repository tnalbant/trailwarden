// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

@testable import TrailwardenCore
import XCTest

final class ThemeTests: XCTestCase {
    func testEveryRoleHasAMacOSMapping() {
        for role in PaletteRole.allCases {
            XCTAssertNotNil(PaletteSpec.macOSRoles[role], "\(role) has no system colour")
        }
        XCTAssertEqual(PaletteSpec.macOSRoles.count, PaletteRole.allCases.count)
    }

    func testTertiaryUsesSecondaryLabel() {
        XCTAssertEqual(PaletteSpec.macOSRoles[.tertiary], .secondaryLabel)
        XCTAssertEqual(PaletteSpec.macOSRoles[.secondary], .secondaryLabel)
    }

    func testMappingFollowsTheSpec() {
        XCTAssertEqual(PaletteSpec.macOSRoles[.paper], .windowBackground)
        XCTAssertEqual(PaletteSpec.macOSRoles[.surface], .controlBackground)
        XCTAssertEqual(PaletteSpec.macOSRoles[.ink], .label)
        XCTAssertEqual(PaletteSpec.macOSRoles[.hairline], .separator)
        XCTAssertEqual(PaletteSpec.macOSRoles[.accent], .controlAccent)
        XCTAssertEqual(PaletteSpec.macOSRoles[.accentText], .controlAccent)
        XCTAssertEqual(PaletteSpec.macOSRoles[.selection], .selectedContentBackground)
        XCTAssertEqual(PaletteSpec.macOSRoles[.severityCritical], .systemRed)
        XCTAssertEqual(PaletteSpec.macOSRoles[.severityWarn], .systemOrange)
        XCTAssertEqual(PaletteSpec.macOSRoles[.severityInfo], .systemBlue)
        XCTAssertEqual(PaletteSpec.macOSRoles[.diffAddition], .systemGreen)
        XCTAssertEqual(PaletteSpec.macOSRoles[.diffRemoval], .systemRed)
    }

    func testUnknownStoredThemeIsPaper() {
        XCTAssertEqual(Theme.resolve(stored: nil), .paper)
        XCTAssertEqual(Theme.resolve(stored: "neon"), .paper)
        XCTAssertEqual(Theme.resolve(stored: ""), .paper)
        XCTAssertEqual(Theme.resolve(stored: "macOS"), .macOS)
        XCTAssertEqual(Theme.resolve(stored: "paper"), .paper)
    }
}
