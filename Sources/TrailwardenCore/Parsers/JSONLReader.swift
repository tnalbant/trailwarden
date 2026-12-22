// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import Foundation

/// Streams a JSONL file line by line without loading it into memory.
///
/// Transcript files routinely grow past 100 MB, so the reader works on fixed
/// size chunks and only keeps the unfinished tail between reads. Line numbers
/// are physical (blank lines included) because event ids are derived from them.
/// A `.zst` file yields the same lines, in the same order, as its plain copy.
enum JSONLReader {
    static let chunkSize = 1 << 20

    /// `name.jsonl.zst` is read through the zstd decoder; everything else as is.
    static func isCompressed(_ url: URL) -> Bool {
        url.pathExtension == "zst"
    }

    /// The longest line read. The largest real transcript line seen was under
    /// 2 MB and an inline screenshot is a few MB; a file with no newline for a
    /// gigabyte (broken, or not a transcript) would otherwise all be buffered.
    static let maxLineBytes = 32 << 20

    /// What a parser gets in place of a line over the limit. Not JSON, so each
    /// parser counts it as a skipped line, and the line still takes its number.
    static let oversizedLine = "\u{1}trailwarden: line over the length limit, not read"

    static func forEachLine(
        at url: URL,
        maxLineBytes: Int = maxLineBytes,
        _ body: (Int, String) throws -> Void) throws
    {
        var buffer = Data()
        var lineNumber = 0
        // Bytes of `buffer` already searched for a newline. A line of several
        // megabytes arrives over many chunks; without this every chunk would
        // search the whole unfinished line again.
        var searched = 0
        // Inside a line already over the limit: its bytes are dropped until the
        // newline that ends it.
        var dropping = false

        func deliver(_ slice: Data) throws {
            lineNumber += 1
            // What reading one line as JSON leaves behind is many times the line;
            // it goes with the line, not with the file.
            try autoreleasepool {
                try body(
                    lineNumber,
                    slice.count > maxLineBytes ? oversizedLine : String(decoding: slice, as: UTF8.self))
            }
        }

        func consume(_ incoming: Data) throws {
            var chunk = incoming
            if dropping {
                guard let newline = chunk.firstIndex(of: 0x0A) else { return }
                dropping = false
                lineNumber += 1
                try body(lineNumber, oversizedLine)
                chunk = chunk.subdata(in: (newline + 1) ..< chunk.endIndex)
            }
            buffer.append(chunk)

            var lines: [Range<Int>] = []
            buffer.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
                guard let base = raw.baseAddress else { return }
                var start = 0
                var from = searched
                while from < raw.count,
                      let hit = memchr(base + from, 0x0A, raw.count - from)
                {
                    let newline = base.distance(to: UnsafeRawPointer(hit))
                    lines.append(start ..< newline)
                    start = newline + 1
                    from = start
                }
                searched = raw.count
            }

            let origin = buffer.startIndex
            for range in lines {
                try deliver(buffer[(origin + range.lowerBound) ..< (origin + range.upperBound)])
            }

            if let last = lines.last {
                buffer.removeSubrange(origin ..< (origin + last.upperBound + 1))
                searched -= last.upperBound + 1
            }
            // The unfinished line is already too long: stop keeping it.
            if buffer.count > maxLineBytes {
                buffer = Data()
                searched = 0
                dropping = true
            }
        }

        if isCompressed(url) {
            try ZstdReader.forEachChunk(at: url, consume)
        } else {
            let handle = try FileHandle(forReadingFrom: url)
            defer { try? handle.close() }
            while let chunk = try handle.read(upToCount: chunkSize), !chunk.isEmpty {
                try consume(chunk)
            }
        }

        if dropping {
            lineNumber += 1
            try body(lineNumber, oversizedLine)
        } else if !buffer.isEmpty {
            try deliver(buffer)
        }
    }
}
