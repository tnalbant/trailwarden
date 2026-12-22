// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import Charts
import SwiftUI
import TrailwardenCore

/// Where the tokens went, per day, per agent and per model. The counts come
/// from the transcripts; the dollars are an estimate at bundled pay-as-you-go
/// API prices, labelled as such, and a model without a price shows none.
struct UsageView: View {
    @AppStorage(LocalizationStore.defaultsKey) private var language = AppLanguage.system.rawValue
    @AppStorage(TechnicalDetails.storageKey) private var technical = false
    @ObservedObject var model: AppModel
    /// The Insights tab's period, in days (it passes a very large number for "all").
    let days: Int
    /// Whether the period is "all", which words the summary line differently.
    let isAllTime: Bool
    /// Kept by the Insights model, so a view rebuild shows the last chart.
    @Binding var dailyByAgent: [DailyAgentTokens]
    @Binding var projectCosts: [ProjectCostSection.Row]

    private var total: Int {
        model.usage.values.reduce(0) { $0.saturatingAdd($1.processed) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            summary
            chart
            Hairline()
            VStack(alignment: .leading, spacing: 0) {
                ProjectCostSection(
                    databaseURL: model.databaseURL,
                    days: days,
                    token: "\(model.indexVersion)|\(model.usageUpdatedAt?.timeIntervalSince1970 ?? 0)",
                    rows: $projectCosts)
                agents
            }
            Hairline()
            models
            Hairline()
            footnote
        }
        .tint(Tokens.Palette.accentText)
        .task(id: days) { await model.loadUsage(days: days) }
        .task(id: "\(days)|\(model.indexVersion)") { await loadDailyByAgent() }
    }

    private func loadDailyByAgent() async {
        let url = model.databaseURL
        let since = Date().addingTimeInterval(-Double(days) * 86400)
        dailyByAgent = await Task.detached(priority: .utility) {
            guard let store = try? EventStore(url: url) else { return [DailyAgentTokens]() }
            return (try? store.dailyTokensByAgent(since: since)) ?? []
        }.value
    }

    /// The colour an agent has in every chart.
    static func color(for agent: Agent) -> Color {
        Tokens.Palette.agent(agent)
    }

    /// True until the first usage load for this window has finished, so the page
    /// does not flash "0 tokens" and "no data" while it waits.
    private var isLoading: Bool {
        model.usageUpdatedAt == nil
    }

    private var loadingIndicator: some View {
        ProgressView()
            .controlSize(.small)
            .accessibilityLabel(L(.dailyTokens))
    }

    @ViewBuilder
    private var summary: some View {
        if isLoading {
            loadingIndicator
        } else {
            summaryContent
        }
    }

