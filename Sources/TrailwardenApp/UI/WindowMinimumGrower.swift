// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import AppKit
import SwiftUI

/// Widens the window it sits in when its minimum width grows past the window's
/// current width. `.windowResizability(.contentMinSize)` applies a larger
/// minimum only on the next resize, so after choosing a larger text size the
/// open window stayed narrow and its columns clipped until it was dragged.
struct WindowMinimumGrower: NSViewRepresentable {
    let minWidth: CGFloat

    func makeNSView(context _: Context) -> NSView {
        NSView()
    }

    func updateNSView(_ view: NSView, context _: Context) {
        let minWidth = minWidth
        // The view joins its window after this pass; grow on the next turn.
        DispatchQueue.main.async {
            guard let window = view.window else { return }
            Self.grow(window, to: minWidth)
        }
    }

    static func grow(_ window: NSWindow, to minWidth: CGFloat) {
        var frame = window.frame
        guard frame.width < minWidth else { return }
        let screen = window.screen?.visibleFrame ?? NSScreen.main?.visibleFrame
        let width = min(minWidth, screen?.width ?? minWidth)
        guard width > frame.width else { return }
        frame.size.width = width
        // Keep the window on its screen: shift it left if it would run off.
        if let screen, frame.maxX > screen.maxX {
            frame.origin.x = max(screen.minX, screen.maxX - width)
        }
        window.setFrame(frame, display: true, animate: true)
    }
}
