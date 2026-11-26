// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import Foundation

/// When the past warnings were last checked against the current rules, and how
/// many records that pass covered. Kept in `UserDefaults` so the Rules tab can
/// say "Last checked" before the next pass has run; nothing is shown before the
/// first one.
public struct RuleCheckStamp: Codable, Equatable, Sendable {
    public let date: Date
    public let records: Int

    public init(date: Date, records: Int) {
        self.date = date
        self.records = records
    }

    public static let defaultsKey = "ruleCheckStamp"

    public static func load(from defaults: UserDefaults = .standard) -> RuleCheckStamp? {
        guard let data = defaults.data(forKey: defaultsKey) else { return nil }
        return try? JSONDecoder().decode(RuleCheckStamp.self, from: data)
    }

    public func save(to defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(self) {
            defaults.set(data, forKey: Self.defaultsKey)
        }
    }
}