    private var summaryContent: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(summaryLine)
                .font(Tokens.Typography.font(.code))
                .foregroundStyle(Tokens.Palette.secondary)
            if model.costEstimate.pricedTokens > 0 {
                Text(Lf(.estimatedCost, [Self.dollars(model.costEstimate.dollars)]))
                    .font(Tokens.Typography.font(.code, weight: .semibold))
                    .foregroundStyle(Tokens.Palette.accentText)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var summaryLine: String {
        let active = Lf(.activeDays, [model.dailyUsage.count])
        return isAllTime
            ? Lf(.usageSummaryAll, [Self.tokens(total), active])
            : Lf(.usageSummary, [days, Self.tokens(total), active])
    }

    private var chart: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel(text: L(.dailyTokens))
            if isLoading {
                loadingIndicator
            } else if model.dailyUsage.isEmpty {
                Text(L(.noTokenData))
                    .font(Tokens.Typography.font(.body))
                    .foregroundStyle(Tokens.Palette.secondary)
            } else {
                DailyTokensChart(rows: dailyByAgent, dayCount: model.dailyUsage.count)
            }
        }
    }

    /// Agents that reported any tokens or context in the period.
    private var shownAgents: [Agent] {
        Agent.allCases.filter { agent in
            guard let totals = model.usage[agent] else { return false }
            return totals.processed > 0 || totals.peakContext > 0
        }
    }

    private var agents: some View {
        VStack(alignment: .leading, spacing: 9) {
            SectionLabel(text: L(.byAgent), trailing: L(.processedTokens))
            ShowMoreList(items: shownAgents, rowSpacing: 9) { agent in
                if let totals = model.usage[agent] {
                    HStack(spacing: 10) {
                        Text(EventFormatting.agentLabel(agent))
                            .font(Tokens.Typography.font(.body, weight: .medium))
                            .fixedSize()
                            .frame(minWidth: Tokens.Metrics.scaled(92), alignment: .leading)
                        GeometryReader { geometry in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Tokens.Palette.hairline)
                                Capsule()
                                    .fill(Tokens.Palette.accent)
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
            if !isLoading, model.usage.values.allSatisfy({ $0.processed == 0 && $0.peakContext == 0 }) {
                Text(L(.noCounterData))
                    .font(Tokens.Typography.font(.callout))
                    .foregroundStyle(Tokens.Palette.secondary)
            }
        }
    }

    private var models: some View {
        VStack(alignment: .leading, spacing: 7) {
            SectionLabel(text: L(.byModel), trailing: L(.apiEquivalent))
            if !isLoading, model.modelUsage.isEmpty {
                Text(L(.noCounterData))
                    .font(Tokens.Typography.font(.callout))
                    .foregroundStyle(Tokens.Palette.secondary)
            }
            ShowMoreList(items: model.modelUsage, rowSpacing: 7) { row in
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(row.model)
                            .font(Tokens.Typography.font(.code, weight: .medium))
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Text(EventFormatting.agentLabel(row.agent))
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
                        .foregroundStyle(model.prices.price(for: row.model) == nil
                            ? Tokens.Palette.secondary : Tokens.Palette.ink)
                        .fixedSize()
                        .frame(minWidth: Tokens.Metrics.scaled(88), alignment: .trailing)
                }
                .help(technical ? breakdown(row.tokens) : "")
            }
            if model.costEstimate.unpricedTokens > 0 {
                Text(Lf(.unpricedNote, [
                    Self.tokens(model.costEstimate.unpricedTokens),
                    Lf(.fromModels, [model.costEstimate.unpricedModels.count])
                ]))
                .font(Tokens.Typography.font(.caption))
                .foregroundStyle(Tokens.Palette.secondary)
            }
        }
    }

    private func priceLabel(_ row: ModelUsage) -> String {
        guard let price = model.prices.price(for: row.model) else { return L(.priceUnknown) }
        if price.isFree {
            return L(.priceFree)
        }
        return Self.dollars(price.cost(of: row.tokens))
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
            Text(Lf(.priceNote, [model.prices.asOf]))
            if model.prices.isStale() {
                Text(L(.pricesStale))
                    .foregroundStyle(Tokens.Palette.accentText)
            }
            if let error = model.priceFileError {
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

    /// $1,234 above a hundred dollars, cents below, and "< $0.01" for crumbs;
    /// the digits follow the app language.
    static func dollars(_ value: Double) -> String {
        let locale = numberLocale
        switch value {
        case 100...:
            return "$" + value.formatted(.number.precision(.fractionLength(0)).locale(locale))
        case 0.01...:
            return "$" + value.formatted(.number.precision(.fractionLength(2)).locale(locale))
        case 0:
            return "$0"
        default:
            return "< $0.01"
        }
    }

    /// 1.2M, 34.5K in the app language ("3,3 Mr", "153,6 Mn" in Turkish). A
    /// language with no short form for thousands gets the grouped number.
    static func tokens(_ value: Int) -> String {
        let locale = numberLocale
        guard value >= 1000 else { return value.formatted(.number.locale(locale)) }
        let compact = Double(value).formatted(
            .number.notation(.compactName).precision(.fractionLength(1)).locale(locale))
        return compact.contains(where: \.isLetter)
            ? compact
            : value.formatted(.number.grouping(.automatic).locale(locale))
    }

    private func share(_ totals: TokenTotals) -> CGFloat {
        guard total > 0 else { return 0 }
        return CGFloat(totals.processed) / CGFloat(total)
    }
}
