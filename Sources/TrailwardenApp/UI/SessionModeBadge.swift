// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import SwiftUI

/// A small tag on a session row: how the session ran. Spoken by the row's own
/// accessibility label, so the badge itself is hidden from VoiceOver.
struct SessionModeBadge: View {
    let text: String
    /// Unattended is the one worth noticing; the others stay quiet.
    let isLoud: Bool

    var body: some View {
        Text(text)
            .font(Tokens.Typography.font(.caption, weight: .medium))
            .foregroundStyle(isLoud ? Tokens.Palette.accentText : Tokens.Palette.secondary)
            .lineLimit(1)
            .padding(.horizontal, 5)
            .padding(.vertical, 1)
            .overlay(
                Capsule().stroke(
                    isLoud ? Tokens.Palette.accentText : Tokens.Palette.hairline,
                    lineWidth: Tokens.Metrics.hairline))
            .accessibilityHidden(true)
    }
}
