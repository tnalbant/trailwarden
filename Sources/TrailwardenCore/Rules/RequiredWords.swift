// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import Foundation

/// The words a text must hold before a regular expression can match it.
///
/// `\bgit\s+push\b` can only match text that contains `git` and `push`; looking
/// for the two costs almost nothing, running the expression over a long command
/// line costs a lot, and most commands contain neither. `of(_:)` reads the
/// pattern and returns what every match contains, or `nil` when it can promise
/// nothing; the expression then always runs. It only ever errs that way: a
/// pattern it does not fully understand has no required words.
///
/// The words are lowercased ASCII and are meant to be looked for in lowercased
/// text, so they hold for a case-insensitive expression too (`LiteralScanner`
/// handles the few characters outside ASCII that fold into it).
indirect enum RequiredWords: Equatable, Sendable {
    case word(String)
    case all([RequiredWords])
    case any([RequiredWords])

    /// Shorter pieces are in nearly every command and would rule nothing out.
    static let minimumLength = 2

    static func of(_ pattern: String) -> RequiredWords? {
        var parser = Parser(Array(pattern.unicodeScalars))
        guard case let .some(.some(words)) = parser.alternation(), parser.isAtEnd else { return nil }
        return words
    }

    /// The same for a path glob, whose candidates are words of the command put
    /// through `normalizePathToken` and may be joined from two `cd` steps: a
    /// piece never spans a `/`, and never holds a character those steps add or
    /// take away.
    static func ofGlob(_ glob: String) -> RequiredWords? {
        var pieces = [""]
        for scalar in glob.unicodeScalars {
            let isPlain = scalar.isASCII && scalar.value > 0x20 && !"*?/~'\"<${}\\".unicodeScalars
                .contains(scalar)
            if isPlain {
                pieces[pieces.count - 1].unicodeScalars.append(scalar)
            } else {
                pieces.append("")
            }
        }
        return combined(pieces.filter { $0.count >= minimumLength }.map { .word($0.lowercased()) })
    }

    /// Everything in `parts` holds; `nil` when there is nothing.
    private static func combined(_ parts: [RequiredWords]) -> RequiredWords? {
        parts.count > 1 ? .all(parts) : parts.first
    }

    /// Reads the subset of ICU syntax the catalogue uses. Every method returns
    /// `nil` for anything outside it; a `.some(nil)` is syntax it knows and that
    /// promises nothing.
    private struct Parser {
        private let scalars: [Unicode.Scalar]
        private var index = 0

        init(_ scalars: [Unicode.Scalar]) {
            self.scalars = scalars
        }

        var isAtEnd: Bool {
            index == scalars.count
        }

        private var current: Unicode.Scalar? {
            index < scalars.count ? scalars[index] : nil
        }

        /// `a|b|c`: a match goes through one branch; one branch that promises
        /// nothing leaves the whole without a promise.
        mutating func alternation() -> RequiredWords?? {
            var branches: [RequiredWords?] = []
            while true {
                guard let branch = sequence() else { return nil }
                branches.append(branch)
                guard current == "|" else { break }
                index += 1
            }
            let promised = branches.compactMap(\.self)
            guard promised.count == branches.count else { return .some(nil) }
            return .some(promised.count == 1 ? promised[0] : .any(promised))
        }

        /// Items one after another: every one of them is part of the match.
        private mutating func sequence() -> RequiredWords?? {
            var parts: [RequiredWords] = []
            var run = ""
            func close() {
                if run.count >= RequiredWords.minimumLength {
                    parts.append(.word(run))
                }
                run = ""
            }
            while let scalar = current, scalar != "|", scalar != ")" {
                guard let item = item(), let least = quantifier() else { return nil }
                switch item {
                case let .literal(character) where least > 0:
                    run.append(character)
                    // `a+` may repeat: what follows need not touch this `a`.
                    if lastItemWasQuantified {
                        close()
                    }
                case let .group(words) where least > 0:
                    close()
                    if let words {
                        parts.append(words)
                    }
                default:
                    close()
                }
            }
            close()
            return .some(RequiredWords.combined(parts))
        }

        private enum Item {
            case literal(Character)
            case group(RequiredWords?)
            case other
        }

        private var lastItemWasQuantified = false

        private mutating func item() -> Item? {
            guard let scalar = current else { return nil }
            index += 1
            switch scalar {
            case "(": return group()
            case "[": return characterClass() ? .other : nil
            case "\\": return escape()
            case ".", "^", "$": return .other
            case "*", "+", "?", "{", "]", "}": return nil
            default:
                guard scalar.isASCII else { return .other }
                return .literal(Character(Unicode.Scalar(UInt8(scalar.value))).lowercasedASCII)
            }
        }

        private mutating func escape() -> Item? {
            guard let scalar = current else { return nil }
            index += 1
            switch scalar {
            case "b", "B", "s", "S", "d", "D", "w", "W", "A", "z", "Z", "G", "h", "H", "R", "v", "V",
                 "n", "r", "t", "f", "e", "a", "X",
                 "1", "2", "3", "4", "5", "6", "7", "8", "9":
                return .other
            default:
                // Escaped punctuation is itself; any other letter or digit
                // (`\x41`, `\p{…}`, `\Q…`) is syntax this reader does not know.
                guard scalar.isASCII, !scalar.properties.isAlphabetic, scalar != "0" else { return nil }
                return .literal(Character(scalar))
            }
        }

        private mutating func group() -> Item? {
            var isAssertion = false
            if current == "?" {
                index += 1
                guard let kind = current else { return nil }
                index += 1
                switch kind {
                case ":", ">":
                    break
                case "=", "!":
                    isAssertion = true
                case "<":
                    if current == "=" || current == "!" {
                        index += 1
                        isAssertion = true
                    } else {
                        guard skip(to: ">") else { return nil }
                    }
                case "i", "m", "s", "-":
                    // `(?-i:…)` scopes a flag to the group; `(?i)` sets it from here
                    // on. Neither changes which letters are there, only their case.
                    while let flag = current, "ims-".unicodeScalars.contains(flag) {
                        index += 1
                    }
                    if current == ")" {
                        index += 1
                        return .other
                    }
                    guard current == ":" else { return nil }
                    index += 1
                default:
                    return nil
                }
            }
            guard let words = alternation(), current == ")" else { return nil }
            index += 1
            // What an assertion looks at need not be part of the match, and a
            // negative one promises the opposite.
            return isAssertion ? .other : .group(words)
        }

        private mutating func skip(to end: Unicode.Scalar) -> Bool {
            while let scalar = current {
                index += 1
                if scalar == end {
                    return true
                }
            }
            return false
        }

        /// Steps over `[…]`; sets nest in ICU.
        private mutating func characterClass() -> Bool {
            if current == "^" {
                index += 1
            }
            guard current != "]" else { return false }
            var depth = 1
            while let scalar = current {
                index += 1
                switch scalar {
                case "\\": index += 1
                case "[": depth += 1
                case "]":
                    depth -= 1
                    if depth == 0 {
                        return index <= scalars.count
                    }
                default: break
                }
            }
            return false
        }

        /// The least number of repeats of the item before: 1 without a quantifier.
        private mutating func quantifier() -> Int? {
            lastItemWasQuantified = true
            var least: Int
            switch current {
            case "*", "?":
                index += 1
                least = 0
            case "+":
                index += 1
                least = 1
            case "{":
                index += 1
                var digits = ""
                while let scalar = current, ("0" ... "9").contains(scalar) {
                    digits.unicodeScalars.append(scalar)
                    index += 1
                }
                guard let number = Int(digits), skip(to: "}") else { return nil }
                least = number
            default:
                lastItemWasQuantified = false
                return 1
            }
            // Lazy (`+?`) and possessive (`++`) forms.
            if current == "?" || current == "+" {
                index += 1
            }
            return least
        }
    }
}

