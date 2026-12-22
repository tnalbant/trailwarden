// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import SwiftUI
import TrailwardenCore

/// What the transcripts say about usage allowances, read from the local index
/// off the main thread. Empty when no transcript ever carried a reading, which
/// hides the card and the panel line.
struct QuotaSnapshot: Sendable, Equatable {
    var samples: [QuotaSample] = []
    var hitsThisWeek = 0

    var isEmpty: Bool {
        samples.isEmpty
    }

    static func load(databaseURL: URL, now: Date = Date()) -> QuotaSnapshot {
        guard let store = try? EventStore(url: databaseURL) else { return QuotaSnapshot() }
        var snapshot = QuotaSnapshot()
        for agent in [Agent.codex, .claudeCode] {
            snapshot.samples += (try? store.latestQuota(agent: agent)) ?? []
        }
        snapshot.samples = snapshot.samples.withoutOldLimits(at: now)
        snapshot.hitsThisWeek = (try? store.limitHits(since: now.addingTimeInterval(-7 * 86400))) ?? 0
        return snapshot
    }
}

/// How full the Codex windows were, when Claude hit its limit, and how often
/// this week. Always labelled as read from transcripts and estimated.
struct QuotaCard: View {
    @AppStorage(LocalizationStore.defaultsKey) private var language = AppLanguage.system.rawValue
    let databaseURL: URL
    /// Changes whenever the index did, so the card reloads.
    let version: Int
    /// Kept by the Insights model, so a view rebuild shows the last reading.
    @Binding var snapshot: QuotaSnapshot

    /// The space between the sections of the Insights tab. A section that loads
    /// itself brings the one below it, so an empty one leaves none.
    static let gap: CGFloat = 18

    var body: some View {
        // A stack, not a `Group`: SwiftUI never starts the `.task` of an empty
        // `Group`, and this is empty until the task has run.
        VStack(alignment: .leading, spacing: Self.gap) {
            if !snapshot.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    SectionLabel(text: L(.quotaTitle), trailing: L(.quotaFromTranscripts))
                    ForEach(snapshot.samples, id: \.window) { sample in
                        row(sample)
                    }
                    if snapshot.hitsThisWeek > 0 {
                        Text(snapshot.hitsThisWeek == 1
                            ? L(.quotaHitOnceWeek) : Lf(.quotaHitsWeek, [snapshot.hitsThisWeek]))
                            .font(Tokens.Typography.font(.callout, weight: .medium))
                            .foregroundStyle(Tokens.Palette.accentText)
                    }
                }
                Hairline()
            }
        }
        .padding(.bottom, snapshot.isEmpty ? 0 : Self.gap)
        .task(id: version) {
            let url = databaseURL
            snapshot = await Task.detached(priority: .utility) { QuotaSnapshot.load(databaseURL: url) }.value
        }
    }

    private func row(_ sample: QuotaSample) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                Text(QuotaFormat.windowLabel(sample))
                    .font(Tokens.Typography.font(.body, weight: .medium))
                Text(EventFormatting.agentLabel(sample.agent))
                    .font(Tokens.Typography.font(.caption))
                    .foregroundStyle(Tokens.Palette.secondary)
            }
            .frame(minWidth: Tokens.Metrics.scaled(120), alignment: .leading)
            if let percent = sample.usedPercent {
                GeometryReader { geometry in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Tokens.Palette.hairline)
                        Capsule()
                            .fill(percent >= 100 ? Tokens.Palette.accentText : Tokens.Palette.accent)
                            .frame(width: max(3, geometry.size.width * min(1, percent / 100)))
                    }
                }
                .frame(height: 6)
                Text(Lf(.quotaUsedPercent, [QuotaFormat.percent(percent)]))
                    .font(Tokens.Typography.font(.code))
                    .fixedSize()
            } else {
                Spacer(minLength: 8)
            }
            Text(QuotaFormat.timing(sample))
                .font(Tokens.Typography.font(.caption))
                .foregroundStyle(Tokens.Palette.secondary)
                .multilineTextAlignment(.trailing)
                .frame(minWidth: Tokens.Metrics.scaled(150), alignment: .trailing)
        }
    }
}

enum QuotaFormat {
    /// "45%", "%45" in Turkish: the sign goes where the interface language puts it.
    static func percent(_ value: Double) -> String {
        (value / 100)
            .formatted(.percent.precision(.fractionLength(0)).locale(LocalizationStore.current.locale))
    }

    static func windowLabel(_ sample: QuotaSample) -> String {
        switch sample.window {
        case .limit:
            return L(.quotaLimitReached)
        case .primary, .secondary:
            let name = L(sample.window == .primary ? .quotaPrimary : .quotaSecondary)
            guard let minutes = sample.windowMinutes, minutes > 0 else { return name }
            // Without a calendar the unit is written in the Mac's language.
            var calendar = Calendar.current
            calendar.locale = LocalizationStore.current.locale
            let formatter = DateComponentsFormatter()
            formatter.calendar = calendar
            formatter.allowedUnits = [.day, .hour, .minute]
            formatter.unitsStyle = .abbreviated
            formatter.maximumUnitCount = 1
            return "\(name) · \(formatter.string(from: TimeInterval(minutes) * 60) ?? "")"
        }
    }

    /// The reset time while it is still ahead; otherwise when the reading is from,
    /// because a window that already reset says nothing about now.
    static func timing(_ sample: QuotaSample, now: Date = Date()) -> String {
        if let resets = sample.resetsAt, resets > now {
            return Lf(.quotaResets, [DateText.dateTime(resets, locale: LocalizationStore.current.locale)])
        }
        return Lf(.quotaAsOf, [DateText.dateTime(sample.ts, locale: LocalizationStore.current.locale)])
    }
}

