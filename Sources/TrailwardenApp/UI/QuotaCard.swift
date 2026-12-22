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
        snapshot.samples = snapshot.samples.withoutOldReadings(at: now)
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
                    ForEach(snapshot.samples.indices, id: \.self) { index in
                        row(snapshot.samples[index])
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
                Text(sample.agent.displayName)
                    .font(Tokens.Typography.font(.caption))
                    .foregroundStyle(Tokens.Palette.secondary)
            }
            .frame(minWidth: Tokens.Metrics.scaled(120), alignment: .leading)
            if let percent = sample.usedPercent {
                FullnessBar(percent: percent)
            } else {
                Text(QuotaFormat.reached(sample))
                    .font(Tokens.Typography.font(.callout))
                    .foregroundStyle(
                        QuotaFormat.isRunning(sample) ? Tokens.Palette.accentText : Tokens.Palette.secondary)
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

/// How full a window is: a bar and the number.
struct FullnessBar: View {
    let percent: Double

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule().fill(Tokens.Palette.hairline)
                Capsule()
                    .fill(percent >= 100 ? Tokens.Palette.accentText : Tokens.Palette.accent)
                    .frame(width: percent > 0 ? max(3, geometry.size.width * min(1, percent / 100)) : 0)
            }
        }
        .frame(height: 6)
        Text(Lf(.quotaUsedPercent, [QuotaFormat.percent(percent)]))
            .font(Tokens.Typography.font(.code))
            .fixedSize()
    }
}

enum QuotaFormat {
    /// "45%", "%45" in Turkish: the sign goes where the interface language puts it.
    static func percent(_ value: Double) -> String {
        (value / 100)
            .formatted(.percent.precision(.fractionLength(0)).locale(LocalizationStore.current.locale))
    }

    static func windowLabel(_ sample: QuotaSample) -> String {
        guard let minutes = sample.windowMinutes, minutes > 0 else {
            // An older message says that a limit was reached, not which one.
            return sample.window == .limit
                ? L(.quotaTitle) : L(sample.isShortWindow ? .quotaPrimary : .quotaSecondary)
        }
        return L(sample.isShortWindow ? .quotaPrimary : .quotaSecondary) + " · " + length(minutes: minutes)
    }

    /// "5h", "7d": how long a window is.
    static func length(minutes: Int) -> String {
        // Without a calendar the unit is written in the Mac's language.
        var calendar = Calendar.current
        calendar.locale = LocalizationStore.current.locale
        let formatter = DateComponentsFormatter()
        formatter.calendar = calendar
        formatter.allowedUnits = [.day, .hour, .minute]
        formatter.unitsStyle = .abbreviated
        formatter.maximumUnitCount = 1
        return formatter.string(from: TimeInterval(minutes) * 60) ?? ""
    }

    /// "Limit reached · 20 Dec 22:56".
    static func reached(_ sample: QuotaSample) -> String {
        L(.quotaLimitReached) + " · " + date(sample.ts)
    }

    /// Whether the window the sample speaks of has not been refilled since.
    static func isRunning(_ sample: QuotaSample, now: Date = Date()) -> Bool {
        sample.resetsAt.map { $0 > now } ?? false
    }

    /// When the window is refilled or was, and for a fullness the day it was read:
    /// it is as old as the agent's last session. A window nothing was used of has
    /// not started, so its reset time only says how long it is.
    static func timing(_ sample: QuotaSample, now: Date = Date()) -> String {
        var lines: [String] = []
        if let resets = sample.resetsAt, sample.usedPercent != 0 {
            lines.append(reset(resets, now: now))
        }
        if sample.window != .limit {
            lines.append(Lf(.quotaAsOf, [date(sample.ts)]))
        }
        return lines.joined(separator: "\n")
    }

    static func reset(_ resets: Date, now: Date = Date()) -> String {
        Lf(resets > now ? .quotaResets : .quotaWasReset, [date(resets)])
    }

    static func date(_ value: Date) -> String {
        DateText.dateTime(value, locale: LocalizationStore.current.locale)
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
