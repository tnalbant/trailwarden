// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import Foundation

/// What one million tokens of each kind cost on a provider's pay-as-you-go API,
/// in US dollars.
public struct ModelPrice: Codable, Sendable, Equatable {
    public var input: Double
    public var output: Double
    public var cacheRead: Double
    /// For the usual five-minute write.
    public var cacheWrite: Double

    /// What a write kept for an hour costs next to a five-minute one: Anthropic
    /// charges 2 times the input price instead of 1.25 times, for every model.
    static let hourWriteFactor = 2 / 1.25

    public init(input: Double, output: Double, cacheRead: Double, cacheWrite: Double) {
        self.input = input
        self.output = output
        self.cacheRead = cacheRead
        self.cacheWrite = cacheWrite
    }

    public static let free = ModelPrice(input: 0, output: 0, cacheRead: 0, cacheWrite: 0)

    public var isFree: Bool {
        self == .free
    }

    /// The dollars a count would have cost at these rates.
    public func cost(of count: TokenCount) -> Double {
        let writes = Double(count.cacheWrite - count.cacheWriteHour)
            + Double(count.cacheWriteHour) * Self.hourWriteFactor
        return (Double(count.input) * input
            + Double(count.output) * output
            + Double(count.cacheRead) * cacheRead
            + writes * cacheWrite) / 1_000_000
    }

    func scaled(by share: Double) -> ModelPrice {
        ModelPrice(
            input: input * share,
            output: output * share,
            cacheRead: cacheRead * share,
            cacheWrite: cacheWrite * share)
    }
}

/// Where the price the table uses for a model came from.
public enum PriceSource: String, Sendable {
    /// The list compiled into this release.
    case builtIn
    /// The newer list downloaded with "Update prices".
    case published
    /// A price the reader entered; nothing overwrites it.
    case user
}

/// The price list Trailwarden estimates with, in three layers, each on top of
/// the one before:
///
/// 1. the list compiled into the release (`builtIn`),
/// 2. a newer list downloaded on request from the project's repository,
/// 3. the reader's own prices, entered in Settings.
///
/// Every figure it produces is an estimate: what the same tokens would have
/// cost on the provider's API, not what a subscription actually charged. Tokens
/// are priced at the rate of the moment they were used, so a new list changes
/// what comes after it and not what came before; the reader's own price has no
/// dates and applies to all of a model's usage.
///
/// The rates are the standard pay-as-you-go ones. Where a provider has tiers, the
/// default one is used: the short-context rate, the 5-minute (Claude; `ModelPrice`
/// derives the one-hour rate) or 30-minute (OpenAI) cache write, and Alibaba's
/// international endpoint. A model with no separate cache-write price is charged
/// its input rate for writes.
public struct PriceTable: Sendable {
    /// The date of the list in use: the downloaded one when it is newer.
    public private(set) var asOf: String
    public private(set) var schedules: [String: PriceSchedule]
    public private(set) var sources: [String: PriceSource]

    public init(asOf: String, prices: [String: ModelPrice]) {
        self.init(PriceList(asOf: asOf, prices: prices))
    }

    public init(_ list: PriceList) {
        asOf = list.asOf
        schedules = Dictionary(
            list.schedules.map { (Self.normalize($0.key), $0.value) },
            uniquingKeysWith: { _, last in last })
        sources = schedules.mapValues { _ in .builtIn }
    }

    /// The list compiled into this release: `prices.json`, embedded by
    /// `scripts/embed-prices.py`.
    public static let builtIn: PriceTable = {
        do {
            return try PriceTable(PriceList.decode(Data(BuiltInPrices.json.utf8)))
        } catch {
            assertionFailure("the embedded price list is broken: \(error)")
            return PriceTable(asOf: "", prices: [:])
        }
    }()

    /// True when the list in use comes from a download rather than the release.
    public var usesPublishedList: Bool {
        sources.values.contains(.published)
    }

    /// Today's full rate for a model id as an agent wrote it, or `nil` when the
    /// table does not know it. Free routes (`…:free`, `…-free`) cost nothing
    /// unless a price was entered for that exact id.
    public func price(for model: String, now: Date = Date()) -> ModelPrice? {
        schedule(for: model)?.step(at: now).price
    }

    /// Every rate of a model, by date.
    public func schedule(for model: String) -> PriceSchedule? {
        lookup(model)?.schedule
    }

    /// Which layer the price for a model comes from; `nil` when it has none or
    /// when only its `:free` name makes it free.
    public func source(for model: String) -> PriceSource? {
        lookup(model)?.key.flatMap { sources[$0] }
    }

