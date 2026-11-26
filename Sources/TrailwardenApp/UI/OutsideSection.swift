// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import SwiftUI
import TrailwardenCore

/// Insights › Done outside the project: what agents did beyond the project
/// folder, one plain sentence per kind. A row opens to the commands behind it;
/// each of those opens its session. Draws nothing when there were none.
struct OutsideSection: View {
    @AppStorage(LocalizationStore.defaultsKey) private var language = AppLanguage.system.rawValue
    @ObservedObject var model: AppModel
    @Environment(\.openWindow) private var openWindow
    @EnvironmentObject private var router: DashboardRouter
    let card: ReportCard
    @State private var open: Set<SideEffectKind> = []

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel(text: L(.sideEffectsTitle))
            Text(L(.sideEffectsHint))
                .font(Tokens.Typography.font(.caption))
                .foregroundStyle(Tokens.Palette.secondary)
                .fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 6) {
                ForEach(card.outside) { item in
                    kindRow(item)
                }
            }
        }
    }

    private func kindRow(_ item: ReportCard.OutsideCount) -> some View {
        let localizer = LocalizationStore.current
        let isOpen = open.contains(item.kind)
        return VStack(alignment: .leading, spacing: 6) {
            Button {
                withAnimation(.easeOut(duration: 0.15)) {
                    if isOpen {
                        open.remove(item.kind)
                    } else {
                        open.insert(item.kind)
                    }
                }
            } label: {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: item.kind.symbolName)
                        .accessibilityHidden(true)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(item.kind.isUrgent
                            ? Tokens.Palette.severity(.warn) : Tokens.Palette.secondary)
                        .frame(width: Tokens.Metrics.scaled(20))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.kind.label(localizer))
                            .font(Tokens.Typography.font(.body, weight: .semibold))
                        Text(item.kind.explanation(localizer))
                            .font(Tokens.Typography.font(.caption))
                            .foregroundStyle(Tokens.Palette.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 4)
                    Text("\(item.count)")
                        .font(Tokens.Typography.font(.code, weight: .semibold))
                        .monospacedDigit()
                    Image(systemName: isOpen ? "chevron.up" : "chevron.down")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(Tokens.Palette.tertiary)
                        .padding(.top, 4)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(accessibilityLabel(item, localizer))
            .accessibilityValue(isOpen ? L(.outsideExpanded) : L(.outsideCollapsed))
            .accessibilityHint(L(.outsideToggleHint))
            .accessibilityAddTraits(.isButton)
            if isOpen {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(item.recent) { ref in
                        refRow(ref)
                    }
                }
                .padding(.leading, Tokens.Metrics.scaled(30))
            }
        }
        .padding(.vertical, 6)
        .padding(.horizontal, 10)
        .background(Tokens.Palette.surface)
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    /// Kind, importance (not only colour), sentence and count in one phrase.
    private func accessibilityLabel(_ item: ReportCard.OutsideCount, _ localizer: Localizer) -> String {
        var parts = [item.kind.label(localizer)]
        if item.kind.isUrgent {
            parts.append(L(.outsideFirstLook))
        }
        parts.append(item.kind.explanation(localizer))
        parts.append("\(item.count)")
        return parts.joined(separator: ". ")
    }

    private func refRow(_ ref: ReportCard.OutsideRef) -> some View {
        Button {
            model.openEvent(ref.eventID, in: ref.sessionID)
            router.show(.sessions)
            openWindow(id: "main")
        } label: {
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text("\(ref.agent.displayName) · \(EventFormatting.stamp(ref.ts))")
                        .font(Tokens.Typography.font(.codeSmall))
                        .foregroundStyle(Tokens.Palette.secondary)
                    if let project = ref.project {
                        Text(project)
                            .font(Tokens.Typography.font(.codeSmall))
                            .foregroundStyle(Tokens.Palette.tertiary)
                    }
                }
                Text(ref.summary)
                    .font(Tokens.Typography.font(.code))
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(L(.reportOpen))
    }
}
