// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import AppKit
import SwiftUI

/// ⌘K inside the menu bar panel: the app's menu commands do not run while the
/// panel has focus, so the panel carries the shortcut itself.
private struct MenuBarSearchShortcut: ViewModifier {
    @Environment(\.openWindow) private var openWindow
    @ObservedObject var router: DashboardRouter

    func body(content: Content) -> some View {
        content.background {
            Button(L(.paletteMenuItem)) {
                router.showPalette()
                openWindow(id: "main")
                NSApp.activate(ignoringOtherApps: true)
            }
            .keyboardShortcut("k", modifiers: .command)
            .opacity(0)
            .frame(width: 0, height: 0)
            .accessibilityHidden(true)
        }
    }
}

extension View {
    func menuBarSearchShortcut(router: DashboardRouter) -> some View {
        modifier(MenuBarSearchShortcut(router: router))
    }
}
