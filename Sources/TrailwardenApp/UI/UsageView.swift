// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import SwiftUI
import TrailwardenCore

/// Where the tokens went, per day, per agent and per model. The counts come
/// from the transcripts; the dollars are an estimate at bundled pay-as-you-go
/// API prices, labelled as such, and a model without a price shows none.
struct UsageView: View {
    @AppStorage(LocalizationStore.defaultsKey) private var language = AppLanguage.system.rawValue
    @AppStorage(TechnicalDetails.storageKey) private var technical = false
    let usage: UsageReport
    let period: InsightsPeriod
    let prices: PriceTable
    let priceFileError: String?

    var body: some View {
        let cost = prices.estimate(usage.byModel)
        VStack(alignment: .leading, spacing: 18) {
            summary(cost)
            chart
            Hairline()
            projects
            agents
            Hairline()
            models(cost)
            Hairline()
            footnote
        }
        .tint(Tokens.Palette.accentText)
    }

    private func summary(_ cost: CostEstimate) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(summaryLine)
                .font(Tokens.Typography.font(.code))
                .foregroundStyle(Tokens.Palette.secondary)
            if cost.pricedTokens > 0 {
                Text(Lf(.estimatedCost, [Self.dollars(cost.dollars)]))
                    .font(Tokens.Typography.font(.code, weight: .semibold))
                    .foregroundStyle(Tokens.Palette.accentText)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var summaryLine: String {
        let active = Lf(.activeDays, [usage.activeDays])
        return period == .all
            ? Lf(.usageSummaryAll, [Self.tokens(usage.total), active])
            : Lf(.usageSummary, [period.rawValue, Self.tokens(usage.total), active])
    }

    private var chart: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel(text: L(.dailyTokens))
            if usage.daily.isEmpty {
                Text(L(.noTokenData))
                    .font(Tokens.Typography.font(.body))
                    .foregroundStyle(Tokens.Palette.secondary)
            } else {
                DailyTokensChart(usage: usage)
            }
        }
    }

    private struct ProjectRow: Identifiable {
        let id: String
        let name: String
        let dollars: Double
    }

    private var projectRows: [ProjectRow] {
        let costs = prices.costByProject(usage.byProject)
        let names = ProjectFolders.labels(for: costs.map(\.folder))
        return costs
            .map { ProjectRow(id: $0.folder, name: names[$0.folder] ?? $0.folder, dollars: $0.dollars) }
    }

    /// The estimated API-equivalent cost per project, most expensive first.
    @ViewBuilder private var projects: some View {
        let rows = projectRows
        if !rows.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                SectionLabel(text: L(.costByProject), trailing: L(.apiEquivalent))
                ShowMoreList(items: rows, rowSpacing: 6) { row in
                    HStack {
                        Text(row.name)
                            .font(Tokens.Typography.font(.body, weight: .medium))
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .help(ProjectName.display(row.id))
                        Spacer(minLength: 8)
                        Text(Self.dollars(row.dollars))
                            .font(Tokens.Typography.font(.code, weight: .semibold))
                            .fixedSize()
                    }
                }
            }
            Hairline()
        }
    }

    private var agents: some View {
        VStack(alignment: .leading, spacing: 9) {
            SectionLabel(text: L(.byAgent), trailing: L(.processedTokens))
            ShowMoreList(items: usage.agents, rowSpacing: 9) { agent in
                if let totals = usage.byAgent[agent] {
                    HStack(spacing: 10) {
                        Text(agent.displayName)
                            .font(Tokens.Typography.font(.body, weight: .medium))
                            .fixedSize()
                            .frame(minWidth: Tokens.Metrics.scaled(92), alignment: .leading)
                        GeometryReader { geometry in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Tokens.Palette.hairline)
                                Capsule()
                                    .fill(Tokens.Palette.agent(agent))
                                    .frame(width: max(3, geometry.size.width * share(totals)))
                            }
                        }
                        .frame(height: 6)
                        Text(Self.tokens(totals.processed))
                            .font(Tokens.Typography.font(.code))
                            .fixedSize()
                            .frame(minWidth: Tokens.Metrics.scaled(96), alignment: .trailing)
                        if technical {
                            Text(Lf(.counterCount, [totals.events]))
                                .font(Tokens.Typography.font(.caption))
                                .foregroundStyle(Tokens.Palette.secondary)
                                .fixedSize()
                                .frame(minWidth: Tokens.Metrics.scaled(72), alignment: .trailing)
                        }
                    }
                }
            }
            if usage.agents.isEmpty {
                Text(L(.noCounterData))
                    .font(Tokens.Typography.font(.callout))
                    .foregroundStyle(Tokens.Palette.secondary)
            }
        }
    }

    private func models(_ cost: CostEstimate) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            SectionLabel(text: L(.byModel), trailing: L(.apiEquivalent))
            if usage.byModel.isEmpty {
                Text(L(.noCounterData))
                    .font(Tokens.Typography.font(.callout))
                    .foregroundStyle(Tokens.Palette.secondary)
            }
            ShowMoreList(items: usage.byModel, rowSpacing: 7) { row in
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(row.model)
                            .font(Tokens.Typography.font(.code, weight: .medium))
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Text(row.agent.displayName)
                            .font(Tokens.Typography.font(.caption))
                            .foregroundStyle(Tokens.Palette.secondary)
                    }
                    Spacer(minLength: 8)
                    Text(Self.tokens(row.tokens.processed))
                        .font(Tokens.Typography.font(.code))
                        .fixedSize()
                        .frame(minWidth: Tokens.Metrics.scaled(80), alignment: .trailing)
                    Text(priceLabel(row))
                        .font(Tokens.Typography.font(.code, weight: .semibold))
                        .foregroundStyle(prices.price(for: row.model) == nil
                            ? Tokens.Palette.secondary : Tokens.Palette.ink)
                        .fixedSize()
                        .frame(minWidth: Tokens.Metrics.scaled(88), alignment: .trailing)
                }
                .help(technical ? breakdown(row.tokens) : "")
            }
            if cost.unpricedTokens > 0 {
                Text(Lf(.unpricedNote, [
                    Self.tokens(cost.unpricedTokens),
                    Lf(.fromModels, [cost.unpricedModels.count])
                ]))
                .font(Tokens.Typography.font(.caption))
                .foregroundStyle(Tokens.Palette.secondary)
            }
        }
    }

    private func priceLabel(_ row: ModelUsage) -> String {
        guard let dollars = prices.cost(of: row) else { return L(.priceUnknown) }
        if dollars == 0, prices.price(for: row.model)?.isFree == true {
            return L(.priceFree)
        }
        return Self.dollars(dollars)
    }

    /// The split behind a row, on hover: where the tokens (and the money) went.
    private func breakdown(_ tokens: TokenCount) -> String {
        [
            "\(L(.tokenInput)) \(Self.tokens(tokens.input))",
            "\(L(.tokenCacheRead)) \(Self.tokens(tokens.cacheRead))",
            "\(L(.tokenCacheWrite)) \(Self.tokens(tokens.cacheWrite))",
            "\(L(.tokenOutput)) \(Self.tokens(tokens.output))",
            tokens.reasoning > 0 ? "\(L(.tokenReasoning)) \(Self.tokens(tokens.reasoning))" : nil
        ].compactMap(\.self).joined(separator: " · ")
    }

    @State private var noteOpen = false

    private var footnote: some View {
        HStack(spacing: 6) {
            SectionLabel(text: L(.noteTitle))
                .fixedSize()
            Button {
                noteOpen.toggle()
            } label: {
                Image(systemName: "info.circle")
                    .foregroundStyle(Tokens.Palette.secondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L(.noteTitle))
            .accessibilityHint(L(.noteHint))
            .help(L(.noteTitle))
            .popover(isPresented: $noteOpen, arrowEdge: .trailing) { notePopover }
            Spacer(minLength: 0)
        }
    }

    private var notePopover: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L(.usageNote))
            Text(Lf(.priceNote, [prices.asOf]))
            if prices.isStale() {
                Text(L(.pricesStale))
                    .foregroundStyle(Tokens.Palette.accentText)
            }
            if let error = priceFileError {
                Text(Lf(.priceFileError, [error]))
                    .foregroundStyle(Tokens.Palette.accentText)
            }
        }
        .font(Tokens.Typography.font(.callout))
        .textSelection(.enabled)
        .fixedSize(horizontal: false, vertical: true)
        .frame(width: Tokens.Metrics.scaled(380), alignment: .leading)
        .padding(14)
    }

    /// The locale numbers are written in: the app's language, not the Mac's.
    private static var numberLocale: Locale {
        LocalizationStore.current.locale
    }

    static func dollars(_ value: Double) -> String {
        NumberText.dollars(value, locale: numberLocale)
    }

    static func tokens(_ value: Int, rounded: Bool = false) -> String {
        NumberText.tokens(value, locale: numberLocale, rounded: rounded)
    }

    private func share(_ totals: TokenTotals) -> CGFloat {
        guard usage.total > 0 else { return 0 }
        return CGFloat(totals.processed) / CGFloat(usage.total)
    }
}
