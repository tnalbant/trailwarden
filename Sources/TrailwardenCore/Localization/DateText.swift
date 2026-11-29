// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import Foundation

/// Dates written in the interface language. SwiftUI's and Foundation's own
/// date styles follow the Mac's language, so an English window on a Turkish
/// Mac said "22 Eki" on a chart axis or "28 Kas 2026 14:05" next to a quota.
/// Every date the app shows goes through here with the interface locale.
public enum DateText {
    /// "Nov 22", "22. Nov.", "22 Kas": a chart axis day.
    public static func axisDay(_ date: Date, locale: Locale) -> String {
        date.formatted(.dateTime.day().month(.abbreviated).locale(locale))
    }

    /// "Nov 22, 2026", "22 Kas 2026".
    public static func date(_ date: Date, locale: Locale) -> String {
        date.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted).locale(locale))
    }

    /// "Nov 22, 2026 at 2:05 PM", "22 Kas 2026 14:05".
    public static func dateTime(_ date: Date, locale: Locale) -> String {
        date.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened).locale(locale))
    }
}
