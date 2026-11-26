// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import SwiftUI
import TrailwardenCore

/// The report's parts, shown inside the Insights tab and, together, as the
/// shareable snapshot. Each one is handed the card it draws.
struct ReportSummarySection: View {
    @AppStorage(LocalizationStore.defaultsKey) private var language = AppLanguage.system.rawValue
    @ObservedObject var model: AppModel
    @Environment(\.openWindow) private var openWindow
    @EnvironmentObject private var router: DashboardRouter
    let card: ReportCard
    /// The Insights tab puts its donut charts between the agents row and the findings.
    var showDonuts = false

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            tiles(card)
            Hairline()
            HStack(alignment: .top, spacing: 28) {
                agents(card)
                    .frame(maxWidth: .infinity, alignment: .leading)
                hotFiles(card)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            Hairline()
            if showDonuts {
                InsightsDonuts(model: model, card: card)
                Hairline()
            }
            findings(card)
        }
    }

    private func criticalTint(_ card: ReportCard) -> Color? {
        card.critical > 0 ? Tokens.Palette.accentText : nil
    }

    private func tiles(_ card: ReportCard) -> some View {
        HStack(spacing: 10) {
            tile(card.commands, L(.reportCommands))
            tile(card.edits, L(.reportEdits))
            tile(card.reads, L(.reportReads))
            tile(card.filesChanged, L(.reportFilesChanged))
            tile(card.critical, L(.severityCritical), tint: criticalTint(card), opens: .critical)
            tile(card.warnings, L(.severityWarning), opens: .warn)
        }
    }

    @ViewBuilder
    private func tile(
        _ value: Int,
        _ label: String,
        tint: Color? = nil,
        opens severity: Severity? = nil) -> some View
    {
        if let severity {
            LinkTile(value: value, label: label, tint: tint) {
                router.showInbox(severity: severity)
            }
            .help(Lf(.tileOpenHelp, [label]))
        } else {
            StatTile(value: value, label: label, tint: tint, highlighted: false)
        }
    }

    private func agents(_ card: ReportCard) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            SectionLabel(text: L(.reportByAgent))
            let top = max(card.agents.map(\.toolCalls).max() ?? 1, 1)
            ShowMoreList(items: card.agents, rowSpacing: 9) { share in
                VStack(alignment: .leading, spacing: 3) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(share.agent.displayName)
                            .font(Tokens.Typography.font(.body, weight: .medium))
                        Spacer()
                        Text("\(share.toolCalls.formatted()) · \(share.sessions) \(L(.sessions))")
                            .font(Tokens.Typography.font(.code))
                            .foregroundStyle(Tokens.Palette.secondary)
                    }
                    GeometryReader { proxy in
                        RoundedRectangle(cornerRadius: 2)
                            .fill(Tokens.Palette.ink.opacity(0.75))
                            .frame(width: max(4, proxy.size.width * CGFloat(share.toolCalls) / CGFloat(top)))
                    }
                    .frame(height: 5)
                }
            }
        }
    }

    private func hotFiles(_ card: ReportCard) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel(text: L(.reportHotFiles))
            ShowMoreList(items: card.hotFiles) { file in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("\(file.changes)")
                        .font(Tokens.Typography.font(.code, weight: .semibold))
                        .fixedSize()
                        .frame(minWidth: Tokens.Metrics.scaled(30), alignment: .trailing)
                    VStack(alignment: .leading, spacing: 1) {
                        Text((file.path as NSString).lastPathComponent)
                            .font(Tokens.Typography.font(.code))
                            .lineLimit(1)
                        Text(ProjectName.display((file.path as NSString).deletingLastPathComponent))
                            .font(Tokens.Typography.font(.codeSmall))
                            .foregroundStyle(Tokens.Palette.tertiary)
                            .lineLimit(1)
                            .truncationMode(.head)
                    }
                    Spacer(minLength: 4)
                    Text(file.agents.map(EventFormatting.agentLabel).joined(separator: " · "))
                        .font(Tokens.Typography.font(.codeSmall))
                        .foregroundStyle(Tokens.Palette.secondary)
                }
            }
        }
    }

    private func findings(_ card: ReportCard) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel(text: L(.reportWorthALook))
            if card.worthALook.isEmpty {
                Text(L(.reportNoFindings))
                    .font(Tokens.Typography.font(.body))
                    .foregroundStyle(Tokens.Palette.secondary)
            }
            ShowMoreList(items: card.worthALook) { event in
                Button {
                    model.openEvent(event.id, in: event.sessionId)
                    router.show(.sessions)
                    openWindow(id: "main")
                } label: {
                    findingRow(event)
                }
                .buttonStyle(.plain)
                .help(L(.reportOpen))
            }
        }
    }

    private func findingRow(_ event: Event) -> some View {
        let worst = event.activeRisk.max { $0.severity < $1.severity }
        let localizer = LocalizationStore.current
        let title = worst
            .flatMap { RuleLocalization.text(forRule: $0.ruleId, language: localizer.language)?.title }
            ?? worst?.ruleId ?? ""
        return HStack(alignment: .firstTextBaseline, spacing: 10) {
            Circle()
                .fill(Tokens.Palette.severity(worst?.severity ?? .info))
                .frame(width: 7, height: 7)
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(title)
                        .font(Tokens.Typography.font(.body, weight: .semibold))
                    Text("\(event.agent.displayName) · \(EventFormatting.stamp(event.ts))")
                        .font(Tokens.Typography.font(.codeSmall))
                        .foregroundStyle(Tokens.Palette.secondary)
                    if let project = ActivityDigest.project(from: event.cwd) {
                        Text(project)
                            .font(Tokens.Typography.font(.codeSmall))
                            .foregroundStyle(Tokens.Palette.tertiary)
                    }
                }
                Text((event.command ?? event.paths.first ?? event.preview ?? "")
                    .replacingOccurrences(of: "\n", with: " ⏎ "))
                    .font(Tokens.Typography.font(.code))
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(Tokens.Palette.tertiary)
        }
        .padding(.vertical, 6)
        .padding(.horizontal, 10)
        .background(Tokens.Palette.surface)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .contentShape(Rectangle())
    }
}

