// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import Foundation

/// A price list on disk. The same shape serves the list published in the
/// repository (`prices.json` at its root), the downloaded copy of it, and the
/// reader's own prices:
///
/// ```json
/// {
///   "asOf": "2026-11-20",
///   "models": {
///     "gpt-6-sol": { "input": 2, "output": 10, "cacheRead": 0.2, "cacheWrite": 2.5 },
///     "some-model:beta": { "free": true },
///     "changed-model": { "input": 5, "output": 30, "history": [
///       { "from": "2026-08-22", "input": 4, "output": 20 },
///       { "from": "2026-12-01", "input": 5, "output": 30 }
///     ] }
///   }
/// }
/// ```
///
/// Dollars per million tokens. A missing rate reads as 0; `"free": true` is a
/// model that costs nothing. `asOf` is required only of a published list.
///
/// `history` holds every rate a model had, oldest first, each from the start of
/// a UTC day on; it may name one already announced. It takes the place of the
/// rates beside it, which are the ones in force on `asOf` and all that versions
/// before 1.5 read. `offPeak` with `peakHours` (UTC, Monday to Friday) is a rate
/// that is lower outside those hours.
public struct PriceList: Sendable, Equatable {
    public var asOf: String
    public var schedules: [String: PriceSchedule]

    public init(asOf: String = "", prices: [String: ModelPrice]) {
        self.init(asOf: asOf, schedules: prices.mapValues(PriceSchedule.init))
    }

    public init(asOf: String = "", schedules: [String: PriceSchedule]) {
        self.asOf = asOf
        self.schedules = schedules
    }

    public enum Problem: Error, Equatable, CustomStringConvertible {
        case notAPriceList
        case missingDate
        case empty
        case badRate(String)
        case badHistory(String)
        case futureDate(String)

        public var description: String {
            switch self {
            case .notAPriceList: "not a price list"
            case .missingDate: "the list has no asOf date"
            case .empty: "the list has no models"
            case let .badRate(model): "an impossible rate for \(model)"
            case let .badHistory(model): "a price history that cannot be read for \(model)"
            case let .futureDate(date): "the list is dated in the future (\(date))"
            }
        }
    }

    private struct File: Codable {
        var asOf: String?
        var models: [String: Entry]
    }

    private struct Entry: Codable {
        var from: String?
        var input: Double?
        var output: Double?
        var cacheRead: Double?
        var cacheWrite: Double?
        var free: Bool?
        var offPeak: Double?
        var peakHours: [Int]?
        var history: [Entry]?

        func step(of model: String) throws -> PriceSchedule.Step {
            let price = free == true ? ModelPrice.free : ModelPrice(
                input: input ?? 0,
                output: output ?? 0,
                cacheRead: cacheRead ?? 0,
                cacheWrite: cacheWrite ?? 0)
            try PriceList.check(price, for: model)
            var step = PriceSchedule.Step(price: price)
            if let from {
                guard let day = PriceTable.day(from) else { throw Problem.badHistory(model) }
                step.from = day
            }
            if let offPeak {
                let hours = Set(peakHours ?? [])
                guard (0 ... 1).contains(offPeak), !hours.isEmpty, hours.isSubset(of: 0 ... 23) else {
                    throw Problem.badRate(model)
                }
                step.peak = PeakPricing(offPeak: offPeak, hours: hours)
            }
            return step
        }
    }

    public static func decode(_ data: Data) throws -> PriceList {
        let file: File
        do {
            file = try JSONDecoder().decode(File.self, from: data)
        } catch {
            throw Problem.notAPriceList
        }
        var schedules: [String: PriceSchedule] = [:]
        for (model, entry) in file.models {
            let steps = try (entry.history ?? [entry]).map { try $0.step(of: model) }
            let days = steps.map(\.from)
            // Two rates for one day, or an order that hides a typo in a year.
            guard zip(days, days.dropFirst()).allSatisfy({ $0 < $1 }),
                  let schedule = PriceSchedule(steps: steps) else { throw Problem.badHistory(model) }
            schedules[model] = schedule
        }
        return PriceList(asOf: file.asOf ?? "", schedules: schedules)
    }

    /// No provider charges a negative or a four-figure rate per million tokens;
    /// such a number is a typo or a tampered file.
    public static let maxRate = 1000.0