private extension Character {
    var lowercasedASCII: Character {
        guard let value = asciiValue, (0x41 ... 0x5A).contains(value) else { return self }
        return Character(Unicode.Scalar(value + 0x20))
    }
}

/// Finds which of a fixed list of words occur in a text, in one pass over its
/// bytes whatever the length of the list (Aho-Corasick: the state after a byte
/// is the longest start of any word that the text read so far ends with).
struct LiteralScanner: Sendable {
    /// Which words were found, one bit each.
    struct Found {
        fileprivate var bits: [UInt64]

        func contains(_ index: Int) -> Bool {
            bits[index >> 6] & (1 << UInt64(index & 63)) != 0
        }
    }

    /// 0 for a byte no word holds, else its column in `next`. Capitals share the
    /// column of their small letter.
    private let columns: [UInt8]
    private let columnCount: Int
    /// `next[state * columnCount + column]`; state 0 is "nothing started".
    private let next: [Int32]
    /// For each state, 0 or 1 + the index in `masks` of the words that end there.
    private let ending: [Int32]
    private let masks: [[UInt64]]
    private let maskLength: Int

    /// `words` are lowercased ASCII.
    init(_ words: [String]) {
        var columns = [UInt8](repeating: 0, count: 256)
        var used: UInt8 = 0
        for byte in words.joined().utf8 where columns[Int(byte)] == 0 {
            used += 1
            columns[Int(byte)] = used
        }
        for capital in UInt8(ascii: "A") ... UInt8(ascii: "Z") {
            columns[Int(capital)] = columns[Int(capital | 0x20)]
        }
        let width = Int(used) + 1
        let maskLength = (words.count + 63) >> 6

        // The words as a tree of their letters; -1 where no word goes on.
        var next = [Int32](repeating: -1, count: width)
        var found: [[UInt64]?] = [nil]
        for (index, word) in words.enumerated() {
            var state = 0
            for byte in word.utf8 {
                let slot = state * width + Int(columns[Int(byte)])
                if next[slot] < 0 {
                    next[slot] = Int32(found.count)
                    found.append(nil)
                    next.append(contentsOf: repeatElement(-1, count: width))
                }
                state = Int(next[slot])
            }
            var mask = found[state] ?? [UInt64](repeating: 0, count: maskLength)
            mask[index >> 6] |= 1 << UInt64(index & 63)
            found[state] = mask
        }

        // Breadth first: where a word does not go on, carry on with the longest
        // word start that the letters so far end with, which is already complete.
        var fallback = [Int](repeating: 0, count: found.count)
        var queue: [Int] = []
        for column in 0 ..< width {
            if next[column] > 0 {
                queue.append(Int(next[column]))
            } else {
                next[column] = 0
            }
        }
        var head = 0
        while head < queue.count {
            let state = queue[head]
            head += 1
            if let shorter = found[fallback[state]] {
                found[state] = zip(found[state] ?? [UInt64](repeating: 0, count: maskLength), shorter)
                    .map { $0 | $1 }
            }
            for column in 0 ..< width {
                let slot = state * width + column
                let other = next[fallback[state] * width + column]
                if next[slot] >= 0 {
                    fallback[Int(next[slot])] = Int(other)
                    queue.append(Int(next[slot]))
                } else {
                    next[slot] = other
                }
            }
        }

        var masks: [[UInt64]] = []
        ending = found.map { mask in
            guard let mask else { return 0 }
            masks.append(mask)
            return Int32(masks.count)
        }
        self.masks = masks
        self.columns = columns
        self.next = next
        self.maskLength = maskLength
        columnCount = width
    }

