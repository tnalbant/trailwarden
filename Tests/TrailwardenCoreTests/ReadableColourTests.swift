// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

@testable import TrailwardenCore
import XCTest

/// The macOS theme draws text in the system's hues. Every accent a reader can
/// pick in System Settings, and the system reds, oranges, blues and greens, must
/// read at 4.5:1 once `readable` has had them.
final class ReadableColourTests: XCTestCase {
    /// System Settings' accents and the system hues, near their AppKit values.
    private let lightHues: [(String, UInt32)] = [
        ("blue", 0x007AFF), ("purple", 0x953D96), ("pink", 0xF74F9E), ("red", 0xE0383E),
        ("orange", 0xF7821B), ("yellow", 0xFFC600), ("green", 0x62BA46), ("graphite", 0x989898),
        ("systemRed", 0xFF3B30), ("systemOrange", 0xFF9500), ("systemGreen", 0x34C759)
    ]
    private let darkHues: [(String, UInt32)] = [
        ("blue", 0x0A84FF), ("purple", 0xA550A7), ("pink", 0xF74F9E), ("red", 0xFF453A),
        ("orange", 0xFF9F0A), ("yellow", 0xFFD60A), ("green", 0x30D158), ("graphite", 0x8C8C8C),
        ("systemRed", 0xFF453A), ("systemOrange", 0xFF9F0A), ("systemGreen", 0x30D158)
    ]
    /// Control and window backgrounds, the two grounds text sits on.
    private let lightGrounds = [RGBA(hex: 0xFFFFFF), RGBA(hex: 0xECECEC)]
    private let darkGrounds = [RGBA(hex: 0x1E1E1E), RGBA(hex: 0x323232)]

    private var modes: [(name: String, hues: [(String, UInt32)], grounds: [RGBA])] {
        [("light", lightHues, lightGrounds), ("dark", darkHues, darkGrounds)]
    }

    func testEverySystemHueReadsAsText() {
        for mode in modes {
            for (name, hex) in mode.hues {
                let text = PaletteSpec.readable(RGBA(hex: hex), on: mode.grounds)
                for ground in mode.grounds {
                    let ratio = PaletteSpec.contrast(text, on: ground)
                    XCTAssertGreaterThanOrEqual(ratio, 4.5, "\(name) in \(mode.name) is \(ratio)")
                }
            }
        }
    }

    /// The finding that started this: yellow on a white window.
    func testYellowAccentIsDarkenedAndStaysYellow() {
        let yellow = RGBA(hex: 0xFFC600)
        XCTAssertLessThan(PaletteSpec.contrast(yellow, on: RGBA(hex: 0xFFFFFF)), 1.7)
        let text = PaletteSpec.readable(yellow, on: lightGrounds)
        XCTAssertGreaterThanOrEqual(PaletteSpec.contrast(text, on: RGBA(hex: 0xECECEC)), 4.5)
        // Mixed towards black, so the hue is the same: red ≥ green > blue.
        XCTAssertGreaterThanOrEqual(text.red, text.green)
        XCTAssertGreaterThan(text.green, text.blue)
        XCTAssertLessThan(text.red, yellow.red)
    }

    /// A dark ground lightens instead of darkening.
    func testDarkGroundsLighten() {
        let blue = RGBA(hex: 0x3A3AFF)
        let text = PaletteSpec.readable(blue, on: darkGrounds)
        XCTAssertGreaterThan(text.red, blue.red)
        XCTAssertGreaterThan(text.green, blue.green)
    }

    /// The change is the smallest that is enough, and nothing for a colour
    /// that already reads.
    func testReadableColoursAreLeftAlone() {
        let terracotta = RGBA(hex: 0xB8431F)
        let grounds = [RGBA(hex: 0xFAF7F2), RGBA(hex: 0xF2ECE3)]
        XCTAssertEqual(PaletteSpec.readable(terracotta, on: grounds), terracotta)
        let blue = PaletteSpec.readable(RGBA(hex: 0x007AFF), on: lightGrounds)
        XCTAssertLessThan(PaletteSpec.contrast(blue, on: RGBA(hex: 0xECECEC)), 4.6)
    }

    /// The Start button puts text on the accent: black or white, whichever reads.
    func testTextOnTheReadableAccentReads() {
        for mode in modes {
            for (name, hex) in mode.hues {
                let fill = PaletteSpec.readable(RGBA(hex: hex), on: mode.grounds)
                let ratio = PaletteSpec.contrast(PaletteSpec.textOn(fill), on: fill)
                XCTAssertGreaterThanOrEqual(ratio, 4.5, "text on \(name) in \(mode.name) is \(ratio)")
            }
        }
    }

    func testTintedRolesAreTextRoles() {
        XCTAssertTrue(PaletteSpec.macOSTintedTextRoles.isSubset(of: Set(PaletteRole.textRoles)))
        XCTAssertTrue(PaletteSpec.macOSTintedTextRoles.contains(.accentText))
        XCTAssertFalse(PaletteSpec.macOSTintedTextRoles.contains(.accent))
    }
}
