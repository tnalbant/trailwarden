// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import Foundation

/// Byte-level forms of the Character-level scans the command parsers run on
/// every tool call, for speed on long command lines.
///
/// Each gives exactly the answer of the Character-level scan it replaces: the
/// byte path runs only on ASCII text, where every byte is one Character (`\r\n`
/// is one Character of two bytes, but both are whitespace and neither is a
/// separator or a needle) and Characters compare equal only when their bytes do,
/// and the Character-level scan runs otherwise. Text outside ASCII can differ:
/// a combining accent joins the `;` before it into one Character, and a Greek
/// question mark is canonically equal to `;`.
enum ASCIIScan {
    static func isASCII(_ text: some StringProtocol) -> Bool {
        text.utf8.allSatisfy { $0 < 0x80 }
    }

    /// `Character.isWhitespace` for an ASCII byte: tab, line feed, vertical tab,
    /// form feed, carriage return and space.
    static func isWhitespace(_ byte: UInt8) -> Bool {
        byte == 0x20 || (0x09 ... 0x0D).contains(byte)
    }

    /// What separates the words of a command line for `RuleEngine.tokens(in:)`:
    /// whitespace, `;`, `|` and `&`.
    static func isTokenSeparator(_ character: Character) -> Bool {
        character.isWhitespace || character == ";" || character == "|" || character == "&"
    }

    static func isTokenSeparator(_ byte: UInt8) -> Bool {
        isWhitespace(byte) || byte == 0x3B || byte == 0x7C || byte == 0x26
    }

    /// `text.split(whereSeparator: character)`, empty pieces dropped; `byte` is
    /// the same test for an ASCII byte.
    static func split(
        _ text: Substring,
        byte: (UInt8) -> Bool,
        character: (Character) -> Bool) -> [Substring]
    {
        guard isASCII(text) else { return text.split(whereSeparator: character) }
        let utf8 = text.utf8
        var pieces: [Substring] = []
        var start = utf8.startIndex
        var index = start
        while index != utf8.endIndex {
            if byte(utf8[index]) {
                if start != index {
                    pieces.append(Substring(utf8[start ..< index]))
                }
                start = utf8.index(after: index)
            }
            index = utf8.index(after: index)
        }
        if start != utf8.endIndex {
            pieces.append(Substring(utf8[start ..< utf8.endIndex]))
        }
        return pieces
    }

    /// `text.split(whereSeparator: \.isWhitespace)`.
    static func words(_ text: Substring) -> [Substring] {
        split(text, byte: isWhitespace, character: \.isWhitespace)
    }

    /// `text.split(separator: "\n", omittingEmptySubsequences: false)`. A line
    /// feed is a Character of its own unless a carriage return comes right
    /// before it, so without a carriage return the bytes split the same way,
    /// ASCII or not.
    static func lines(_ text: String) -> [Substring] {
        guard !text.utf8.contains(0x0D) else {
            return text.split(separator: "\n", omittingEmptySubsequences: false)
        }
        return text.utf8.split(separator: 0x0A, omittingEmptySubsequences: false).map { Substring($0) }
    }

    /// `text.contains(needle)` for an ASCII needle.
    static func contains(_ text: String, _ needle: String) -> Bool {
        guard isASCII(text), isASCII(needle) else { return text.contains(needle) }
        return containsBytes(text, needle)
    }

    /// `text.contains(character)` for an ASCII character.
    static func contains(_ text: some StringProtocol, _ character: Character) -> Bool {
        guard let byte = character.asciiValue, isASCII(text) else { return text.contains(character) }
        return text.utf8.contains(byte)
    }

    /// `line.trimmingCharacters(in: .whitespaces) == word`, without trimming an
    /// ASCII line that does not even contain the word.
    static func isLine(_ line: String, trimmedEqualTo word: String) -> Bool {
        if isASCII(line), isASCII(word), !containsBytes(line, word) {
            return false
        }
        return line.trimmingCharacters(in: .whitespaces) == word
    }

    /// Whether the UTF-8 of `needle` occurs in the UTF-8 of `text`: what a
    /// regular expression, or a search for `<`, `>` and `&` (no other character
    /// is canonically equal to them), needs before it can find `needle`.
    static func containsBytes(_ text: some StringProtocol, _ needle: String) -> Bool {
        let pattern = Array(needle.utf8)
        if let found = text.utf8.withContiguousStorageIfAvailable({ search($0, for: pattern) }) {
            return found
        }
        return Array(text.utf8).withUnsafeBufferPointer { search($0, for: pattern) }
    }

    private static func search(_ bytes: UnsafeBufferPointer<UInt8>, for pattern: [UInt8]) -> Bool {
        guard let first = pattern.first else { return true }
        guard bytes.count >= pattern.count else { return false }
        var index = 0
        let last = bytes.count - pattern.count
        while index <= last {
            if bytes[index] == first, bytes[index ..< index + pattern.count].elementsEqual(pattern) {
                return true
            }
            index += 1
        }
        return false
    }
}
