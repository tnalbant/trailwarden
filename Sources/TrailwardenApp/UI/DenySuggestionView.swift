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
    /// Entries whose box the person flipped from its starting state (on, or
    /// off for the ones that also block normal use); kept by entry so a refresh
    /// does not reset them.
    @State private var flipped: Set<String> = []
    @State private var copied = false
    @State private var howOpen = false

    private func isOn(_ suggestion: DenySuggestion) -> Bool {
        !suggestion.blocksNormalUse != flipped.contains(suggestion.entry)
    }

    private var ticked: [DenySuggestion] {
        suggestions.filter(isOn)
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
            get: { isOn(suggestion) },
            set: { _ in
                if flipped.contains(suggestion.entry) {
                    flipped.remove(suggestion.entry)
                } else {
                    flipped.insert(suggestion.entry)
                }
            })) {
                // No text selection here: it would swallow the click that ticks the box.
                VStack(alignment: .leading, spacing: 2) {
                    Text(suggestion.entry)
                        .font(Tokens.Typography.font(.codeSmall))
                    Text(note(for: suggestion))
                        .font(Tokens.Typography.font(.caption))
                        .foregroundStyle(Tokens.Palette.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .toggleStyle(.checkbox)
    }

    private func note(for suggestion: DenySuggestion) -> String {
        let from = suggestion.findings == 1
            ? L(.denySuggestFromOne) : Lf(.denySuggestFrom, [suggestion.findings])
        var parts = [Lf(.denySuggestWhy, [suggestion.prefix]), from]
        if suggestion.blocksNormalUse {
            parts.append(L(.denySuggestBroad))
        }
        return parts.joined(separator: " · ")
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
