// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import Foundation
import TrailwardenCore

/// What the Insights tab knows, kept outside its views: a theme or text-size
/// switch rebuilds every view of the window, and the report card takes seconds
/// to build on a large index, so a card kept in view state was lost and built
/// again on every switch.
///
/// One card is kept per period. Switching period shows that period's card at
/// once when there is one; until a period's first card arrives the previous
/// card stays on screen. A live pass that changes the index refreshes the card
/// in the background, at most once every 30 seconds, and never builds the same
/// period twice at once.
@MainActor
final class InsightsModel: ObservableObject {
    @Published var period = InsightsPeriod.month
    /// The period whose card is on screen: the selected one once its card
    /// exists, the one shown before until then.
    @Published private(set) var shownPeriod: InsightsPeriod?
    /// The last readings of the smaller sections, kept so a view rebuild shows
    /// them while they reload instead of an empty space.
    @Published var quota = QuotaSnapshot()
    @Published var projectCosts: [ProjectCostSection.Row] = []
    @Published var dailyByAgent: [DailyAgentTokens] = []

    private let cards: RefreshingCache<InsightsPeriod, ReportCard>

    init(databaseURL: URL) {
        cards = RefreshingCache(minimumInterval: 30) { period in
            await Task.detached(priority: .userInitiated) {
                guard let store = try? EventStore(url: databaseURL),
                      let card = try? ReportCard.build(
                          from: store, days: period.rawValue, allTime: period == .all)
                else { return ReportCard(since: Date(), until: Date()) }
                return card
            }.value
        }
        cards.onChange = { [weak self] in
            self?.objectWillChange.send()
        }
    }

    /// The card on screen, which may belong to an earlier period while the
    /// selected one's first card is built.
    var card: ReportCard? {
        shownPeriod.flatMap { cards.value(for: $0) }
    }

    /// The selected period's card is being built, or is not the one shown yet.
    var isLoading: Bool {
        cards.isBuilding(period) || shownPeriod != period
    }

    /// Brings the selected period's card up to the index `version`. A result
    /// for a period that is no longer selected is kept for later, not shown.
    func refresh(version: Int) async {
        let wanted = period
        if cards.value(for: wanted) != nil {
            shownPeriod = wanted
        }
        await cards.refresh(wanted, version: version)
        if period == wanted, cards.value(for: wanted) != nil {
            shownPeriod = wanted
        }
    }
}
