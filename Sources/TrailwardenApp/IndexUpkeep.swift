// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import Foundation
import TrailwardenCore

/// `EventStore.upkeep` as the app runs it, once per launch and off the main thread.
enum IndexUpkeep {
    /// Returns whether something a reader sees may be different now.
    static func run(at url: URL, rules: () throws -> [Rule] = RulePreferences.effectiveRules) -> Bool {
        do {
            let report = try EventStore.upkeep(at: url, rules: rules)
            if let records = report.regraded {
                RuleCheckStamp(date: Date(), records: records).save()
            }
            return report.changedAnything
        } catch {
            NSLog("Trailwarden could not check the stored history again: %@", String(describing: error))
            return false
        }
    }
}