    private func lookup(_ model: String) -> (key: String?, schedule: PriceSchedule)? {
        let key = Self.normalize(model)
        if let exact = schedules[key] {
            return (key, exact)
        }
        if Self.isFree(key) {
            return (nil, PriceSchedule(.free))
        }
        // A dated or suffixed id ("qwen3.7-plus-2026-05-26") takes the price of
        // the longest known id it extends, at a separator, never mid-word.
        return schedules
            .filter { key.hasPrefix($0.key + "-") || key.hasPrefix($0.key + "@") }
            .max { $0.key.count < $1.key.count }
            .map { ($0.key, $0.value) }
    }

    /// What a model's tokens would have cost, each hour of use at the rate of
    /// that hour; `nil` for a model without a price. Counts that carry no hours
    /// are taken at today's full rate.
    public func cost(of usage: ModelUsage) -> Double? {
        guard let schedule = schedule(for: usage.model) else { return nil }
        if schedule.isConstant || usage.byHour.isEmpty {
            return schedule.step(at: Date()).price.cost(of: usage.tokens)
        }
        return usage.byHour.reduce(0) { $0 + schedule.price(at: $1.key).cost(of: $1.value) }
    }

    /// The estimate for a set of per-model counts.
    public func estimate(_ usage: [ModelUsage]) -> CostEstimate {
        var estimate = CostEstimate()
        for row in usage {
            if let dollars = cost(of: row) {
                estimate.dollars += dollars
                estimate.pricedTokens = estimate.pricedTokens.saturatingAdd(row.tokens.processed)
            } else {
                estimate.unpricedTokens = estimate.unpricedTokens.saturatingAdd(row.tokens.processed)
                estimate.unpricedModels.insert(row.model)
            }
        }
        return estimate
    }

    /// Whether the list in use is older than `days`: prices move, and a reader
    /// should know when the one they see may have.
    public func isStale(now: Date = Date(), days: Int = 60) -> Bool {
        guard let date = Self.day(asOf) else { return false }
        return now.timeIntervalSince(date) > Double(days) * 86400
    }

    /// Lower case, without a router prefix: `openai/gpt-6-luna` and
    /// `GPT-6-Luna` are the same model for pricing.
    public static func normalize(_ model: String) -> String {
        let lowered = model.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return lowered.split(separator: "/").last.map(String.init) ?? lowered
    }

    static func isFree(_ key: String) -> Bool {
        key.hasSuffix(":free") || key.hasSuffix("-free")
    }

    /// A `yyyy-MM-dd` day in UTC, or `nil`. Strict: `2026-9-1` and
    /// `2026-02-31` are rejected, so dates also compare correctly as text.
    static func day(_ text: String) -> Date? {
        guard text.utf8.count == 10, text.allSatisfy(\.isASCII), let date = dayFormatter.date(from: text),
              dayText(date) == text else { return nil }
        return date
    }

    static func dayText(_ date: Date) -> String {
        dayFormatter.string(from: date)
    }

    private static let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.isLenient = false
        return formatter
    }()

    // MARK: - Layers

    mutating func apply(_ entries: [String: PriceSchedule], as source: PriceSource) {
        for (model, schedule) in entries {
            let key = Self.normalize(model)
            guard !key.isEmpty else { continue }
            schedules[key] = schedule
            sources[key] = source
        }
    }

    /// The table with every layer that is present, and what went wrong reading
    /// them. A broken file of the reader's own is reported, never silently
    /// ignored: a typo should not look like a price.
    public struct Loaded: Sendable {
        public var table: PriceTable
        public var userPrices: [String: PriceSchedule]
        public var problem: String?
    }

    public static func load(
        user: URL? = try? userPricesURL(),
        published: URL? = try? publishedListURL(),
        now: Date = Date()) -> Loaded
    {
        var table = builtIn
        var loaded = Loaded(table: table, userPrices: [:])
        if let published, let list = try? PriceList.read(published),
           PriceList.isUsableDate(list.asOf, now: now), list.asOf > table.asOf
        {
            table.apply(list.schedules, as: .published)
            table.asOf = list.asOf
        }
        if let user {
            do {
                loaded.userPrices = try PriceList.read(user)?.schedules ?? [:]
                table.apply(loaded.userPrices, as: .user)
            } catch {
                loaded.problem = String(describing: error)
            }
        }
        loaded.table = table
        return loaded
    }
}

/// The dollars a period's tokens would have cost, and what could not be priced.
public struct CostEstimate: Sendable, Equatable {
    public var dollars: Double = 0
    public var pricedTokens: Int = 0
    public var unpricedTokens: Int = 0
    public var unpricedModels: Set<String> = []

    public init() {}
}
