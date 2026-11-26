// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import Charts
import SwiftUI
import TrailwardenCore

/// Three donuts side by side: tokens by agent, cost at API prices by agent and
/// triggered rules by severity. Where three across do not fit (a narrow window,
/// a larger text size) they stack.
struct InsightsDonuts: View {
    @AppStorage(LocalizationStore.defaultsKey) private var language = AppLanguage.system.rawValue
    @ObservedObject var model: AppModel
    /// The report card on screen; `nil` while the first one loads.
    let card: ReportCard?

    var body: some View {
        let tokens = tokenSlices
        let cost = costSlices
        let rules = ruleSlices
        let minimum = Tokens.Metrics.scaled(230)
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: 14) {
                donut(
                    L(.chartTokensByAgent),
                    tokens,
                    total: { UsageView.tokens(Int($0)) },
                    empty: L(.noCounterData))
                    .frame(minWidth: minimum, maxWidth: .infinity)
                donut(L(.chartCostByAgent), cost, total: { UsageView.dollars($0) }, empty: L(.noCounterData))
                    .frame(minWidth: minimum, maxWidth: .infinity)
                rulesDonut(rules, minimum: minimum)
            }
            VStack(alignment: .leading, spacing: 18) {
                donut(
                    L(.chartTokensByAgent),
                    tokens,
                    total: { UsageView.tokens(Int($0)) },
                    empty: L(.noCounterData))
                donut(L(.chartCostByAgent), cost, total: { UsageView.dollars($0) }, empty: L(.noCounterData))
                rulesDonut(rules, minimum: 0)
            }
        }
    }

    private func rulesDonut(_ slices: [DonutSlice], minimum: CGFloat) -> some View {
        DonutCard(
            title: L(.chartRulesBySeverity),
            slices: slices,
            total: { Int($0).formatted() },
            value: { Int($0).formatted() },
            empty: L(.reportNoFindings),
            isLoading: card == nil)
            .frame(minWidth: minimum, maxWidth: .infinity)
    }

    private func donut(
        _ title: String,
        _ slices: [DonutSlice],
        total: @escaping (Double) -> String,
        empty: String) -> some View
    {
        DonutCard(title: title, slices: slices, total: total, value: total, empty: empty, isLoading: false)
    }

    private var tokenSlices: [DonutSlice] {
        Agent.allCases.compactMap { agent in
            guard let processed = model.usage[agent]?.processed, processed > 0 else { return nil }
            return DonutSlice(agent: agent, value: Double(processed))
        }
    }

    private var costSlices: [DonutSlice] {
        model.prices.costByAgent(model.modelUsage).map { DonutSlice(agent: $0.agent, value: $0.dollars) }
    }

    private var ruleSlices: [DonutSlice] {
        (card?.severityTotals ?? []).map { entry in
            DonutSlice(
                id: entry.severity.rawValue,
                name: LocalizationStore.current.severity(entry.severity).capitalizedFirst,
                value: Double(entry.count),
                color: Tokens.Palette.severity(entry.severity))
        }
    }
}

private extension String {
    var capitalizedFirst: String {
        prefix(1).uppercased() + dropFirst()
    }
}

struct DonutSlice: Identifiable {
    let id: String
    let name: String
    let value: Double
    let color: Color

    init(id: String, name: String, value: Double, color: Color) {
        self.id = id
        self.name = name
        self.value = value
        self.color = color
    }

    /// A slice for an agent, in the colour that agent has in the daily chart.
    @MainActor
    init(agent: Agent, value: Double) {
        self.init(
            id: agent.rawValue,
            name: EventFormatting.agentLabel(agent),
            value: value,
            color: UsageView.color(for: agent))
    }
}

/// One donut with its title, the total in the hole and a legend that lists
/// each slice's value and share.
private struct DonutCard: View {
    let title: String
    let slices: [DonutSlice]
    let total: (Double) -> String
    let value: (Double) -> String
    let empty: String
    let isLoading: Bool

    private var sum: Double {
        slices.reduce(0) { $0 + $1.value }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel(text: title)
            if slices.isEmpty {
                if isLoading {
                    ProgressView()
                        .controlSize(.small)
                } else {
                    Text(empty)
                        .font(Tokens.Typography.font(.callout))
                        .foregroundStyle(Tokens.Palette.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    chart
                    legend
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(title)
                .accessibilityValue(spoken)
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    private var chart: some View {
        Chart(slices) { slice in
            SectorMark(
                angle: .value(title, slice.value),
                innerRadius: .ratio(0.6),
                angularInset: 1.5)
                .foregroundStyle(slice.color)
        }
        .chartLegend(.hidden)
        .frame(height: 130)
        .frame(maxWidth: .infinity)
        .overlay {
            Text(total(sum))
                .font(Tokens.Typography.font(.code, weight: .semibold))
                .monospacedDigit()
        }
    }

    private var legend: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(slices) { slice in
                HStack(spacing: 6) {
                    Circle()
                        .fill(slice.color)
                        .frame(width: 7, height: 7)
                    Text(slice.name)
                        .font(Tokens.Typography.font(.callout))
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Spacer(minLength: 4)
                    Text(value(slice.value))
                        .font(Tokens.Typography.font(.codeSmall))
                        .fixedSize()
                    Text(share(slice.value))
                        .font(Tokens.Typography.font(.codeSmall))
                        .foregroundStyle(Tokens.Palette.secondary)
                        .fixedSize()
                        .frame(minWidth: Tokens.Metrics.scaled(34), alignment: .trailing)
                }
            }
        }
    }

    private func share(_ amount: Double) -> String {
        guard sum > 0 else { return "" }
        return (amount / sum).formatted(.percent.precision(.fractionLength(0)))
    }

    private var spoken: String {
        slices.map { "\($0.name), \(value($0.value)), \(share($0.value))" }.joined(separator: "; ")
    }
}