    /// `nil` when a text holds a character that a case-insensitive expression
    /// may match against ASCII letters (the Kelvin sign is a `k`, `ß` is `ss`):
    /// the caller then has to run its expressions.
    func scan(_ texts: some Sequence<String>) -> Found? {
        var found = Found(bits: [UInt64](repeating: 0, count: maskLength))
        for text in texts {
            var text = text
            let isASCII = text.withUTF8 { scan($0, into: &found) }
            if !isASCII, text.unicodeScalars.contains(where: Self.foldsIntoASCII) {
                return nil
            }
        }
        return found
    }

    /// The words in one text, for expressions that match ASCII letters only.
    func scanASCII(_ text: String) -> Found {
        var found = Found(bits: [UInt64](repeating: 0, count: maskLength))
        var text = text
        _ = text.withUTF8 { scan($0, into: &found) }
        return found
    }

    /// Whether every byte was ASCII.
    private func scan(_ bytes: UnsafeBufferPointer<UInt8>, into found: inout Found) -> Bool {
        var seen: UInt8 = 0
        columns.withUnsafeBufferPointer { columns in
            next.withUnsafeBufferPointer { next in
                ending.withUnsafeBufferPointer { ending in
                    var state = 0
                    for byte in bytes {
                        seen |= byte
                        state = Int(next[state * columnCount + Int(columns[Int(byte)])])
                        let mask = ending[state]
                        if mask != 0 {
                            for (index, bits) in masks[Int(mask) - 1].enumerated() {
                                found.bits[index] |= bits
                            }
                        }
                    }
                }
            }
        }
        return seen < 0x80
    }

    /// Characters outside ASCII whose case folding holds an ASCII letter.
    private static func foldsIntoASCII(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0xDF, 0x130, 0x149, 0x17F, 0x1F0, 0x1E96 ... 0x1E9E, 0x212A, 0xFB00 ... 0xFB06: true
        default: false
        }
    }
}