    /// Throws `badRate` unless every rate is finite, not negative and below
    /// `maxRate`. Used on reading *and* on saving, so a price the reader typed
    /// can never make their own file unreadable.
    public static func check(_ price: ModelPrice, for model: String) throws {
        let rates = [price.input, price.output, price.cacheRead, price.cacheWrite]
        guard rates.allSatisfy({ $0.isFinite && $0 >= 0 && $0 < maxRate }) else {
            throw Problem.badRate(model)
        }
    }

    /// A list date is usable when it is a real `yyyy-MM-dd` day and not later
    /// than tomorrow (UTC), so a broken or tampered date cannot block every
    /// later list from looking newer.
    static func isUsableDate(_ text: String, now: Date = Date()) -> Bool {
        guard let day = PriceTable.day(text) else { return false }
        return day.timeIntervalSince(now) <= 86400
    }

    public func encoded() throws -> Data {
        func entry(_ step: PriceSchedule.Step) -> Entry {
            var entry = step.price.isFree ? Entry(free: true) : Entry(
                input: step.price.input,
                output: step.price.output,
                cacheRead: step.price.cacheRead,
                cacheWrite: step.price.cacheWrite)
            entry.from = step.from == .distantPast ? nil : PriceTable.dayText(step.from)
            entry.offPeak = step.peak?.offPeak
            entry.peakHours = step.peak?.hours.sorted()
            return entry
        }
        let models = schedules.mapValues { schedule in
            var latest = entry(schedule.steps[schedule.steps.count - 1])
            if schedule.steps.count > 1 {
                latest.from = nil
                latest.history = schedule.steps.map(entry)
            }
            return latest
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(File(asOf: asOf.isEmpty ? nil : asOf, models: models))
    }

    /// The list in a file, or `nil` when there is no file.
    static func read(_ url: URL) throws -> PriceList? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return try decode(Data(contentsOf: url))
    }

    /// Checks a downloaded list before it is kept: it must parse, carry a date
    /// and price at least one model.
    public static func validatePublished(_ data: Data, now: Date = Date()) throws -> PriceList {
        let list = try decode(data)
        guard PriceTable.day(list.asOf) != nil else { throw Problem.missingDate }
        guard isUsableDate(list.asOf, now: now) else { throw Problem.futureDate(list.asOf) }
        guard !list.schedules.isEmpty else { throw Problem.empty }
        return list
    }
}

public extension PriceTable {
    /// `~/Library/Application Support/Trailwarden/prices.json`: the reader's own.
    static func userPricesURL() throws -> URL {
        try RulePreferences.defaultURL()
            .deletingLastPathComponent()
            .appendingPathComponent("prices.json")
    }

    /// `~/Library/Application Support/Trailwarden/prices-published.json`: the
    /// last list downloaded with "Update prices".
    static func publishedListURL() throws -> URL {
        try RulePreferences.defaultURL()
            .deletingLastPathComponent()
            .appendingPathComponent("prices-published.json")
    }

    /// Sets (or, with `nil`, removes) the reader's own price for a model.
    static func setUserPrice(_ price: ModelPrice?, for model: String, at url: URL) throws {
        let key = normalize(model)
        guard !key.isEmpty else { return }
        if let price {
            try PriceList.check(price, for: key)
        }
        var list = try PriceList.read(url) ?? PriceList(prices: [:])
        list.schedules = Dictionary(
            list.schedules.map { (normalize($0.key), $0.value) },
            uniquingKeysWith: { _, last in last })
        list.schedules[key] = price.map(PriceSchedule.init)
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true)
        try writePrivately(list.encoded(), to: url)
    }

    enum PublishedOutcome: Equatable, Sendable {
        /// The download is newer than what was in use, and is now used.
        case updated(String)
        /// What is in use is already as new as the download.
        case alreadyCurrent(String)
    }

    /// Keeps a downloaded list when it is newer than the one in use. Nothing is
    /// written for an older or equal list, so a stale mirror cannot roll prices
    /// back.
    static func installPublished(
        _ data: Data,
        at url: URL,
        current: PriceTable,
        now: Date = Date()) throws -> PublishedOutcome
    {
        let list = try PriceList.validatePublished(data, now: now)
        guard list.asOf > current.asOf else { return .alreadyCurrent(current.asOf) }
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true)
        try writePrivately(data, to: url)
        return .updated(list.asOf)
    }

    /// Readable by this account only, like everything else in the folder.
    private static func writePrivately(_ data: Data, to url: URL) throws {
        try data.write(to: url, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }
}
