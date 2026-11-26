// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import AppKit
import SwiftUI
import TrailwardenCore

/// Insights › Suggested deny list: entries for Claude Code's `permissions.deny`
/// that would have stopped what was flagged, as text with a Copy button.
/// Trailwarden never writes to an agent's settings; the person pastes them.
struct DenySuggestionView: View {
    @AppStorage(LocalizationStore.defaultsKey) private var language = AppLanguage.system.rawValue
    let entries: [String]
    @State private var copied = false

    private struct Line: Identifiable {
        let id: Int
        let text: String
    }

    /// One line per entry, comma-separated the way they are pasted.
    private var lines: [Line] {
        entries.enumerated().map { index, entry in
            Line(id: index, text: "\"\(entry)\"" + (index == entries.count - 1 ? "" : ","))
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                SectionLabel(text: L(.denySuggestTitle))
                Spacer()
                Button(copied ? L(.agentsCopied) : L(.agentsCopy)) {
                    copy()
                }
                .controlSize(.small)
            }
            Text(L(.denySuggestHint))
                .font(Tokens.Typography.font(.caption))
                .foregroundStyle(Tokens.Palette.secondary)
                .fixedSize(horizontal: false, vertical: true)
            ShowMoreList(items: lines, rowSpacing: 2) { line in
                Text(line.text)
                    .font(Tokens.Typography.font(.codeSmall))
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func copy() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(entries.map { "\"\($0)\"" }.joined(separator: ",\n"), forType: .string)
        copied = true
        Task {
            try? await Task.sleep(for: .seconds(1.2))
            copied = false
        }
    }
}
