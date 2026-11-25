// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import Foundation

extension EventQuery {
    /// SQL for the filters that only the search box uses. Values are bound, never
    /// spliced in; `LIKE` wildcards in a project name are escaped.
    func searchConditions() -> [(sql: String, values: [SQLValue])] {
        var result: [(String, [SQLValue])] = []
        if let filters = projectFilters, !filters.isEmpty {
            var parts: [String] = []
            var values: [SQLValue] = []
            for filter in filters {
                let escaped = Self.escapeLike(filter)
                if filter.contains("/") {
                    let base = filter.count > 1 && filter.hasSuffix("/") ? String(filter.dropLast()) : filter
                    parts.append("(events.cwd = ? OR events.cwd LIKE ? ESCAPE '\\')")
                    values.append(.text(base))
                    values.append(.text(Self.escapeLike(base) + "/%"))
                } else {
                    parts.append("events.cwd LIKE ? ESCAPE '\\'")
                    values.append(.text("%/" + escaped))
                }
            }
            result.append(("(" + parts.joined(separator: " OR ") + ")", values))
        }
        if let ids = ruleIDs, !ids.isEmpty {
            let placeholders = ids.map { _ in "?" }.joined(separator: ",")
            result.append((
                """
                EXISTS (SELECT 1 FROM json_each(events.risk) AS hit
                WHERE json_extract(hit.value, '$.ruleId') IN (\(placeholders))
                AND COALESCE(json_extract(hit.value, '$.allowed'), 0) = 0)
                """,
                ids.map { .text($0) }))
        }
        return result
    }

    private static func escapeLike(_ text: String) -> String {
        text.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "%", with: "\\%")
            .replacingOccurrences(of: "_", with: "\\_")
    }
}
