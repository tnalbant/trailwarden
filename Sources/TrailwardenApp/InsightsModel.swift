// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import Foundation
import TrailwardenCore

/// Everything the Insights tab says about one period, read together, so its
/// parts never speak of different days or of different states of the index.
struct InsightsPage: Sendable {
    let card: ReportCard
    let usage: UsageReport

    static func load(databaseURL: URL, period: InsightsPeriod) async -> InsightsPage {
        let now = Date()
        let days = period.rawValue
        let allTime = period == .all
        async let card = Task.detached(priority: .userInitiated) {
            (try? ReportCard.build(
                from: EventStore(url: databaseURL),
                days: days,
                allTime: allTime,
                now: now))
                ?? ReportCard(since: now, until: now)
        }.value
        async let usage = Task.detached(priority: .userInitiated) {
            (try? UsageReport.build(
                from: EventStore(url: databaseURL),
                days: days,
                allTime: allTime,
                now: now))
                ?? UsageReport.empty(at: now)
        }.value
        return await InsightsPage(card: card, usage: usage)
    }
}

/// What the Insights tab knows, kept outside its views: a theme or text-size
/// switch rebuilds every view of the window, and a page takes seconds to build
/// on a large index, so one kept in view state was lost and built again on every
/// switch.
///
/// One page is kept per period. Switching period shows that period's page at
/// once when there is one; until a period's first page arrives the previous
/// page stays on screen. A live pass that changes the index refreshes the page
/// in the background, at most once every 30 seconds, and never builds the same
/// period twice at once.
@MainActor
final class InsightsModel: ObservableObject {
    @Published var period = InsightsPeriod.month
    /// The period whose page is on screen: the selected one once its page
    /// exists, the one shown before until then.
    @Published private(set) var shownPeriod: InsightsPeriod?
    /// The last readings of the allowance card, kept so a view rebuild shows
    /// them while they reload instead of an empty space.
    @Published var quota = QuotaSnapshot()
    /// The API prices in use (built in, downloaded, or the reader's own).
    @Published private(set) var prices = PriceTable.builtIn
    @Published private(set) var priceFileError: String?

    private let pages: RefreshingCache<InsightsPeriod, InsightsPage>

    init(databaseURL: URL) {
        pages = RefreshingCache(minimumInterval: 30) { period in
            await InsightsPage.load(databaseURL: databaseURL, period: period)
        }
        pages.onChange = { [weak self] in
            self?.objectWillChange.send()
        }
    }

    /// The page on screen, which may belong to an earlier period while the
    /// selected one's first page is built.
    var page: InsightsPage? {
        shownPeriod.flatMap { pages.value(for: $0) }
    }

    /// The selected period's page is being built, or is not the one shown yet.
    var isLoading: Bool {
        pages.isBuilding(period) || shownPeriod != period
    }

    /// Brings the selected period's page up to the index `version`. A result
    /// for a period that is no longer selected is kept for later, not shown.
    func refresh(version: Int) async {
        let wanted = period
        if pages.value(for: wanted) != nil {
            shownPeriod = wanted
        }
        await pages.refresh(wanted, version: version)
        if period == wanted, pages.value(for: wanted) != nil {
            shownPeriod = wanted
        }
    }

    /// Reads the prices again. The tokens stay as they are, so a changed price
    /// is seen at once.
    func loadPrices() async {
        let loaded = await Task.detached(priority: .userInitiated) { PriceTable.load() }.value
        guard !Task.isCancelled else { return }
        prices = loaded.table
        priceFileError = loaded.problem
    }
}
