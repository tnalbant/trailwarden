// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import Charts
import SwiftUI
import TrailwardenCore

/// The stacked daily token bars. Hovering a day marks it with a thin rule and
/// shows that day's tokens per agent in a small callout.
struct DailyTokensChart: View {
    @AppStorage(LocalizationStore.defaultsKey) private var language = AppLanguage.system.rawValue
    let rows: [DailyAgentTokens]
    /// Days with any usage; sets how dense the date axis is.
    let dayCount: Int
    @State private var hoveredDay: Date?
    @State private var calloutSize = CGSize.zero
    /// Derived from `rows` once per change, not on every pointer move.
    @State private var derived = Derived()

    init(rows: [DailyAgentTokens], dayCount: Int) {
        self.rows = rows
        self.dayCount = dayCount
        _derived = State(initialValue: Derived(rows))
    }

    private struct Derived {
        var agents: [Agent] = []
        var days: [Date] = []
        var byDay: [Date: [DailyAgentTokens]] = [:]

        init() {}

        init(_ rows: [DailyAgentTokens]) {
            agents = Agent.allCases.filter { agent in rows.contains { $0.agent == agent && $0.tokens > 0 } }
            byDay = Dictionary(grouping: rows.filter { $0.tokens > 0 }, by: \.day)
            days = byDay.keys.sorted()
        }
    }

    private var agentsPresent: [Agent] {
        derived.agents
    }

    private var days: [Date] {
        derived.days
    }

    var body: some View {
        Chart(rows) { day in
            BarMark(
                x: .value(L(.axisDay), day.day, unit: .day),
                y: .value("Token", day.tokens))
                .foregroundStyle(by: .value(L(.byAgent), EventFormatting.agentLabel(day.agent)))
        }
        // Only agents with tokens get a legend entry; each keeps its own colour.
        .chartForegroundStyleScale(
            domain: agentsPresent.map(EventFormatting.agentLabel),
            range: agentsPresent.map(Tokens.Palette.agent))
        .chartXAxis {
            AxisMarks(values: .stride(by: .day, count: max(2, dayCount / 4))) { value in
                AxisGridLine().foregroundStyle(Tokens.Palette.hairline)
                // Written here in the interface language: Charts' own date
                // labels follow the Mac's language ("22 Eki" in English).
                AxisValueLabel {
                    if let date = value.as(Date.self) {
                        Text(DateText.axisDay(date, locale: LocalizationStore.current.locale))
                            .font(Tokens.Typography.font(.caption))
                    }
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading) { value in
                AxisValueLabel {
                    if let tokens = value.as(Int.self) {
                        Text(UsageView.tokens(tokens)).font(Tokens.Typography.font(.codeSmall))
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
        .onChange(of: rows) { _, new in
            hoveredDay = nil
            derived = Derived(new)
        }
    }

    private func nearestDay(at point: CGPoint, geometry: GeometryProxy, proxy: ChartProxy) -> Date? {
        guard let plot = proxy.plotFrame else { return nil }
        let x = point.x - geometry[plot].origin.x
        guard let date: Date = proxy.value(atX: x) else { return nil }
        return days.min { abs($0.addingTimeInterval(43200).timeIntervalSince(date))
            < abs($1.addingTimeInterval(43200).timeIntervalSince(date))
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
        if let local = proxy.position(forX: day.addingTimeInterval(43200)) {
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

    private func order(_ agent: Agent) -> Int {
        Agent.allCases.firstIndex(of: agent) ?? 0
    }

    private func callout(for day: Date) -> some View {
        let perAgent = (derived.byDay[day] ?? [])
            .sorted {
                Agent.allCases.firstIndex(of: $0.agent) ?? 0 < Agent.allCases.firstIndex(of: $1.agent) ?? 0
            }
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
                    Text(EventFormatting.agentLabel(entry.agent))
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
