// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import Foundation

/// Token counts, dollars and shares the way the language of the app writes them,
/// not the way of the Mac.
public enum NumberText {
    /// "3.3B", "153.6M", "98.1K"; in Turkish "3,3 Mr", "153,6 Mn", "98,1 bin". A
    /// language with no short form for thousands gets the grouped number.
    /// `rounded` drops a zero after the point, for the marks of a chart axis.
    public static func tokens(_ value: Int, locale: Locale, rounded: Bool = false) -> String {
        guard value >= 1000 else { return value.formatted(.number.locale(locale)) }
        let digits: NumberFormatStyleConfiguration.Precision = rounded
            ? .fractionLength(0 ... 1) : .fractionLength(1)
        var compact = Double(value).formatted(
            .number.notation(.compactName).precision(digits).locale(locale))
        guard compact.contains(where: \.isLetter) else {
            return value.formatted(.number.grouping(.automatic).locale(locale))
        }
        // The system shortens "bin" to "B", which reads as a billion next to "Mr".
        if locale.language.languageCode == .turkish, compact.hasSuffix("B") {
            compact = compact.dropLast() + "bin"
        }
        return compact
    }

    /// $1,234 from a hundred dollars on, cents below, and "< $0.01" for crumbs.
    public static func dollars(_ value: Double, locale: Locale) -> String {
        func amount(_ value: Double, _ digits: Int) -> String {
            "$" + value.formatted(.number.precision(.fractionLength(digits)).locale(locale))
        }
        switch value {
        case 100...: return amount(value, 0)
        case 0.01...: return amount(value, 2)
        case 0: return "$0"
        default: return "< " + amount(0.01, 2)
        }
    }

    /// An amount of money to the cent, in the currency it is held in.
    public static func money(_ value: Double, currency: String, locale: Locale) -> String {
        value.formatted(.currency(code: currency).locale(locale))
    }

    /// "45%", "%45" in Turkish; "<1%" for a part that would round to nothing.
    public static func share(_ part: Double, of whole: Double, locale: Locale) -> String {
        guard whole > 0 else { return "" }
        let style = FloatingPointFormatStyle<Double>.Percent(locale: locale).precision(.fractionLength(0))
        return part / whole < 0.005 ? "<" + 0.01.formatted(style) : (part / whole).formatted(style)
    }
}
