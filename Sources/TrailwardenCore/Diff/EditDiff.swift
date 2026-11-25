// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import Foundation

/// Unified diffs for the edits an agent made, stored on the event.
///
/// Parsers redact the old and new text first (`edit(path:old:new:)`), so a
/// secret in a rewritten `.env` never reaches a diff. Nothing here reads or
/// writes the files themselves: the diff is built from what the transcript says.
public enum EditDiff {
    /// The most a stored diff may take, marker included.
    public static let byteLimit = 16384
    /// More lines than this on either side: one whole-file hunk, no line matching.
    static let lineLimit = 4000
    static let contextLines = 3
    static let marker = "… (truncated)"

    private static let redactor = Redactor()

    private enum Op {
        case keep, remove, add
    }

    // MARK: - Building

    /// `--- a/<path>` / `+++ b/<path>` and hunks with three lines of context.
    public static func unified(path: String, old: String, new: String) -> String {
        var out = ["--- a/\(path)", "+++ b/\(path)"]
        let oldLines = lines(of: old)
        let newLines = lines(of: new)
        guard oldLines != newLines else { return out.joined(separator: "\n") }

        let ops: [(Op, String)] = if oldLines.count > lineLimit || newLines.count > lineLimit {
            oldLines.map { (.remove, $0) } + newLines.map { (.add, $0) }
        } else {
            sequence(oldLines, newLines)
        }
        out.append(contentsOf: hunks(from: ops))
        return out.joined(separator: "\n")
    }

    /// The diffs of one `MultiEdit` as a single diff: the first header, every hunk.
    public static func joined(_ diffs: [String]) -> String {
        var out: [String] = []
        for diff in diffs where !diff.isEmpty {
            var parts = diff.split(separator: "\n", omittingEmptySubsequences: false)
            if !out.isEmpty, parts.count >= 2, parts[0].hasPrefix("--- "), parts[1].hasPrefix("+++ ") {
                parts.removeFirst(2)
            }
            out.append(contentsOf: parts.map(String.init))
        }
        return out.joined(separator: "\n")
    }

    /// At most `byteLimit` bytes, cut after a whole line and ended with the
    /// truncation marker. Works on bytes, so a 5 MB diff costs one pass over the
    /// first 16 KB, not a split of everything.
    public static func capped(_ diff: String) -> (text: String, truncated: Bool) {
        guard diff.utf8.count > byteLimit else { return (diff, false) }
        let tail = "\n" + marker
        let budget = byteLimit - tail.utf8.count
        let head = Array(diff.utf8.prefix(budget + 1))
        // A line fits when its newline is inside the budget window.
        var kept: ArraySlice<UInt8> = []
        if let newline = head.lastIndex(of: UInt8(ascii: "\n")) {
            kept = head[..<newline]
        } else {
            // One line longer than the limit: cut at a character boundary.
            kept = head.prefix(budget)
            while !kept.isEmpty, String(bytes: kept, encoding: .utf8) == nil {
                kept = kept.dropLast()
            }
        }
        return (String(decoding: kept, as: UTF8.self) + tail, true)
    }

    /// What parsers store: old and new redacted, diffed, capped.
    static func edit(path: String, old: String, new: String) -> String {
        capped(redactedUnified(path: path, old: old, new: new)).text
    }

    /// A patch or diff text as the stored form: redacted, capped. Binary-looking
    /// text becomes a placeholder.
    static func stored(_ text: String) -> String {
        if looksBinary(text) {
            return placeholder(bytes: text.utf8.count)
        }
        return capped(redactor.redact(text)).text
    }

    /// The database binds text up to the first NUL, which would cut a diff
    /// without the truncation marker. Binary-looking content (a NUL, or many
    /// control characters) is therefore never diffed: one marked line instead.
    /// The NUL check covers the whole text (a NUL anywhere cuts the bind); the
    /// control-character ratio only looks at the first 8 KB.
    static func looksBinary(_ text: String) -> Bool {
        if text.utf8.contains(0) {
            return true
        }
        var controls = 0
        var total = 0
        for byte in text.utf8.prefix(8192) {
            total += 1
            if byte < 0x20, byte != 0x0A, byte != 0x0D, byte != 0x09 {
                controls += 1
            }
        }
        return total > 0 && controls * 10 > total
    }

    static func placeholder(bytes: Int) -> String {
        "binary content, \(bytes) bytes"
    }

    private static func redactedUnified(path: String, old: String, new: String) -> String {
        if looksBinary(old) || looksBinary(new) {
            let size = max(old.utf8.count, new.utf8.count)
            return "--- a/\(path)\n+++ b/\(path)\n" + placeholder(bytes: size)
        }
        return unified(path: path, old: redactor.redact(old), new: redactor.redact(new))
    }

    // MARK: - Line matching

    /// A trailing newline ends the last line; it does not start another.
    private static func lines(of text: String) -> [String] {
        if text.isEmpty {
            return []
        }
        var parts = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        if parts.last == "" {
            parts.removeLast()
        }
        return parts
    }

