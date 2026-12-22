// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import CoreServices
import Foundation

/// Watches the transcript folders and reports which files changed, a moment
/// after the agent stops writing.
///
/// FSEvents is the kernel's own change journal: no polling, no timer, and no
/// cost while the agents are quiet. Bursts are coalesced — an agent appends a
/// line per tool call, and one pass per burst is enough.
public final class TranscriptWatcher: @unchecked Sendable {
    public typealias Handler = @Sendable ([URL]) -> Void

    private let directories: [URL]
    private let latency: TimeInterval
    private let accepts: @Sendable (URL) -> Bool
    private let handler: Handler
    private let queue = DispatchQueue(label: "app.trailwarden.watcher")
    private var stream: FSEventStreamRef?
    /// The folders `stream` covers.
    private var watched: Set<String> = []
    /// After `stop()`: a look for new folders that was under way opens nothing.
    private var isStopped = false

    /// - Parameters:
    ///   - directories: folders to watch, recursively; missing ones are skipped.
    ///   - latency: seconds FSEvents waits to batch changes before calling back.
    ///   - accepts: filter for changed files (e.g. `.jsonl` only).
    public init(
        directories: [URL],
        latency: TimeInterval = 1.0,
        accepts: @escaping @Sendable (URL) -> Bool,
        handler: @escaping Handler)
    {
        self.directories = directories
        self.latency = latency
        self.accepts = accepts
        self.handler = handler
        queue.setSpecific(key: Self.queueKey, value: ())
    }

    deinit {
        stop()
    }

    /// Starts watching. Returns `false` when none of the folders exist.
    @discardableResult
    public func start() -> Bool {
        queue.sync {
            isStopped = false
            return stream != nil || open(since: FSEventStreamEventId(kFSEventStreamEventIdSinceNow))
        }
    }

    /// Also watches the folders that appeared since `start()`: an agent installed
    /// or first run meanwhile. Returns them; nothing that changed in between is
    /// missed in the older ones. Costs one look per missing folder.
    public func addNewFolders() -> [URL] {
        queue.sync {
            guard !isStopped else { return [] }
            let new = directories.filter {
                !watched.contains($0.path) && FileManager.default.fileExists(atPath: $0.path)
            }
            guard !new.isEmpty else { return [] }
            var since = FSEventStreamEventId(kFSEventStreamEventIdSinceNow)
            if let stream {
                since = FSEventStreamGetLatestEventId(stream)
                close()
            }
            return open(since: since) ? new : []
        }
    }

    /// On `queue`.
    private func open(since: FSEventStreamEventId) -> Bool {
        let existing = directories.map(\.path).filter { FileManager.default.fileExists(atPath: $0) }
        guard !existing.isEmpty else { return false }

        var context = FSEventStreamContext(
            version: 0,
            info: Unmanaged.passUnretained(self).toOpaque(),
            retain: nil,
            release: nil,
            copyDescription: nil)
        let flags = UInt32(
            kFSEventStreamCreateFlagFileEvents
                | kFSEventStreamCreateFlagUseCFTypes
                | kFSEventStreamCreateFlagNoDefer)
        guard let created = FSEventStreamCreate(
            kCFAllocatorDefault,
            Self.callback,
            &context,
            existing as CFArray,
            since,
            latency,
            flags)
        else { return false }

        FSEventStreamSetDispatchQueue(created, queue)
        guard FSEventStreamStart(created) else {
            FSEventStreamInvalidate(created)
            FSEventStreamRelease(created)
            return false
        }
        stream = created
        watched = Set(existing)
        return true
    }

    /// On `queue`, for good until the next `start()`.
    private func end() {
        isStopped = true
        close()
    }

    /// On `queue`.
    private func close() {
        guard let stream else { return }
        FSEventStreamStop(stream)
        FSEventStreamInvalidate(stream)
        FSEventStreamRelease(stream)
        self.stream = nil
        watched = []
    }

    public func stop() {
        if DispatchQueue.getSpecific(key: Self.queueKey) != nil {
            end()
        } else {
            queue.sync { end() }
        }
    }

    public var isRunning: Bool {
        queue.sync { stream != nil }
    }

    private static let queueKey = DispatchSpecificKey<Void>()

    private func received(_ paths: [String]) {
        var seen = Set<String>()
        let changed = paths
            .filter { seen.insert($0).inserted }
            .map { URL(fileURLWithPath: $0) }
            .filter(accepts)
        if !changed.isEmpty {
            handler(changed)
        }
    }

    private static let callback: FSEventStreamCallback = { _, info, count, eventPaths, _, _ in
        guard let info else { return }
        let watcher = Unmanaged<TranscriptWatcher>.fromOpaque(info).takeUnretainedValue()
        let array = Unmanaged<CFArray>.fromOpaque(eventPaths).takeUnretainedValue() as NSArray
        let paths = (0 ..< count).compactMap { array[$0] as? String }
        watcher.received(paths)
    }
}

public extension TranscriptWatcher {
    /// A watcher over the standard transcript folders and the Hermes database,
    /// accepting only the files a scan would read.
    static func standard(latency: TimeInterval = 1.0, handler: @escaping Handler) -> TranscriptWatcher {
        let roots = ScanRoot.standard()
        let databases = ScanRoot.standardDatabases()
        let rootPaths = roots.map { ($0.directory.standardizedFileURL.path + "/", $0.parser) }
        let databasePaths = databases.map(\.database.standardizedFileURL.path)
        let directories = roots.map(\.directory) + databases.map { $0.database.deletingLastPathComponent() }
        return TranscriptWatcher(
            directories: directories,
            latency: latency,
            accepts: { url in
                let path = url.standardizedFileURL.path
                if databasePaths.contains(where: { path == $0 || path == $0 + "-wal" }) {
                    return true
                }
                return rootPaths.contains { prefix, parser in
                    path.hasPrefix(prefix) && parser.accepts(url)
                }
            },
            handler: handler)
    }
}
