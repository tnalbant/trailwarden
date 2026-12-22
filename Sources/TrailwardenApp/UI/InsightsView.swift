// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import AppKit
import SwiftUI
import TrailwardenCore

/// The period every section of the Insights tab answers for.
enum InsightsPeriod: Int, CaseIterable, Identifiable {
    case week = 7
    case month = 30
    case quarter = 90
    /// The models take a number of days, so "all" is a span longer than any index.
    case all = 3650

    var id: Int {
        rawValue
    }

    var label: String {
        self == .all ? L(.rangeAll) : Lf(.daysLeft, [rawValue])
    }
}

/// What the agents did and what it cost, on one page: the report summary, the
/// usage allowance, the token chart, cost by project, the rules that fired and
/// what happened outside the project folder. One period picker drives them all.
struct InsightsView: View {
    @AppStorage(LocalizationStore.defaultsKey) private var language = AppLanguage.system.rawValue
    @ObservedObject var model: AppModel
    /// Owned by the window, outside the views a theme switch rebuilds.
    @ObservedObject var insights: InsightsModel
    @State private var copied = false
    @State private var modeInfoOpen = false

    private var card: ReportCard? {
        insights.page?.card
    }

    /// The period the page on screen answers for: the previous one until the
    /// selected period's first page arrives.
    private var shownPeriod: InsightsPeriod {
        insights.shownPeriod ?? insights.period
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                header
                if let page = insights.page {
                    if page.card.isEmpty {
                        Text(L(.reportEmpty))
                            .font(Tokens.Typography.font(.body))
                            .foregroundStyle(Tokens.Palette.secondary)
                    } else {
                        ReportSummarySection(
                            model: model,
                            card: page.card,
                            donuts: InsightsDonuts(page: page, prices: insights.prices))
                        Hairline()
                    }
                } else {
                    ProgressView()
                        .controlSize(.small)
                }
                VStack(alignment: .leading, spacing: 0) {
                    QuotaCard(
                        databaseURL: model.databaseURL,
                        version: model.indexVersion,
                        snapshot: $insights.quota)
                    BalanceCard(book: model.balanceBook)
                    if let page = insights.page {
                        UsageView(
                            usage: page.usage,
                            period: shownPeriod,
                            prices: insights.prices,
                            priceFileError: insights.priceFileError)
                    }
                }
                if let card, !card.isEmpty {
                    if !card.rules.isEmpty {
                        Hairline()
                        RulesActivitySection(card: card)
                    }
                    if !card.outside.isEmpty {
                        Hairline()
                        OutsideSection(model: model, card: card)
                    }
                    let suggestion = ProtectionCheck.suggestions(from: card.worthALook, agent: .claudeCode)
                    if !suggestion.isEmpty {
                        Hairline()
                        DenySuggestionView(suggestions: suggestion)
                    }
                }
            }
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(minWidth: 720, minHeight: 560)
        .background(Tokens.Palette.paper)
        .foregroundStyle(Tokens.Palette.ink)
        .tint(Tokens.Palette.accentText)
        // A live pass bumps the index version; the model decides whether that
        // is worth a new card yet.
        .task(id: "\(insights.period.rawValue)|\(model.indexVersion)") {
            await insights.refresh(version: model.indexVersion)
        }
        .task(id: model.pricesVersion) { await insights.loadPrices() }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            let shown = shownPeriod
            VStack(alignment: .leading, spacing: 4) {
                Text(shown == .all ? L(.reportTitleAll) : Lf(.reportTitle, [shown.rawValue]))
                    .font(Tokens.Typography.font(.display, weight: .semibold))
                if let card, !card.isEmpty {
                    Text(card.workSummary(localizer: LocalizationStore.current))
                        .font(Tokens.Typography.font(.body))
                        .foregroundStyle(Tokens.Palette.secondary)
                    if let percent = card.unattendedPercent {
                        HStack(spacing: 6) {
                            Text(Lf(.modeUnattendedShare, [percent]))
                                .font(Tokens.Typography.font(.body))
                                .foregroundStyle(Tokens.Palette.secondary)
                            Button {
                                modeInfoOpen.toggle()
                            } label: {
                                Image(systemName: "info.circle")
                                    .foregroundStyle(Tokens.Palette.secondary)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(L(.modeInfoLabel))
                            .help(L(.modeInfoLabel))
                            .popover(isPresented: $modeInfoOpen, arrowEdge: .trailing) {
                                Text(L(.modeUnattendedInfo))
                                    .font(Tokens.Typography.font(.callout))
                                    .textSelection(.enabled)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .frame(width: Tokens.Metrics.scaled(340), alignment: .leading)
                                    .padding(14)
                            }
                        }
                    }
                }
            }
            Spacer()
            if card != nil, insights.isLoading {
                ProgressView()
                    .controlSize(.small)
            }
            Picker(L(.rangePickerLabel), selection: $insights.period) {
                ForEach(InsightsPeriod.allCases) { value in
                    Text(value.label).tag(value)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 290)
            Button {
                copySummary()
            } label: {
                Label(
                    copied ? L(.copied) : L(.reportCopySummary),
                    systemImage: copied ? "checkmark" : "doc.on.doc")
                    .font(Tokens.Typography.font(.body, weight: .medium))
            }
            .disabled(card?.isEmpty ?? true)
            .help(L(.reportSummaryHint))
            .accessibilityHint(L(.reportSummaryHint))
        }
    }

    private func copySummary() {
        guard let card else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(
            card.shareableSummary(localizer: LocalizationStore.current),
            forType: .string)
        copied = true
        Task {
            try? await Task.sleep(for: .seconds(2))
            copied = false
        }
    }
}