    /// Keep/remove/add per line. Shared head and tail are peeled off first,
    /// then the middle is matched with a longest-common-subsequence table.
    private static func sequence(_ old: [String], _ new: [String]) -> [(Op, String)] {
        var head = 0
        while head < old.count, head < new.count, old[head] == new[head] {
            head += 1
        }
        var tail = 0
        while tail < old.count - head, tail < new.count - head,
              old[old.count - 1 - tail] == new[new.count - 1 - tail]
        {
            tail += 1
        }
        let a = Array(old[head ..< old.count - tail])
        let b = Array(new[head ..< new.count - tail])

        var middle: [(Op, String)] = []
        if a.isEmpty || b.isEmpty {
            middle = a.map { (.remove, $0) } + b.map { (.add, $0) }
        } else {
            // table[i][j]: the common length of a[i...] and b[j...].
            let width = b.count + 1
            var table = [UInt16](repeating: 0, count: (a.count + 1) * width)
            for i in stride(from: a.count - 1, through: 0, by: -1) {
                for j in stride(from: b.count - 1, through: 0, by: -1) {
                    table[i * width + j] = a[i] == b[j]
                        ? table[(i + 1) * width + j + 1] + 1
                        : max(table[(i + 1) * width + j], table[i * width + j + 1])
                }
            }
            var i = 0, j = 0
            while i < a.count || j < b.count {
                if i < a.count, j < b.count, a[i] == b[j] {
                    middle.append((.keep, a[i]))
                    i += 1
                    j += 1
                } else if j == b
                    .count || (i < a.count && table[(i + 1) * width + j] >= table[i * width + j + 1])
                {
                    middle.append((.remove, a[i]))
                    i += 1
                } else {
                    middle.append((.add, b[j]))
                    j += 1
                }
            }
        }
        return old[..<head].map { (.keep, $0) } + middle + old[(old.count - tail)...].map { (.keep, $0) }
    }

    // MARK: - Hunks

    private static func hunks(from ops: [(Op, String)]) -> [String] {
        let changed = ops.indices.filter { ops[$0].0 != .keep }
        guard !changed.isEmpty else { return [] }

        // Changes closer than twice the context share one hunk.
        var ranges: [(start: Int, end: Int)] = []
        for index in changed {
            let start = max(0, index - contextLines)
            let end = min(ops.count, index + contextLines + 1)
            if let last = ranges.last, start <= last.end {
                ranges[ranges.count - 1].end = end
            } else {
                ranges.append((start, end))
            }
        }

        // Old and new line numbers at the start of every op.
        var oldAt = [Int](repeating: 0, count: ops.count + 1)
        var newAt = oldAt
        for (index, op) in ops.enumerated() {
            oldAt[index + 1] = oldAt[index] + (op.0 == .add ? 0 : 1)
            newAt[index + 1] = newAt[index] + (op.0 == .remove ? 0 : 1)
        }

        var out: [String] = []
        for range in ranges {
            let slice = ops[range.start ..< range.end]
            let oldCount = oldAt[range.end] - oldAt[range.start]
            let newCount = newAt[range.end] - newAt[range.start]
            let oldStart = oldCount == 0 ? oldAt[range.start] : oldAt[range.start] + 1
            let newStart = newCount == 0 ? newAt[range.start] : newAt[range.start] + 1
            out.append("@@ -\(oldStart),\(oldCount) +\(newStart),\(newCount) @@")
            for (op, text) in slice {
                switch op {
                case .keep: out.append(" " + text)
                case .remove: out.append("-" + text)
                case .add: out.append("+" + text)
                }
            }
        }
        return out
    }
}

// MARK: - From tool input

extension EditDiff {
    /// The diff of one edit tool call, whatever the agent calls its arguments:
    /// an old/new pair, a list of them (`edits`, a `MultiEdit`), or the whole
    /// new content (a write). Nil when the input holds none of these.
    static func fromToolInput(_ input: [String: Any], path: String?) -> String? {
        guard let path, !path.isEmpty else { return nil }
        func string(_ keys: [String], in object: [String: Any]) -> String? {
            keys.lazy.compactMap { object[$0] as? String }.first
        }
        let oldKeys = ["old_string", "oldString", "old_str", "oldText", "old_text"]
        let newKeys = ["new_string", "newString", "new_str", "newText", "new_text"]

        if let edits = input["edits"] as? [[String: Any]] {
            let diffs = edits.compactMap { edit -> String? in
                guard let new = string(newKeys, in: edit) else { return nil }
                return redactedUnified(path: path, old: string(oldKeys, in: edit) ?? "", new: new)
            }
            return diffs.isEmpty ? nil : capped(joined(diffs)).text
        }
        if let new = string(newKeys, in: input), let old = string(oldKeys, in: input) {
            return edit(path: path, old: old, new: new)
        }
        if let content = string(
            ["content", "file_text", "contents", "streamingContent", "contentsAfterEdit"],
            in: input)
        {
            return edit(path: path, old: "", new: content)
        }
        return nil
    }
}
