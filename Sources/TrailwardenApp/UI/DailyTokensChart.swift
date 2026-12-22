// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import Charts
import SwiftUI
import TrailwardenCore

/// The stacked daily token bars. Hovering a day marks it with a thin rule and
/// shows that day's tokens per agent in a small callout.
struct DailyTokensChart: View {
    @AppStorage(LocalizationStore.defaultsKey) private var language = AppLanguage.system.rawValue
    let usage: UsageReport
    @State private var hoveredDay: Date?
    @State private var calloutSize = CGSize.zero
    /// Derived from `rows` once per change, not on every pointer move.
    @State private var derived = Derived()

    init(usage: UsageReport) {
        self.usage = usage
        _derived = State(initialValue: Derived(usage))
    }

    private struct Derived {
        var agents: [Agent] = []
        var days: [Date] = []
        var byDay: [Date: [DailyAgentTokens]] = [:]
        /// The whole period, days without tokens included.
        var span = Date.distantPast ... Date.distantPast
        var marks: [Date] = []

        init() {}

        init(_ usage: UsageReport) {
            agents = usage.agents.filter { (usage.byAgent[$0]?.processed ?? 0) > 0 }
            byDay = Dictionary(grouping: usage.daily, by: \.day)
            days = byDay.keys.sorted()
            span = usage.firstDay ... DailyTokensChart.next(usage.lastDay)
            marks = usage.axisDays().map(DailyTokensChart.noon(of:))
        }
    }

    private var agentsPresent: [Agent] {
        derived.agents
    }

    private var days: [Date] {
        derived.days
    }

    /// Where a day's bar has its middle.
    private nonisolated static func noon(of day: Date) -> Date {
        day.addingTimeInterval(43200)
    }

    private nonisolated static func next(_ day: Date) -> Date {
        Calendar.current.date(byAdding: .day, value: 1, to: day) ?? day.addingTimeInterval(86400)
    }

    var body: some View {
        Chart(usage.daily) { day in
            BarMark(
                x: .value(L(.axisDay), day.day, unit: .day),
                y: .value("Token", day.tokens))
                .foregroundStyle(by: .value(L(.byAgent), day.agent.displayName))
        }
        // Only agents with tokens get a legend entry; each keeps its own colour.
        .chartForegroundStyleScale(
            domain: agentsPresent.map(\.displayName),
            range: agentsPresent.map(Tokens.Palette.agent))
        .chartXScale(domain: derived.span)
        .chartXAxis {
            AxisMarks(values: derived.marks) { value in
                AxisGridLine().foregroundStyle(Tokens.Palette.hairline)
                // Written here in the interface language: Charts' own date
                // labels follow the Mac's language ("22 Eki" in English).
                // Charts starts a date label at its mark whatever its `anchor`
                // says; one a point wide has its text centred below the bar.
                AxisValueLabel(collisionResolution: .disabled, horizontalSpacing: 0) {
                    if let date = value.as(Date.self) {
                        Text(DateText.axisDay(date, locale: LocalizationStore.current.locale))
                            .font(Tokens.Typography.font(.caption))
                            .fixedSize()
                            .frame(width: 1)
                    }
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading) { value in
                AxisValueLabel {
                    if let tokens = value.as(Int.self) {
                        Text(UsageView.tokens(tokens, rounded: true))
                            .font(Tokens.Typography.font(.codeSmall))
                    }
                }
                .foregroundStyle(Tokens.Palette.secondary)
                AxisGridLine().foregroundStyle(Tokens.Palette.hairline)
            }
        }
        .chartOverlay { proxy in
            GeometryReader { geometry in
                Color.clear
                    .contentShape(Rectangle())
                    .onContinuousHover { phase in
                        switch phase {
                        case let .active(point):
                            hoveredDay = nearestDay(at: point, geometry: geometry, proxy: proxy)
                        case .ended:
                            hoveredDay = nil
                        }
                    }
                if let day = hoveredDay, let plot = proxy.plotFrame {
                    marker(for: day, geometry: geometry, proxy: proxy, plot: plot)
                }
            }
        }
        .frame(height: 170)
        .onChange(of: usage) { _, new in
            hoveredDay = nil
            derived = Derived(new)
        }
    }

    private func nearestDay(at point: CGPoint, geometry: GeometryProxy, proxy: ChartProxy) -> Date? {
        guard let plot = proxy.plotFrame else { return nil }
        let x = point.x - geometry[plot].origin.x
        guard let date: Date = proxy.value(atX: x) else { return nil }
        return days.min {
            abs(Self.noon(of: $0).timeIntervalSince(date)) < abs(Self.noon(of: $1).timeIntervalSince(date))
        }
    }

    @ViewBuilder
    private func marker(
        for day: Date,
        geometry: GeometryProxy,
        proxy: ChartProxy,
        plot: Anchor<CGRect>) -> some View
    {
        let frame = geometry[plot]
        if let local = proxy.position(forX: Self.noon(of: day)) {
            let x = frame.origin.x + local
            let flip = x + calloutSize.width + 12 > geometry.size.width
            Rectangle()
                .fill(Tokens.Palette.secondary.opacity(0.6))
                .frame(width: 1, height: frame.height)
                .position(x: x, y: frame.midY)
                .allowsHitTesting(false)
            callout(for: day)
                .onGeometryChange(for: CGSize.self, of: { $0.size }, action: { calloutSize = $0 })
                .position(
                    x: flip
                        ? max(x - 6 - calloutSize.width / 2, calloutSize.width / 2)
                        : x + 6 + calloutSize.width / 2,
                    y: min(max(frame.minY + calloutSize.height / 2, 0), frame.midY))
                .allowsHitTesting(false)
        }
    }

    private func callout(for day: Date) -> some View {
        let perAgent = (derived.byDay[day] ?? []).sorted { $0.tokens > $1.tokens }
        let total = perAgent.reduce(0) { $0.saturatingAdd($1.tokens) }
        let locale = LocalizationStore.current.locale
        return VStack(alignment: .leading, spacing: 3) {
            Text(day.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).locale(locale)))
                .font(Tokens.Typography.font(.callout, weight: .semibold))
            ForEach(perAgent) { entry in
                HStack(spacing: 6) {
                    Circle()
                        .fill(Tokens.Palette.agent(entry.agent))
                        .frame(width: 7, height: 7)
                    Text(entry.agent.displayName)
                        .font(Tokens.Typography.font(.callout))
                    Spacer(minLength: 8)
                    Text(UsageView.tokens(entry.tokens))
                        .font(Tokens.Typography.font(.codeSmall))
                }
            }
            if perAgent.count > 1 {
                HStack {
                    Spacer(minLength: 0)
                    Text(UsageView.tokens(total))
                        .font(Tokens.Typography.font(.code, weight: .semibold))
                }
            }
        }
        .monospacedDigit()
        .lineLimit(1)
        .fixedSize()
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(Tokens.Palette.surface)
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(Tokens.Palette.hairline))
    }
}
