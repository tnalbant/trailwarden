// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import AppKit
import SwiftUI
import TrailwardenCore

/// "What now?": plain steps after a finding, some with a command to copy.
/// Trailwarden never runs a command; the only action here is Copy.
struct RecoveryCardView: View {
    @AppStorage(LocalizationStore.defaultsKey) private var language = AppLanguage.system.rawValue
    let steps: [RecoveryStep]
    @State private var copied: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel(text: L(.whatNow))
            ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                VStack(alignment: .leading, spacing: 4) {
                    Text(numbered(index, step))
                        .font(Tokens.Typography.font(.callout))
                        .fixedSize(horizontal: false, vertical: true)
                    if let command = step.command {
                        commandRow(index: index, command: command)
                    }
                }
                .accessibilityElement(children: .contain)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Tokens.Palette.surface.opacity(0.6))
        .clipShape(RoundedRectangle(cornerRadius: Tokens.Metrics.radius))
    }

    private func numbered(_ index: Int, _ step: RecoveryStep) -> String {
        String(index + 1) + ". " + step.text
    }

    private func commandRow(index: Int, command: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(command)
                .font(Tokens.Typography.font(.codeSmall))
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 6)
            Button {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(command, forType: .string)
                copied = index
                Task {
                    try? await Task.sleep(for: .seconds(1.2))
                    if copied == index {
                        copied = nil
                    }
                }
            } label: {
                Text(copied == index ? L(.copied) : L(.copy))
                    .font(Tokens.Typography.font(.caption, weight: .medium))
                    .foregroundStyle(Tokens.Palette.accentText)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Lf(.copyCommandAccessibility, [command]))
        }
        .padding(.leading, 16)
    }
}
