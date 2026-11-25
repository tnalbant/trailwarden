// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import SwiftUI
import TrailwardenCore

/// The sentences a turn is read as: "N actions (3 edits, 6 commands, 1 ⚠︎)".
enum TurnText {
    /// The first non-empty line of a message, trimmed.
    static func firstLine(_ event: Event?) -> String {
        guard let text = event?.preview else { return "" }
        return text
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .first { !$0.isEmpty } ?? ""
    }

    private static func count(_ n: Int, one: UIString, many: UIString) -> String {
        n == 1 ? L(one) : Lf(many, [n])
    }

    /// `spoken` writes findings out for VoiceOver instead of the ⚠︎ mark.
    static func summary(_ summary: TurnSummary, spoken: Bool = false) -> String {
        guard summary.total > 0 else { return "" }
        var parts: [String] = []
        if summary.edits > 0 {
            parts.append(count(
                summary.edits,
                one: .changedFileEditOne,
                many: .changedFileEdits))
        }
        if summary.commands > 0 {
            parts.append(count(
                summary.commands,
                one: .turnCommandOne,
                many: .turnCommands))
        }
        if summary.reads > 0 {
            parts.append(count(summary.reads, one: .turnReadOne, many: .turnReads))
        }
        if summary.findings > 0 {
            parts.append(spoken
                ? count(summary.findings, one: .turnFindingOne, many: .turnFindings)
                : "\(summary.findings) \u{26A0}\u{FE0E}")
        }
        let head = count(summary.total, one: .turnActionOne, many: .turnActions)
        return parts.isEmpty ? head : "\(head) (\(parts.joined(separator: ", ")))"
    }
}

/// One turn of a session: what was asked, a collapsed line for what the agent
/// did, and what it said at the end. Expanding the actions shows the ordinary
/// event rows.
struct TurnView: View {
    @AppStorage(LocalizationStore.defaultsKey) private var language = AppLanguage.system.rawValue
    let turn: Turn
    let expanded: Bool
    let selectedID: String?
    let onToggle: () -> Void
    let onSelect: (Event) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let prompt = turn.prompt {
                messageRow(label: .turnYou, event: prompt)
            } else {
                Text(L(.turnNoPrompt))
                    .font(Tokens.Typography.font(.caption, weight: .medium))
                    .foregroundStyle(Tokens.Palette.secondary)
                    .padding(.horizontal, 16)
                    .padding(.top, 10)
            }
            if !turn.actions.isEmpty {
                actionsRow
                if expanded {
                    ForEach(turn.actions) { event in
                        EventRowView(event: event, selected: selectedID == event.id)
                            .id(event.id)
                            .padding(.leading, 12)
                            .onTapGesture { onSelect(event) }
                            .accessibilityAddTraits(selectedID == event
                                .id ? [.isButton, .isSelected] : .isButton)
                        Hairline().padding(.leading, 12)
                    }
                }
            }
            if let reply = turn.reply {
                messageRow(label: .turnAgent, event: reply)
            }
        }
        .padding(.bottom, 6)
    }

    private func messageRow(label: UIString, event: Event) -> some View {
        let text = TurnText.firstLine(event)
        let selected = selectedID == event.id
        return HStack(alignment: .top, spacing: 6) {
            Text("\(L(label)):")
                .font(Tokens.Typography.font(.body, weight: .medium))
                .foregroundStyle(label == .turnYou ? Tokens.Palette.accentText : Tokens.Palette.secondary)
                .fixedSize()
            Text(text)
                .font(Tokens.Typography.font(.body))
                .lineLimit(2)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
        .background(selected ? Tokens.Palette.surface : Color.clear)
        .contentShape(Rectangle())
        .id(event.id)
        .onTapGesture { onSelect(event) }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(L(label)): \(text)")
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }

    private var actionsRow: some View {
        let visible = TurnText.summary(turn.summary)
        let spoken = TurnText.summary(turn.summary, spoken: true)
        let fallback = expanded ? L(.turnCollapse) : L(.turnExpand)
        return Button(action: onToggle) {
            HStack(spacing: 6) {
                Image(systemName: expanded ? "chevron.down" : "chevron.right")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(Tokens.Palette.secondary)
                    .frame(width: 10)
                    .accessibilityHidden(true)
                Text(visible.isEmpty ? fallback : visible)
                    .font(Tokens.Typography.font(.callout))
                    .foregroundStyle(turn.summary.findings > 0 ? Tokens.Palette.accentText : Tokens.Palette
                        .secondary)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 5)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(spoken.isEmpty ? fallback : spoken)
        .accessibilityHint(expanded ? L(.turnCollapse) : L(.turnExpand))
        .accessibilityValue(expanded ? L(.selected) : "")
    }
}
