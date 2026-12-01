// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import Foundation
import TrailwardenCore

/// The one line a scan leaves under the menu bar summary. An agent read only
/// in part is named in words, before any other failure: a generic error would
/// hide it, and an index that looks complete would mislead.
enum ScanNotice {
    static func text(_ report: ScanReport, stalls: [ToolCallStall]) -> String? {
        if let gap = report.coverageGaps.first {
            return Lf(.coverageGap, [EventFormatting.agentLabel(gap.agent), gap.unread, gap.expected])
        }
        if let stall = stalls.first {
            return Lf(.toolCallStall, [
                EventFormatting.agentLabel(stall.agent), EventFormatting.day(stall.lastToolCall),
                stall.sessionsSince
            ])
        }
        return report.failures.first.map { TechnicalDetails.errorText(raw: $0) }
    }
}
