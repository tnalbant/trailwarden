// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import AppKit
import SwiftUI
import TrailwardenCore

/// Insights › "You can have Claude Code block these": entries for Claude Code's
/// `permissions.deny` that would have stopped what was flagged, each with a
/// checkbox, as text with a Copy button for the ticked ones.
/// Trailwarden never writes to an agent's settings; the person pastes them.
struct DenySuggestionView: View {
    @AppStorage(LocalizationStore.defaultsKey) private var language = AppLanguage.system.rawValue
    let suggestions: [DenySuggestion]
    /// Entries the person turned off; everything is on until then, also for
    /// entries that appear after a refresh.
    @State private var off: Set<String> = []
    @State private var copied = false
    @State private var howOpen = false

    private var ticked: [DenySuggestion] {
        suggestions.filter { !off.contains($0.entry) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                SectionLabel(text: L(.denySuggestTitle))
                    .fixedSize()
                Button {
                    howOpen.toggle()
                } label: {
                    Image(systemName: "info.circle")
                        .foregroundStyle(Tokens.Palette.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L(.denySuggestHowTitle))
                .help(L(.denySuggestHowTitle))
                .popover(isPresented: $howOpen, arrowEdge: .trailing) { howPopover }
                Spacer()
                Button(copied ? L(.agentsCopied) : L(.agentsCopy)) {
                    copy()
                }
                .controlSize(.small)
                .disabled(ticked.isEmpty)
            }
            Text(L(.denySuggestHint))
                .font(Tokens.Typography.font(.caption))
                .foregroundStyle(Tokens.Palette.secondary)
                .fixedSize(horizontal: false, vertical: true)
            ShowMoreList(items: suggestions, rowSpacing: 6) { suggestion in
                row(suggestion)
            }
        }
    }

    private func row(_ suggestion: DenySuggestion) -> some View {
        Toggle(isOn: Binding(
            get: { !off.contains(suggestion.entry) },
            set: { isOn in
                if isOn {
                    off.remove(suggestion.entry)
                } else {
                    off.insert(suggestion.entry)
                }
            })) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(suggestion.entry)
                        .font(Tokens.Typography.font(.codeSmall))
                        .textSelection(.enabled)
                    Text(Lf(.denySuggestWhy, [suggestion.prefix]) + " · "
                        + Lf(.denySuggestFrom, [suggestion.findings]))
                        .font(Tokens.Typography.font(.caption))
                        .foregroundStyle(Tokens.Palette.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .toggleStyle(.checkbox)
    }

    private var howPopover: some View {
        Text(L(.denySuggestHowSteps))
            .font(Tokens.Typography.font(.callout))
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
            .frame(width: Tokens.Metrics.scaled(340), alignment: .leading)
            .padding(14)
    }

    private func copy() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(
            ticked.map { "\"\($0.entry)\"" }.joined(separator: ",\n"), forType: .string)
        copied = true
        Task {
            try? await Task.sleep(for: .seconds(1.2))
            copied = false
        }
    }
}
