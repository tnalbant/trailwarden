// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

@testable import TrailwardenCore
import XCTest

/// The byte-level scans must answer exactly as the Character-level ones they
/// stand in for, on ASCII and on text where bytes and Characters differ.
final class ASCIIScanTests: XCTestCase {
    private let samples: [String] = [
        "",
        " ",
        ";;&|",
        "cat ~/.zshrc 2>&1 | head",
        "a && b || c; d & e",
        "echo x\ty\u{0B}z\u{0C}w\rv",
        "line one\r\nline two\nline three\n",
        "\n\nlead and trail\n\n",
        "printf 'é' > ~/notes.txt",
        "a;\u{301}b|c",
        "x\u{00A0}y\u{2003}z",
        "git commit -m \"düzeltme\" && npm i -g x",
        "emoji 🧪;ok",
        "tab\u{85}next",
        "e\u{301}cho",
        "A=1 B==2 env sudo rm -rf /",
        "a\u{037E}b;c",
        "EO\u{212A}",
        "  EOF\t"
    ]

    func testSplitMatchesCharacterSplit() {
        let isSeparator: (Character) -> Bool = { $0 == ";" || $0 == "|" || $0 == "&" }
        for text in samples {
            XCTAssertEqual(
                ASCIIScan.split(
                    text[...],
                    byte: { $0 == 0x3B || $0 == 0x7C || $0 == 0x26 },
                    character: isSeparator),
                text.split(whereSeparator: isSeparator), text)
            XCTAssertEqual(ASCIIScan.words(text[...]), text.split(whereSeparator: \.isWhitespace), text)
            XCTAssertEqual(
                ASCIIScan.split(
                    text[...], byte: ASCIIScan.isTokenSeparator, character: ASCIIScan.isTokenSeparator),
                text.split(whereSeparator: ASCIIScan.isTokenSeparator), text)
        }
    }

    func testLinesMatchCharacterSplit() {
        for text in samples {
            XCTAssertEqual(
                ASCIIScan.lines(text),
                text.split(separator: "\n", omittingEmptySubsequences: false), text)
        }
    }

    func testContainsMatchesCharacterContains() {
        let needles = [">", "=", "\"", "'", "-m", "echo", "printf", ">&", "&>", "<<", "é"]
        for text in samples {
            for needle in needles {
                XCTAssertEqual(ASCIIScan.contains(text, needle), text.contains(needle), "\(text) / \(needle)")
                // For the needles it guards, a Character-level match is always a byte-level one.
                if [">&", "&>", "<<"].contains(needle), text.contains(needle) {
                    XCTAssertTrue(ASCIIScan.containsBytes(text, needle), "\(text) / \(needle)")
                }
            }
            for character: Character in [">", "<", "=", ";"] {
                XCTAssertEqual(
                    ASCIIScan.contains(text, character), text.contains(character), "\(text) / \(character)")
            }
        }
    }

    func testTrimmedLineMatchesTrimmingCompare() {
        for text in samples {
            for word in ["EOF", "EOK", "x", "\u{212A}"] {
                XCTAssertEqual(
                    ASCIIScan.isLine(text, trimmedEqualTo: word),
                    text.trimmingCharacters(in: .whitespaces) == word, "\(text) / \(word)")
            }
        }
    }

    func testContainsBytesFindsAndMisses() {
        XCTAssertTrue(ASCIIScan.containsBytes("cat <<'EOF'", "<<"))
        XCTAssertTrue(ASCIIScan.containsBytes("EOF", "EOF"))
        XCTAssertFalse(ASCIIScan.containsBytes("EO", "EOF"))
        XCTAssertFalse(ASCIIScan.containsBytes("cat < x", "<<"))
        XCTAssertTrue(ASCIIScan.containsBytes("anything", ""))
    }
}
