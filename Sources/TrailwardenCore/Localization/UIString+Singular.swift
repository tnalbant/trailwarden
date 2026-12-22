// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import Foundation

public extension UIString {
    /// The text for a count of one, for a string whose only argument is that
    /// count. `Localizer.format` picks it on its own, so "1 messages" or
    /// "1 hallazgos críticos" cannot reach the screen through a forgotten
    /// call site. The singular is written out with the "1" in it.
    var singular: UIString? {
        switch self {
        case .inboxWaiting: .inboxWaitingOne
        case .messagesToday: .messagesTodayOne
        case .eventCount: .eventCountOne
        case .ruleHits: .ruleHitsOne
        case .filesCount: .filesCountOne
        case .daysLeft: .daysLeftOne
        case .activeDays: .activeDaysOne
        case .liveMoreFindings: .liveMoreFindingsOne
        case .counterCount: .counterCountOne
        case .reportShareFiles: .reportShareFilesOne
        case .inboxBacklogTitle: .inboxBacklogTitleOne
        case .cleanupNoticeMany: .cleanupNoticeOne
        case .changedFileEdits: .changedFileEditOne
        case .turnActions: .turnActionOne
        case .turnCommands: .turnCommandOne
        case .turnReads: .turnReadOne
        case .turnFindings: .turnFindingOne
        case .sessionEndedFiles: .sessionEndedFileOne
        case .sessionEndedWarnings: .sessionEndedWarningOne
        case .sessionEndedCriticals: .sessionEndedCriticalOne
        case .denySuggestFrom: .denySuggestFromOne
        case .sessionCritical: .sessionCriticalOne
        case .quotaHitsWeek: .quotaHitOnceWeek
        case .countSessions: .countSessionsOne
        case .countProjects: .countProjectsOne
        case .countToolCalls: .countToolCallsOne
        case .countModels: .countModelsOne
        case .countOwnPrices: .countOwnPricesOne
        case .countRecords: .countRecordsOne
        case .fromModels: .fromModelsOne
        case .liveCount: .liveCountOne
        default: nil
        }
    }
}

public extension Localizer {
    /// `format` with the arguments as an array, for callers that build them.
    func format(_ key: UIString, arguments: [CVarArg]) -> String {
        if arguments.count == 1, let count = arguments[0] as? Int, count == 1, let one = key.singular {
            return text(one)
        }
        // With a locale "%d" is grouped the way the language does it: 23.392, 23,392.
        return String(format: text(key), locale: locale, arguments: arguments)
    }
}