/// One line for the menu bar panel: the fullest Codex window, off by default.
struct QuotaPanelLine: View {
    static let settingKey = "trailwarden.panel.quotaLine"
    let databaseURL: URL
    let version: Int
    @State private var snapshot = QuotaSnapshot()

    var body: some View {
        // A stack, not a `Group`: SwiftUI never starts the `.task` of an empty
        // `Group`, and this is empty until the task has run.
        VStack(spacing: 0) {
            if let sample = snapshot.samples.current().max(by: {
                ($0.usedPercent ?? 0) < ($1.usedPercent ?? 0)
            }), let percent = sample.usedPercent {
                VStack(spacing: 0) {
                    Text(Lf(
                        .quotaPanelLine,
                        [EventFormatting.agentLabel(sample.agent), QuotaFormat.percent(percent)]))
                        .font(Tokens.Typography.font(.caption))
                        .foregroundStyle(Tokens.Palette.secondary)
                        .padding(.horizontal, Tokens.Metrics.gutter)
                        .padding(.vertical, 5)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Hairline()
                }
            }
        }
        .task(id: version) {
            let url = databaseURL
            snapshot = await Task.detached(priority: .utility) { QuotaSnapshot.load(databaseURL: url) }.value
        }
    }
}

/// "≈ $x at API prices" for the selected session; nothing when the session has
/// no priced token counts.
struct SessionCostLabel: View {
    @AppStorage(LocalizationStore.defaultsKey) private var language = AppLanguage.system.rawValue
    let databaseURL: URL
    let sessionID: String
    @State private var dollars: Double?

    var body: some View {
        // A stack, not a `Group`: SwiftUI never starts the `.task` of an empty
        // `Group`, and this is empty until the task has run.
        HStack(spacing: 0) {
            if let dollars {
                Text(Lf(.estimatedCost, [UsageView.dollars(dollars)]))
                    .font(Tokens.Typography.font(.caption))
                    .foregroundStyle(Tokens.Palette.secondary)
                    .lineLimit(1)
                    .fixedSize()
                    .padding(.leading, 12)
                    .help(L(.apiEquivalent))
            }
        }
        .task(id: sessionID) {
            dollars = nil
            let url = databaseURL
            let id = sessionID
            let estimate = await Task.detached(priority: .utility) { () -> Double? in
                guard let store = try? EventStore(url: url),
                      let cost = try? SessionCost.estimate(
                          sessionID: id,
                          in: store,
                          prices: PriceTable.load().table),
                      cost.pricedTokens > 0 else { return nil }
                return cost.dollars
            }.value
            // Another session was selected meanwhile; its own task answers.
            if !Task.isCancelled {
                dollars = estimate
            }
        }
    }
}

/// The estimated API-equivalent cost per project, most expensive first.
struct ProjectCostSection: View {
    @AppStorage(LocalizationStore.defaultsKey) private var language = AppLanguage.system.rawValue
    struct Row: Identifiable, Sendable {
        let project: String
        let dollars: Double
        var id: String {
            project
        }
    }

    let databaseURL: URL
    let days: Int
    /// Changes when the index or the prices did, so the costs are redone.
    let token: String
    /// Kept by the Insights model, so a view rebuild shows the last costs.
    @Binding var rows: [Row]
    @State private var loaded: (days: Int, at: Date)?

    /// Adding up a month of a long history takes about a second, and a working
    /// agent changes the index every few seconds.
    private static let minimumInterval: TimeInterval = 30

    var body: some View {
        // A stack, not a `Group`: SwiftUI never starts the `.task` of an empty
        // `Group`, and this is empty until the task has run.
        VStack(alignment: .leading, spacing: QuotaCard.gap) {
            if !rows.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    SectionLabel(text: L(.costByProject), trailing: L(.apiEquivalent))
                    ShowMoreList(items: rows, rowSpacing: 6) { row in
                        HStack {
                            Text((row.project as NSString).lastPathComponent)
                                .font(Tokens.Typography.font(.body, weight: .medium))
                                .lineLimit(1)
                                .help(row.project)
                            Spacer(minLength: 8)
                            Text(UsageView.dollars(row.dollars))
                                .font(Tokens.Typography.font(.code, weight: .semibold))
                        }
                    }
                }
                Hairline()
            }
        }
        .padding(.bottom, rows.isEmpty ? 0 : QuotaCard.gap)
        .task(id: "\(days)|\(token)") {
            if let loaded, loaded.days == days {
                let wait = Self.minimumInterval - Date().timeIntervalSince(loaded.at)
                if wait > 0 {
                    try? await Task.sleep(for: .seconds(wait))
                }
                guard !Task.isCancelled else { return }
            }
            let url = databaseURL
            let since = Date().addingTimeInterval(-Double(days) * 86400)
            let costs = await Task.detached(priority: .utility) { () -> [Row] in
                guard let store = try? EventStore(url: url),
                      let found = try? SessionCost.byProject(
                          since: since,
                          in: store,
                          prices: PriceTable.load().table)
                else { return [] }
                return found.filter { $0.cost.pricedTokens > 0 }.map { Row(
                    project: $0.project,
                    dollars: $0.cost.dollars) }
            }.value
            // A newer period or index asked meanwhile; its own task answers.
            if !Task.isCancelled {
                rows = costs
                loaded = (days, Date())
            }
        }
    }
}
