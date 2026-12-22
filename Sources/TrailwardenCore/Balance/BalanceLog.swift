// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import Foundation

/// What one service answered, and when.
public struct BalanceReading: Codable, Sendable, Equatable {
    public let service: BalanceService
    public let readAt: Date
    public let figures: [BalanceFigure]

    public init(service: BalanceService, readAt: Date, figures: [BalanceFigure]) {
        self.service = service
        self.readAt = readAt
        self.figures = figures
    }

    fileprivate func money(in currency: String) -> Double? {
        for case let .money(amount, unit) in figures where unit == currency {
            return amount
        }
        return nil
    }
}

/// The last answers of the services, in a file of their own next to the index.
/// Figures and times only; the keys are in the Keychain.
public struct BalanceLog: Codable, Sendable, Equatable {
    /// Oldest first.
    public private(set) var readings: [BalanceReading] = []

    static let keptPerService = 60

    public init() {}

    public static func defaultURL() throws -> URL {
        try RulePreferences.defaultURL()
            .deletingLastPathComponent()
            .appendingPathComponent("balances.json")
    }

    /// The log in a file. One that is missing or cannot be read is an empty log:
    /// the next question fills it again.
    public static func load(_ url: URL) -> BalanceLog {
        guard let data = try? Data(contentsOf: url) else { return BalanceLog() }
        return (try? JSONDecoder().decode(BalanceLog.self, from: data)) ?? BalanceLog()
    }

    public func save(to url: URL) throws {
        try PrivateFile.write(JSONEncoder().encode(self), to: url)
    }

    public mutating func add(_ reading: BalanceReading) {
        readings.append(reading)
        readings.sort { $0.readAt < $1.readAt }
        let own = readings.indices.filter { readings[$0].service == reading.service }
        for index in own.dropLast(Self.keptPerService).reversed() {
            readings.remove(at: index)
        }
    }

    public mutating func forget(_ service: BalanceService) {
        readings.removeAll { $0.service == service }
    }

    public func latest(_ service: BalanceService) -> BalanceReading? {
        readings.last { $0.service == service }
    }

    /// The day a balance runs out at the pace of the last two weeks of readings.
    /// `nil` when they span less than a day, when nothing was spent, and when it
    /// is more than a year away.
    ///
    /// Between two readings in which the balance went up, money was added and what
    /// was spent is not known: that stretch is left out.
    public func runsOut(_ service: BalanceService, currency: String) -> Date? {
        guard let last = latest(service), let left = last.money(in: currency), left > 0 else { return nil }
        let recent = readings.compactMap { reading -> (at: Date, amount: Double)? in
            guard reading.service == service, last.readAt.timeIntervalSince(reading.readAt) <= 14 * 86400
            else { return nil }
            return reading.money(in: currency).map { (reading.readAt, $0) }
        }
        var spent = 0.0
        var seconds = 0.0
        for (before, after) in zip(recent, recent.dropFirst()) where after.amount <= before.amount {
            spent += before.amount - after.amount
            seconds += after.at.timeIntervalSince(before.at)
        }
        guard seconds >= 86400, spent > 0 else { return nil }
        let remaining = left / (spent / seconds)
        return remaining <= 365 * 86400 ? last.readAt.addingTimeInterval(remaining) : nil
    }
}
