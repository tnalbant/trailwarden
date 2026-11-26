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

    @State private var width: CGFloat = 0

    var body: some View {
        let minimum = Tokens.Metrics.scaled(230)
        let spacing: CGFloat = 14
        let threeAcross = width >= minimum * 3 + spacing * 2
        let loading = model.usageUpdatedAt == nil
        let tokens = DonutCard(
            title: L(.chartTokensByAgent),
            slices: tokenSlices,
            total: { UsageView.tokens(Int($0)) },
            value: { UsageView.tokens(Int($0)) },
            empty: L(.chartNoDataPeriod),
            isLoading: loading)
        let cost = DonutCard(
            title: L(.chartCostByAgent),
            slices: costSlices,
            total: { UsageView.dollars($0) },
            value: { UsageView.dollars($0) },
            empty: L(.chartNoPricedUsage),
            isLoading: loading)
        let rules = DonutCard(
            title: L(.chartRulesBySeverity),
            slices: ruleSlices,
            total: { Int($0).formatted() },
            value: { Int($0).formatted() },
            empty: L(.reportNoFindings),
            isLoading: card == nil)
        Group {
            if threeAcross {
                HStack(alignment: .top, spacing: spacing) {
                    tokens
                    cost
                    rules
                }
            } else {
                VStack(alignment: .leading, spacing: 18) {
                    tokens
                    cost
                    rules
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            GeometryReader { proxy in
                Color.clear
                    .onAppear { width = proxy.size.width }
                    .onChange(of: proxy.size.width) { _, new in width = new }
            })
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
    @State private var hovered: String?

    private var sum: Double {
        slices.reduce(0) { $0 + $1.value }
    }

    var body: some View {
        VStack(alignment: .center, spacing: 8) {
            SectionLabel(text: title, centered: true)
                .accessibilityHidden(true)
            if slices.isEmpty {
                if isLoading {
                    ProgressView()
                        .controlSize(.small)
                        .accessibilityLabel(title)
                } else {
                    Text(empty)
                        .font(Tokens.Typography.font(.callout))
                        .foregroundStyle(Tokens.Palette.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else {
                VStack(alignment: .center, spacing: 10) {
                    chart
                    legend
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(title)
                .accessibilityValue(spoken)
            }
        }
        .frame(maxWidth: .infinity, alignment: .top)
    }

    private var chart: some View {
        Chart(slices) { slice in
            SectorMark(
                angle: .value(title, slice.value),
                innerRadius: .ratio(0.6),
                outerRadius: .ratio(hovered == slice.id ? 1.0 : 0.9),
                angularInset: 1.5)
                .foregroundStyle(slice.color)
        }
        .chartLegend(.hidden)
        .animation(.easeOut(duration: 0.15), value: hovered)
        .chartOverlay { proxy in
            GeometryReader { geometry in
                Color.clear
                    .contentShape(Rectangle())
                    .onContinuousHover { phase in
                        switch phase {
                        case let .active(point):
                            hovered = slice(at: point, in: geometry, proxy: proxy)
                        case .ended:
                            hovered = nil
                        }
                    }
            }
        }
        .frame(width: 130, height: 130)
        .overlay { hole }
        .frame(maxWidth: .infinity)
    }

    /// The total, or the hovered slice's name and share.
    private var hole: some View {
        VStack(spacing: 1) {
            if let slice = slices.first(where: { $0.id == hovered }) {
                Text(slice.name)
                    .font(Tokens.Typography.font(.callout, weight: .medium))
                Text(share(slice.value))
                    .font(Tokens.Typography.font(.code, weight: .semibold))
                    .monospacedDigit()
            } else {
                Text(total(sum))
                    .font(Tokens.Typography.font(.code, weight: .semibold))
                    .monospacedDigit()
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.5)
        .frame(width: 130 * 0.6 * 0.85)
        .allowsHitTesting(false)
    }

    /// Which slice the pointer is over: the ring starts at twelve o'clock and
    /// runs clockwise, so the angle maps onto the cumulative values.
    private func slice(at point: CGPoint, in geometry: GeometryProxy, proxy: ChartProxy) -> String? {
        guard sum > 0, let plot = proxy.plotFrame else { return nil }
        let frame = geometry[plot]
        let centre = CGPoint(x: frame.midX, y: frame.midY)
        let dx = point.x - centre.x
        let dy = point.y - centre.y
        let radius = min(frame.width, frame.height) / 2
        let distance = (dx * dx + dy * dy).squareRoot()
        guard distance <= radius, distance >= radius * 0.5 else { return nil }
        var angle = atan2(dx, -dy)
        if angle < 0 {
            angle += 2 * .pi
        }
        let target = angle / (2 * .pi) * sum
        var running = 0.0
        for slice in slices {
            running += slice.value
            if target <= running {
                return slice.id
            }
        }
        return slices.last?.id
    }

    private var legend: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(slices) { slice in
                HStack(spacing: 6) {
                    Circle()
                        .fill(slice.color)
                        .frame(width: 7, height: 7)
                    Text(slice.name)
                        .font(Tokens.Typography.font(
                            .callout,
                            weight: hovered == slice.id ? .semibold : .regular))
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Spacer(minLength: 4)
                    Text(value(slice.value))
                        .font(Tokens.Typography.font(.codeSmall))
                        .fixedSize()
                        .frame(minWidth: Tokens.Metrics.scaled(48), alignment: .trailing)
                    Text(share(slice.value))
                        .font(Tokens.Typography.font(.codeSmall))
                        .foregroundStyle(Tokens.Palette.secondary)
                        .fixedSize()
                        .frame(minWidth: Tokens.Metrics.scaled(34), alignment: .trailing)
                }
            }
        }
        .frame(maxWidth: Tokens.Metrics.scaled(240))
    }

    private func share(_ amount: Double) -> String {
        guard sum > 0 else { return "" }
        if amount / sum < 0.005 {
            return "<1%"
        }
        return (amount / sum).formatted(.percent.precision(.fractionLength(0)))
    }

    private var spoken: String {
        slices.map { "\($0.name), \(value($0.value)), \(share($0.value))" }.joined(separator: "; ")
    }
}
