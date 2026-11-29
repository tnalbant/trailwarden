// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import SwiftUI
import TrailwardenCore

/// Shows `content` once the index is ready, and a short line until then. The
/// views behind it open the index on the main thread when they appear; built
/// before an upgrade finished, they froze the app while it ran.
struct IndexGate<Content: View>: View {
    @ObservedObject var model: AppModel
    @ViewBuilder var content: () -> Content

    var body: some View {
        if model.indexReady {
            content()
        } else {
            VStack(spacing: Tokens.Metrics.gap) {
                ProgressView()
                    .controlSize(.small)
                Text(L(.preparingIndex))
                    .font(Tokens.Typography.font(.subtitle))
                Text(L(.preparingIndexDetail))
                    .font(Tokens.Typography.font(.callout))
                    .foregroundStyle(Tokens.Palette.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(Tokens.Metrics.gutter * 2)
            .frame(
                minWidth: Tokens.Metrics.panelWidth,
                maxWidth: .infinity,
                minHeight: 200,
                maxHeight: .infinity)
            .background(Tokens.Palette.paper)
            .foregroundStyle(Tokens.Palette.ink)
            .accessibilityElement(children: .combine)
        }
    }
}
