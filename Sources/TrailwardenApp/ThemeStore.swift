// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import AppKit
import TrailwardenCore

/// The chosen theme, and the AppKit colour behind each system colour name.
enum ThemeStore {
    /// Read at draw time; views refresh through `@AppStorage(Theme.storageKey)`.
    static var current: Theme {
        Theme.resolve(stored: UserDefaults.standard.string(forKey: Theme.storageKey))
    }

    static func nsColor(_ name: SystemColorName) -> NSColor {
        switch name {
        case .windowBackground: .windowBackgroundColor
        case .controlBackground: .controlBackgroundColor
        case .label: .labelColor
        case .secondaryLabel: .secondaryLabelColor
        case .separator: .separatorColor
        case .controlAccent: .controlAccentColor
        case .selectedContentBackground: .selectedContentBackgroundColor
        case .systemRed: .systemRed
        case .systemOrange: .systemOrange
        case .systemBlue: .systemBlue
        case .systemGreen: .systemGreen
        }
    }

    static func label(_ theme: Theme) -> String {
        let localizer = LocalizationStore.current
        switch theme {
        case .paper: return localizer.text(.themePaper)
        case .macOS: return localizer.text(.themeMacOS)
        }
    }
}
