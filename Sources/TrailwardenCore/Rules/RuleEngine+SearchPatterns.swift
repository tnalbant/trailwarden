// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import Foundation

/// `grep -E "\.env|\.pem" notes.md`: what a search looks for is not a file.
extension RuleEngine {
    private static let searchTools: Set<String> = ["grep", "egrep", "fgrep", "zgrep", "rg", "ag", "ack"]
    /// Words that run the command after them.
    private static let leads: Set<String> = [
        "sudo", "env", "command", "time", "nohup", "exec", "xargs", "if", "while", "until", "then", "do",
        "else",
        "!",
        "(", "{"
    ]
    /// Flags whose value is a word of its own; the value is not the pattern.
    private static let valueFlags: Set<Character> = [
        "A",
        "B",
        "C",
        "m",
        "d",
        "D",
        "g",
        "t",
        "T",
        "j",
        "r",
        "M"
    ]
    private static let longValueFlags: Set<String> = [
        "--after-context", "--before-context", "--context", "--max-count", "--glob", "--iglob", "--type",
        "--type-not",
        "--threads", "--replace", "--max-depth", "--sort", "--color", "--colour", "--encoding", "--engine",
        "--max-columns"
    ]

    /// One command with the pattern of its search replaced by an empty pair of
    /// quotes; any other command unchanged.
    static func blankingSearchPattern(_ body: String) -> String {
        guard ["grep", "rg", "ag", "ack"].contains(where: { ASCIIScan.contains(body, $0) })
        else { return body }
        let words = shellWords(body)
        guard let (tool, start) = searchTool(in: words) else { return body }
        var result = body
        for range in patternRanges(in: words, from: start, tool: tool).reversed() {
            result.replaceSubrange(range, with: "''")
        }
        return result
    }

    /// The search tool a command runs, and the index of its first argument.
    private static func searchTool(in words: [ShellWord]) -> (tool: String, start: Int)? {
        var index = 0
        while index < words.count {
            let text = words[index].text
            let isAssignment = text.contains("=") && !text.hasPrefix("-")
            let isFlagOfLead = index > 0 && text.hasPrefix("-")
            guard leads.contains(text) || isAssignment || isFlagOfLead else { break }
            index += 1
        }
        guard index < words.count else { return nil }
        let first = words[index].text.trimmingCharacters(in: CharacterSet(charactersIn: "({"))
        let name = (first as NSString).lastPathComponent
        if name == "git" {
            return words[(index + 1)...].firstIndex { $0.text == "grep" }.map { ("grep", $0 + 1) }
        }
        return searchTools.contains(name) ? (name, index + 1) : nil
    }

    /// Where the patterns stand: after `-e` / `--regexp`, else the first word
    /// that is no flag. `-f file` and `--files` leave no pattern on the line.
    private static func patternRanges(
        in words: [ShellWord],
        from start: Int,
        tool: String) -> [Range<String.Index>]
    {
        var patterns: [Range<String.Index>] = []
        var firstPlain: Range<String.Index>?
        var namesPattern = false
        var index = start
        while index < words.count {
            let word = words[index]
            index += 1
            if word.text == "--" {
                firstPlain = firstPlain ?? (index < words.count ? words[index].range : nil)
                break
            }
            switch flag(word.text, tool: tool) {
            case .none:
                firstPlain = firstPlain ?? word.range
            case .plain:
                break
            case .takesValue:
                index += 1
            case .patternInside:
                namesPattern = true
                patterns.append(word.range)
            case .patternNext:
                namesPattern = true
                if index < words.count {
                    patterns.append(words[index].range)
                }
                index += 1
            case let .patternElsewhere(takesValue):
                namesPattern = true
                index += takesValue ? 1 : 0
            }
        }
        return namesPattern ? patterns : patterns + (firstPlain.map { [$0] } ?? [])
    }

    private enum Flag {
        case plain, takesValue, patternInside, patternNext
        case patternElsewhere(takesValue: Bool)
    }

    /// What a word means to a search tool; nil when it is no flag.
    private static func flag(_ text: String, tool: String) -> Flag? {
        guard text.hasPrefix("-"), text.count > 1, let last = text.last else { return nil }
        if text.hasPrefix("--") {
            switch text {
            case "--files": return .patternElsewhere(takesValue: false)
            case "--file": return .patternElsewhere(takesValue: true)
            case "--regexp": return .patternNext
            default: break
            }
            if text.hasPrefix("--file=") { return .patternElsewhere(takesValue: false) }
            if text.hasPrefix("--regexp=") { return .patternInside }
            return longValueFlags.contains(text) ? .takesValue : .plain
        }
        if last == "e" { return .patternNext }
        if last == "f" { return .patternElsewhere(takesValue: true) }
        // `grep -r` searches folders; `rg -r text` replaces with a text.
        let takesValue = valueFlags.contains(last) && (last != "r" || tool == "rg")
        return takesValue ? .takesValue : .plain
    }

    struct ShellWord {
        let text: String
        let range: Range<String.Index>
    }

    /// The words of one command as a shell would split them, quotes taken off,
    /// each with its place in `body`.
    static func shellWords(_ body: String) -> [ShellWord] {
        var words: [ShellWord] = []
        var text = ""
        var start: String.Index?
        var quote: Character?
        var index = body.startIndex
        func close(at end: String.Index) {
            if let begin = start {
                words.append(ShellWord(text: text, range: begin ..< end))
            }
            text = ""
            start = nil
        }
        while index < body.endIndex {
            let character = body[index]
            let next = body.index(after: index)
            if character == "\\", quote != "'", next < body.endIndex {
                start = start ?? index
                text.append(body[next])
                index = body.index(after: next)
                continue
            }
            if let open = quote {
                if character == open {
                    quote = nil
                } else {
                    text.append(character)
                }
            } else if character == "\"" || character == "'" {
                quote = character
                start = start ?? index
            } else if character.isWhitespace {
                close(at: index)
            } else {
                start = start ?? index
                text.append(character)
            }
            index = next
        }
        close(at: body.endIndex)
        return words
    }
}
