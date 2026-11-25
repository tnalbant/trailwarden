// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import Foundation

/// A deliberately tiny TOML reader: `key = "string"`, `key = true|false` and
/// `[table]` header lines. Anything else is ignored.
enum TOMLLite {
    /// Top-level keys only (before the first `[table]`), values as strings.
    static func topLevel(_ text: String) -> [String: String] {
        var result: [String: String] = [:]
        for raw in text.split(whereSeparator: \.isNewline) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("[") {
                break
            }
            guard let equals = line.firstIndex(of: "="), !line.hasPrefix("#") else { continue }
            let key = line[..<equals].trimmingCharacters(in: .whitespaces)
            guard !key.isEmpty, key.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "_" || $0 == "-" })
            else { continue }
            let value = line[line.index(after: equals)...].trimmingCharacters(in: .whitespaces)
            if let parsed = parse(value) {
                result[key] = parsed
            }
        }
        return result
    }

    private static func parse(_ value: String) -> String? {
        if value.hasPrefix("\"") {
            guard let close = value.dropFirst().firstIndex(of: "\"") else { return nil }
            return String(value[value.index(after: value.startIndex) ..< close])
        }
        let word = value.prefix { !$0.isWhitespace && $0 != "#" }
        return word == "true" || word == "false" ? String(word) : nil
    }
}
