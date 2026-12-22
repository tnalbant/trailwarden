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

    /// The end of a complete line: how many bytes and how many lines come before.
    struct Place: Sendable, Equatable {
        var offset: UInt64 = 0
        var lines = 0
    }

    static func forEachLine(
        at url: URL,
        maxLineBytes: Int = maxLineBytes,
        _ body: (Int, String) throws -> Void) throws
    {
        let end: (place: Place, unfinished: String?)
        if isCompressed(url) {
            end = try completeLines(of: .compressed(url), from: Place(), maxLineBytes: maxLineBytes, body)
        } else {
            let handle = try FileHandle(forReadingFrom: url)
            defer { try? handle.close() }
            end = try forEachCompleteLine(in: handle, from: Place(), maxLineBytes: maxLineBytes, body)
        }
        if let line = end.unfinished {
            try autoreleasepool { try body(end.place.lines + 1, line) }
        }
    }

    /// The lines after `start` that end in a newline. Returns the place after the
    /// last of them, to go on from when the file has grown, and what stands behind
    /// it: a line the agent is still writing, or one that never got its newline.
    static func forEachCompleteLine(
        in handle: FileHandle,
        from start: Place,
        maxLineBytes: Int = maxLineBytes,
        _ body: (Int, String) throws -> Void) throws -> (place: Place, unfinished: String?)
    {
        try handle.seek(toOffset: start.offset)
        return try completeLines(of: .plain(handle), from: start, maxLineBytes: maxLineBytes, body)
    }

    private enum Source {
        /// Read from where the handle stands.
        case plain(FileHandle)
        case compressed(URL)
    }

    private static func completeLines(
        of source: Source,
        from start: Place,
        maxLineBytes: Int,
        _ body: (Int, String) throws -> Void) throws -> (place: Place, unfinished: String?)
    {
        var buffer = Data()
        var place = start
        // Bytes of `buffer` already searched for a newline. A line of several
        // megabytes arrives over many chunks; without this every chunk would
        // search the whole unfinished line again.
        var searched = 0
        // Inside a line already over the limit: its bytes are dropped until the
        // newline that ends it.
        var dropping = false
        var dropped = 0

        func text(_ slice: Data) -> String {
            slice.count > maxLineBytes ? oversizedLine : String(decoding: slice, as: UTF8.self)
        }

        func deliver(_ slice: Data) throws {
            // What reading one line as JSON leaves behind is many times the line;
            // it goes with the line, not with the file.
            try autoreleasepool { try body(place.lines + 1, text(slice)) }
            place.lines += 1
            place.offset += UInt64(slice.count + 1)
        }

        func consume(_ incoming: Data) throws {
            var chunk = incoming
            if dropping {
                guard let newline = chunk.firstIndex(of: 0x0A) else {
                    dropped += chunk.count
                    return
                }
                dropping = false
                try body(place.lines + 1, oversizedLine)
                place.lines += 1
                place.offset += UInt64(dropped + chunk.distance(from: chunk.startIndex, to: newline) + 1)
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
                dropped = buffer.count
                buffer = Data()
                searched = 0
                dropping = true
            }
        }

        switch source {
        case let .plain(handle):
            while let chunk = try handle.read(upToCount: chunkSize), !chunk.isEmpty {
                try consume(chunk)
            }
        case let .compressed(url):
            try ZstdReader.forEachChunk(at: url, consume)
        }
        if dropping {
            return (place, oversizedLine)
        }
        return (place, buffer.isEmpty ? nil : text(buffer))
    }
}
