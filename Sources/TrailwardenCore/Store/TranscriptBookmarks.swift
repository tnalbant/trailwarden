// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import CryptoKit
import Foundation

/// Where the live passes stopped in each transcript, so that the next one reads
/// only what the agent has added. A long session is tens of megabytes, and it
/// grows by a line every few seconds.
///
/// A bookmark holds as long as the file only grew and the rules stayed the same;
/// otherwise, and whenever something about a pass went wrong, the transcript is
/// read whole again. Kept in memory only, so that also happens once per launch.
///
/// Belongs to one index. Not thread-safe: the owner calls it from one queue or
/// under its own lock.
public final class TranscriptBookmarks {
    /// More sessions than anyone runs side by side.
    static let limit = 32

    private var bookmarks: [String: (bookmark: Bookmark, use: Int)] = [:]
    private var uses = 0

    public init() {}

    /// Takes the bookmark of a file out: it goes back in only when the pass that
    /// used it has stored everything it read.
    func take(_ path: String) -> Bookmark? {
        bookmarks.removeValue(forKey: path)?.bookmark
    }

    func keep(_ bookmark: Bookmark, for path: String) {
        uses += 1
        bookmarks[path] = (bookmark, uses)
        if bookmarks.count > Self.limit, let oldest = bookmarks.min(by: { $0.value.use < $1.value.use }) {
            bookmarks[oldest.key] = nil
        }
    }

    /// A place in one transcript, and all that the lines before it mean for the
    /// lines after it.
    struct Bookmark: Sendable {
        var reading: any TranscriptReading
        /// The engine the lines so far were judged with.
        let rules: UUID?
        var place = JSONLReader.Place()
        var seen = RuleEngine.SeenSituations()
        var sequences: [String: SequenceRules.Progress] = [:]
        /// Calls stored without their result: whether a forbidden one ran (R30)
        /// is known only when the result comes.
        var openCalls: [Event] = []
        /// Of the first event: the session the file belongs to.
        var sessionID: String?
        var events = 0
        var skippedLines = 0
        private var file: FileMark?

        init(reading: any TranscriptReading, rules: UUID?) {
            self.reading = reading
            self.rules = rules
        }

        /// Moves to `place`, which has just been read from `handle`.
        mutating func move(to place: JSONLReader.Place, in handle: FileHandle) throws {
            self.place = place
            file = try FileMark(handle, before: place.offset)
        }

        /// Whether `handle` is the same file with the same bytes before the place.
        func holds(in handle: FileHandle, rules: UUID?) -> Bool {
            guard self.rules == rules, let file else { return false }
            return (try? FileMark(handle, before: place.offset)) == file
        }
    }

    /// Tells a file that grew from one that was replaced or rewritten. Agents that
    /// take something back cut the end off and write on, so the bytes just before
    /// the place are the ones to compare; reading all of them would cost what the
    /// bookmark saves.
    private struct FileMark: Sendable, Equatable {
        static let length: UInt64 = 4096

        let device: Int32
        let number: UInt64
        let digest: SHA256.Digest

        /// Throws when the file ends before `offset`.
        init(_ handle: FileHandle, before offset: UInt64) throws {
            var status = stat()
            guard fstat(handle.fileDescriptor, &status) == 0 else { throw CocoaError(.fileReadUnknown) }
            let length = min(offset, Self.length)
            try handle.seek(toOffset: offset - length)
            let bytes = try handle.read(upToCount: Int(length)) ?? Data()
            guard bytes.count == Int(length) else { throw CocoaError(.fileReadCorruptFile) }
            device = status.st_dev
            number = status.st_ino
            digest = SHA256.hash(data: bytes)
        }
    }
}
