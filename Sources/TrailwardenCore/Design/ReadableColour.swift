// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import Foundation

/// The macOS theme takes its colours from the system, and the system accent can
/// be yellow: as text on a white window that reads at about 1.4:1. These helpers
/// keep the system's hue and move only its lightness until it reads.
public extension PaletteSpec {
    /// Text roles whose macOS colour is a hue (accent, red, orange, blue, green)
    /// rather than a label colour, so the system gives no contrast promise as text.
    static let macOSTintedTextRoles: Set<PaletteRole> = [
        .accentText,
        .severityCritical, .severityWarn, .severityInfo,
        .diffAddition, .diffRemoval
    ]

    /// `colour` as-is when it already reads at `target` on every background;
    /// otherwise the least mix towards black or white (whichever reads better on
    /// these backgrounds) that does. The result is opaque.
    static func readable(_ colour: RGBA, on backgrounds: [RGBA], target: Double = 4.5) -> RGBA {
        let opaque = RGBA(red: colour.red, green: colour.green, blue: colour.blue)
        guard !backgrounds.isEmpty, worstContrast(opaque, on: backgrounds) < target else { return opaque }
        let black = RGBA(red: 0, green: 0, blue: 0)
        let white = RGBA(red: 1, green: 1, blue: 1)
        let darker = worstContrast(black, on: backgrounds) >= worstContrast(white, on: backgrounds)
        let end = darker ? black : white
        // Contrast grows monotonically with the mix on one side of the page, so
        // a bisection finds the smallest change that is enough.
        var low = 0.0
        var high = 1.0
        for _ in 0 ..< 24 {
            let middle = (low + high) / 2
            if worstContrast(mix(opaque, end, middle), on: backgrounds) >= target {
                high = middle
            } else {
                low = middle
            }
        }
        return mix(opaque, end, high)
    }

    /// Black or white, whichever reads better on `fill`.
    static func textOn(_ fill: RGBA) -> RGBA {
        let black = RGBA(red: 0, green: 0, blue: 0)
        let white = RGBA(red: 1, green: 1, blue: 1)
        return contrast(black, on: fill) >= contrast(white, on: fill) ? black : white
    }

    private static func worstContrast(_ colour: RGBA, on backgrounds: [RGBA]) -> Double {
        backgrounds.map { contrast(colour, on: $0) }.min() ?? 21
    }

    private static func mix(_ from: RGBA, _ toward: RGBA, _ amount: Double) -> RGBA {
        RGBA(
            red: from.red + (toward.red - from.red) * amount,
            green: from.green + (toward.green - from.green) * amount,
            blue: from.blue + (toward.blue - from.blue) * amount)
    }
}
