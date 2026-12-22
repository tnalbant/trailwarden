// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import Foundation

/// The hours in which a provider charges its full rate, and what it charges in
/// the others. DeepSeek does this since August 2026.
public struct PeakPricing: Sendable, Equatable {
    /// The share of the full rate charged outside `hours`: 0.5 is half price.
    public var offPeak: Double
    /// Full-rate hours of the day in UTC, Monday to Friday. Public holidays the
    /// provider exempts are not known here, so those days read a little high.
    public var hours: Set<Int>

    public init(offPeak: Double, hours: Set<Int>) {
        self.offPeak = offPeak
        self.hours = hours
    }

    func isPeak(_ date: Date) -> Bool {
        let hour = Int((date.timeIntervalSince1970 / 3600).rounded(.down))
        let day = Int((Double(hour) / 24).rounded(.down))
        // 1 January 1970 was a Thursday; 0 is Sunday.
        let weekday = ((day + 4) % 7 + 7) % 7
        return (1 ... 5).contains(weekday) && hours.contains(hour - day * 24)
    }
}

/// What a model cost and costs, day by day. Prices change, and usage from before
/// a change keeps the rate it had on its own day.
public struct PriceSchedule: Sendable, Equatable {
    public struct Step: Sendable, Equatable {
        /// The first day of this rate, at 00:00 UTC. The oldest step also covers
        /// everything before it.
        public var from: Date
        /// The full rate: the one charged in peak hours, where there are any.
        public var price: ModelPrice
        public var peak: PeakPricing?

        public init(from: Date = .distantPast, price: ModelPrice, peak: PeakPricing? = nil) {
            self.from = from
            self.price = price
            self.peak = peak
        }
    }

    /// Never empty, oldest first.
    public let steps: [Step]

    /// One rate for all time.
    public init(_ price: ModelPrice) {
        steps = [Step(price: price)]
    }

    /// `nil` without a step.
    public init?(steps: [Step]) {
        guard !steps.isEmpty else { return nil }
        self.steps = steps.sorted { $0.from < $1.from }
    }

    /// Whether the time of use makes no difference.
    var isConstant: Bool {
        steps.count == 1 && steps[0].peak == nil
    }

    /// The step in force at a moment.
    public func step(at date: Date) -> Step {
        steps.last { $0.from <= date } ?? steps[0]
    }

    /// The rate charged at a moment, peak hours included.
    public func price(at date: Date) -> ModelPrice {
        let step = step(at: date)
        guard let peak = step.peak, !peak.isPeak(date) else { return step.price }
        return step.price.scaled(by: peak.offPeak)
    }
}
