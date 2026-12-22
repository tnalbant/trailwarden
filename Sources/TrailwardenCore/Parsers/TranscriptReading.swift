// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import Foundation

/// A parser in the middle of a transcript that is written line by line: what it
/// has to remember of the lines so far to understand the next one.
///
/// A value, so a copy is a place to come back to: the live guard keeps one per
/// transcript and reads only the lines an agent has added since.
protocol TranscriptReading: Sendable {
    /// The next line. A line that cannot be read is counted, never fatal.
    mutating func read(_ rawLine: String, number: Int)
    /// What the lines since the last call gave.
    mutating func take() -> ParseResult
}

/// A parser of transcripts that only grow, one line at a time.
protocol LineParser: AgentParser {
    associatedtype Reading: TranscriptReading
    /// At the start of `file`, before its first line.
    func reading(of file: URL) -> Reading
}

extension LineParser {
    func parseLines(of file: URL) throws -> ParseResult {
        var reading = reading(of: file)
        try JSONLReader.forEachLine(at: file) { number, line in
            reading.read(line, number: number)
        }
        return reading.take()
    }
}