/// One headline number with its label.
private struct StatTile: View {
    let value: Int
    let label: String
    let tint: Color?
    let highlighted: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value.formatted())
                .font(Tokens.Typography.font(.display, weight: .semibold))
                .foregroundStyle(tint ?? Tokens.Palette.ink)
                .monospacedDigit()
            Text(label)
                .font(Tokens.Typography.font(.callout))
                .foregroundStyle(Tokens.Palette.secondary)
                .lineLimit(1)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Tokens.Palette.surface)
        .overlay {
            RoundedRectangle(cornerRadius: Tokens.Metrics.radius)
                .stroke(Tokens.Palette.secondary.opacity(highlighted ? 0.6 : 0))
        }
        .clipShape(RoundedRectangle(cornerRadius: Tokens.Metrics.radius))
    }
}

/// A tile that opens the matching list; it outlines on hover.
private struct LinkTile: View {
    @AppStorage(LocalizationStore.defaultsKey) private var language = AppLanguage.system.rawValue
    let value: Int
    let label: String
    let tint: Color?
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            StatTile(value: value, label: label, tint: tint, highlighted: hovering)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityLabel("\(label), \(value.formatted())")
        .accessibilityHint(L(.tileOpenHint))
    }
}

/// Side effects outside the project folder; draws nothing when there were none.
struct OutsideSection: View {
    @AppStorage(LocalizationStore.defaultsKey) private var language = AppLanguage.system.rawValue
    let card: ReportCard

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel(text: L(.sideEffectsTitle))
            ShowMoreList(items: card.outside) { item in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("\(item.count)")
                        .font(Tokens.Typography.font(.code, weight: .semibold))
                        .fixedSize()
                        .frame(minWidth: Tokens.Metrics.scaled(30), alignment: .trailing)
                    Text(item.kind.label(LocalizationStore.current))
                        .font(Tokens.Typography.font(.body))
                }
            }
        }
    }
}

/// Which rules fired in the period, as chips.
struct RulesActivitySection: View {
    @AppStorage(LocalizationStore.defaultsKey) private var language = AppLanguage.system.rawValue
    let card: ReportCard

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel(text: L(.reportRules))
            let localizer = LocalizationStore.current
            ShowMoreList(
                items: card.rules,
                limit: 12,
                layout: AnyLayout(FlowRow(spacing: 6)))
            { count in
                let title = RuleLocalization.text(forRule: count.ruleId, language: localizer.language)?
                    .title
                    ?? count.ruleId
                HStack(spacing: 4) {
                    Circle()
                        .fill(Tokens.Palette.severity(count.severity))
                        .frame(width: 6, height: 6)
                    Text("\(title) ×\(count.count)")
                        .font(Tokens.Typography.font(.callout))
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Tokens.Palette.surface)
                .clipShape(Capsule())
            }
        }
    }
}

/// Lays chips out left to right and wraps to the next line.
struct FlowRow: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache _: inout ()) -> CGSize {
        let width = proposal.width ?? 600
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x + size.width > width, x > 0 {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: width, height: y + rowHeight)
    }

    func placeSubviews(
        in bounds: CGRect,
        proposal _: ProposedViewSize,
        subviews: Subviews,
        cache _: inout ())
    {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x + size.width > bounds.maxX, x > bounds.minX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

/// The report as one image for sharing (debug snapshot): the same parts the
/// Insights tab shows, without the scroll view an image renderer cannot draw.
struct ReportView: View {
    @AppStorage(LocalizationStore.defaultsKey) private var language = AppLanguage.system.rawValue
    @ObservedObject var model: AppModel
    let card: ReportCard
    let days: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(Lf(.reportTitle, [days]))
                .font(Tokens.Typography.font(.display, weight: .semibold))
            if card.isEmpty {
                Text(L(.reportEmpty))
                    .font(Tokens.Typography.font(.body))
                    .foregroundStyle(Tokens.Palette.secondary)
            } else {
                ReportSummarySection(model: model, card: card)
                if !card.outside.isEmpty {
                    Hairline()
                    OutsideSection(card: card)
                }
                if !card.rules.isEmpty {
                    Hairline()
                    RulesActivitySection(card: card)
                }
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Tokens.Palette.paper)
        .foregroundStyle(Tokens.Palette.ink)
    }
}
