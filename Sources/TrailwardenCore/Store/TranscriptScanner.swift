// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import Foundation

/// One directory to watch, with the parser that understands its files.
public struct ScanRoot: Sendable {
    public let directory: URL
    public let parser: any AgentParser

    public var agent: Agent {
        parser.agent
    }

    public init(directory: URL, parser: any AgentParser) {
        self.directory = directory
        self.parser = parser
    }

    /// Agents whose history lives in a database rather than in files.
    public static func standardDatabases(agents: Set<Agent>? = nil) -> [DatabaseSource] {
        let sources = [
            DatabaseSource(database: HermesDatabaseParser.defaultURL, parser: HermesDatabaseParser()),
            DatabaseSource(database: OpencodeDatabaseParser.defaultURL, parser: OpencodeDatabaseParser()),
            DatabaseSource(database: CursorDatabaseParser.defaultURL, parser: CursorDatabaseParser())
        ]
        guard let agents, !agents.isEmpty else { return sources }
        return sources.filter { agents.contains($0.agent) }
    }

    /// The directories Trailwarden reads by default, optionally narrowed to
    /// the agents the user asked for.
    public static func standard(agents: Set<Agent>? = nil) -> [ScanRoot] {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let roots = [
            ScanRoot(
                directory: home.appendingPathComponent(".claude/projects", isDirectory: true),
                parser: ClaudeCodeParser()),
            ScanRoot(
                directory: home.appendingPathComponent(".codex/sessions", isDirectory: true),
                parser: CodexParser()),
            // Gemini CLI keeps one JSON document per session under tmp/<project>/chats.
            ScanRoot(
                directory: home.appendingPathComponent(".gemini/tmp", isDirectory: true),
                parser: GeminiCLIParser()),
            // Copilot CLI and the Copilot app: session-state/<session>/events.jsonl.
            ScanRoot(
                directory: home.appendingPathComponent(".copilot/session-state", isDirectory: true),
                parser: CopilotParser())
        ]
        guard let agents, !agents.isEmpty else { return roots }
        return roots.filter { agents.contains($0.agent) }
    }
}

/// Outcome of one scan pass.
public struct ScanReport: Sendable, Equatable {
    public var filesSeen = 0
    public var filesParsed = 0
    public var filesUnchanged = 0
    public var eventsStored = 0
    public var skippedLines = 0
    /// Files that could not be parsed at all; a broken file never aborts the scan.
    public var failures: [String] = []
    /// Sources that were read, but whose own record says it holds tool calls
    /// the parser could not read: the index is incomplete for that agent.
    public var coverageGaps: [CoverageGap] = []

    public init() {}
}

/// How far a scan has got. Measured in bytes as well as files: one long Codex
/// session can outweigh a thousand short ones, and a bar that waits on it at
/// 99 % says less than one that moves with the work.
public struct ScanProgress: Sendable, Equatable {
    public var filesDone = 0
    public var filesTotal = 0
    public var bytesDone: Int64 = 0
    public var bytesTotal: Int64 = 0

    public init(filesDone: Int = 0, filesTotal: Int = 0, bytesDone: Int64 = 0, bytesTotal: Int64 = 0) {
        self.filesDone = filesDone
        self.filesTotal = filesTotal
        self.bytesDone = bytesDone
        self.bytesTotal = bytesTotal
    }

    /// 0…1; an empty scan counts as finished.
    public var fraction: Double {
        guard bytesTotal > 0 else { return filesTotal == 0 ? 1 : Double(filesDone) / Double(filesTotal) }
        return min(1, Double(bytesDone) / Double(bytesTotal))
    }
}

/// Walks transcript directories and only re-parses files whose size or
/// modification time changed since the last pass.
public struct TranscriptScanner {
    private let store: EventStore
    private let redactor: Redactor
    private let rules: RuleEngine?
    private let archive: TranscriptArchive?
    private let protection: ProtectionJudge?

    public init(
        store: EventStore,
        redactor: Redactor = Redactor(),
        rules: RuleEngine? = nil,
        archive: TranscriptArchive? = nil,
        protection: ProtectionJudge? = nil)
    {
        self.store = store
        self.redactor = redactor
        self.rules = rules
        self.archive = archive
        self.protection = protection
    }

    public func scan(
        roots: [ScanRoot],
        databases: [DatabaseSource] = [],
        progress: ((ScanProgress) -> Void)? = nil) throws -> ScanReport
    {
        // Every full scan (CLI, Rescan, the live guard's catch-up) comes here.
        guard !store.isDemoIndex else { throw DemoIndexRefusal() }
        var report = ScanReport()
        // List first, so progress has a total to count against. Unchanged files
        // count too: they are skipped quickly, and leaving them out would make
        // the total shrink as the scan runs.
        let files = roots.flatMap { root in Self.transcripts(in: root).map { (root, $0.url, $0.size) } }
        let sources = databases.filter { FileManager.default.fileExists(atPath: $0.database.path) }
        var state = ScanProgress(
            filesTotal: files.count + sources.count,
            bytesTotal: files.reduce(0) { $0 + $1.2 } + sources.reduce(0) { $0 + Self.size(of: $1.database) })
        progress?(state)

        // A file that came back after being gone is read in full this pass.
        try? store.releaseReturnedSources(under: roots.map(\.directory))
        for batch in Self.batches(of: files.map { ($0.1, $0.0, $0.2) }) {
            // Reading, judging and masking need nothing from the index, so the files
            // of a batch are prepared side by side; they are stored one at a time.
            let work = batch.map { file in pending(file.url, root: file.root, report: &report) }
            let prepared = ParallelMap.map(work, chunk: 1) { [rules, redactor] file in
                file.map { Self.prepare($0, rules: rules, redactor: redactor) }
            }
            for (file, ready) in zip(batch, prepared) {
                if let ready {
                    autoreleasepool { save(ready, into: &report) }
                }
                state.filesDone += 1
                state.bytesDone += file.size
                progress?(state)
            }
        }
        for source in sources {
            scan(database: source, into: &report)
            state.filesDone += 1
            state.bytesDone += Self.size(of: source.database)
            progress?(state)
        }
        // Only a full pass may call a file gone; the live watcher sees files
        // mid-rewrite and must not flicker.
        do {
            try store.markMissingSources(under: roots.map(\.directory), now: Date())
        } catch {
            report.failures.append("missing sources: \(error)")
        }
        return report
    }

    /// Files in their order, as many at a time as fit in memory at once: a parsed
    /// transcript takes many times its size on disk, and Codex packs the older
    /// ones to a third or so.
    private static func batches(
        of files: [(url: URL, root: ScanRoot, size: Int64)]) -> [[(url: URL, root: ScanRoot, size: Int64)]]
    {
        let mostFiles = 16, mostBytes: Int64 = 32 << 20
        var result: [[(url: URL, root: ScanRoot, size: Int64)]] = []
        var bytes: Int64 = 0
        for file in files {
            let size = file.url.pathExtension == "zst" ? file.size * 3 : file.size
            if let last = result.last, last.count < mostFiles, bytes + size <= mostBytes {
                result[result.count - 1].append(file)
                bytes += size
            } else {
                result.append([file])
                bytes = size
            }
        }
        return result
    }

    private static func transcripts(in root: ScanRoot) -> [(url: URL, size: Int64)] {
        guard let enumerator = FileManager.default.enumerator(
            at: root.directory,
            includingPropertiesForKeys: Array(fileKeys)) else { return [] }
        var result: [(URL, Int64)] = []
        for case let url as URL in enumerator where root.parser.accepts(url) {
            let values = try? url.resourceValues(forKeys: fileKeys)
            guard values?.isRegularFile == true else { continue }
            result.append((url, Int64(values?.fileSize ?? 0)))
        }
        return result
    }

    private static func size(of url: URL) -> Int64 {
        Int64((try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0)
    }

    /// Agents that keep history in SQLite are read incrementally: only rows newer
    /// than the newest event already stored for that agent.
    private func scan(database source: DatabaseSource, into report: inout ScanReport) {
        guard FileManager.default.fileExists(atPath: source.database.path) else { return }
        report.filesSeen += 1

        do {
            let since = try store.latestTimestamp(agent: source.agent)
            let result = try source.parser.parse(database: source.database, since: since)
            report.coverageGaps.append(contentsOf: result.gaps)
            guard !result.events.isEmpty else {
                try store.markReread(agent: source.agent)
                report.filesParsed += 1
                return
            }
            let annotated = rules?.annotate(result.events) ?? result.events
            let masked = redactor.redactForIndex(annotated)
            let events = try rules?.annotateSequences(masked, store: store) ?? masked
            let stored = try store.insert(events: events)
            try store.setSessionTitles(result.titles)
            try store.insertQuota(result.quota)
            try store.recordSessionModes(result.modes)
            try store.markReread(agent: source.agent)
            report.filesParsed += 1
            report.eventsStored += stored
            report.skippedLines += result.skippedLines
        } catch {
            report.failures.append("\(source.database.lastPathComponent): \(error)")
        }
    }

    /// Re-reads only the files that changed, for the live watcher: no folder walk,
    /// so a pass costs one parse per file the agent just wrote. A path outside
    /// every root is ignored; a database path re-reads that database.
    public func scan(
        changed urls: [URL],
        roots: [ScanRoot],
        databases: [DatabaseSource] = []) -> ScanReport
    {
        var report = ScanReport()
        guard !store.isDemoIndex else {
            report.failures.append(DemoIndexRefusal().description)
            return report
        }
        var databasesToRead: [DatabaseSource] = []
        for url in urls {
            let path = url.standardizedFileURL.path
            if let source = databases.first(where: {
                let database = $0.database.standardizedFileURL.path
                return path == database || path == database + "-wal"
            }) {
                if !databasesToRead.contains(where: { $0.database == source.database }) {
                    databasesToRead.append(source)
                }
                continue
            }
            guard let root = roots.first(where: {
                path.hasPrefix($0.directory.standardizedFileURL.path + "/")
                    && $0.parser.accepts(url)
            }) else { continue }
            if let file = pending(url, root: root, report: &report) {
                save(Self.prepare(file, rules: rules, redactor: redactor), into: &report)
            }
        }
        for source in databasesToRead {
            scan(database: source, into: &report)
        }
        return report
    }

    private static let fileKeys: Set<URLResourceKey> = [
        .isRegularFileKey,
        .fileSizeKey,
        .contentModificationDateKey
    ]

    /// A transcript that changed since the last pass.
    private struct PendingFile: Sendable {
        let url: URL
        let root: ScanRoot
        let size: Int
        let mtime: Double
    }

    /// The same file read, judged and masked, or why it could not be.
    private struct PreparedFile: Sendable {
        let file: PendingFile
        let content: Result<Content, any Error>

        struct Content: Sendable {
            /// The parser's result without its events: they hold unmasked text.
            let parsed: ParseResult
            let masked: [Event]
        }
    }

    /// `nil` when the file is unchanged or no longer there.
    private func pending(_ url: URL, root: ScanRoot, report: inout ScanReport) -> PendingFile? {
        let values = try? url.resourceValues(forKeys: Self.fileKeys)
        guard values?.isRegularFile == true else { return nil }
        report.filesSeen += 1

        let size = values?.fileSize ?? 0
        let mtime = values?.contentModificationDate?.timeIntervalSince1970 ?? 0

        if let known = try? store.fileSignature(path: url.path),
           known.size == size,
           abs(known.mtime - mtime) < 0.5
        {
            report.filesUnchanged += 1
            // Back-fill: a file scanned before the archive was switched on, or
            // whose copy failed last time, gets its copy now.
            if let archive, archive.needsCopy(source: url, agent: root.agent, store: store) {
                archiveCopy(url, agent: root.agent, sessionID: known.sessionId, report: &report)
            }
            return nil
        }
        return PendingFile(url: url, root: root, size: size, mtime: mtime)
    }

    /// The part of a scan that does not touch the index.
    private static func prepare(_ file: PendingFile, rules: RuleEngine?, redactor: Redactor) -> PreparedFile {
        PreparedFile(file: file, content: Result {
            let result = try file.root.parser.parse(file: file.url)
            // Rules run on the raw text, then the store only ever sees the
            // masked copy: a hit carries its message, never the secret.
            let annotated = rules?.annotate(result.events) ?? result.events
            return PreparedFile.Content(
                parsed: ParseResult(
                    events: [],
                    skippedLines: result.skippedLines,
                    titles: result.titles,
                    quota: result.quota,
                    modes: result.modes),
                masked: redactor.redactForIndex(annotated))
        })
    }

    private func save(_ prepared: PreparedFile, into report: inout ScanReport) {
        let url = prepared.file.url, agent = prepared.file.root.agent
        do {
            let content = try prepared.content.get()
            let masked = content.masked
            // After the rules and the masking: R30 reads the snapshots, not the secrets.
            let guarded = try protection?.annotate(masked, store: store, rules: rules) ?? masked
            // Last: a sequence reads the hits the rules and R30 have settled.
            let events = try rules?.annotateSequences(guarded, store: store) ?? guarded
            let stored = try store.insert(events: events)
            try store.setSessionTitles(content.parsed.titles)
            try store.insertQuota(content.parsed.quota)
            try store.recordSessionModes(content.parsed.modes)
            // Before the signature is saved: a failed copy is retried next pass.
            archiveCopy(url, agent: agent, sessionID: events.first?.sessionId, report: &report)
            try store.recordScan(
                path: url.path,
                agent: agent,
                size: prepared.file.size,
                mtime: prepared.file.mtime,
                sessionId: events.first?.sessionId,
                events: stored,
                skipped: content.parsed.skippedLines)
            report.filesParsed += 1
            report.eventsStored += stored
            report.skippedLines += content.parsed.skippedLines
        } catch {
            report.failures.append("\(url.lastPathComponent): \(error)")
        }
    }

    private func archiveCopy(_ url: URL, agent: Agent, sessionID: String?, report: inout ScanReport) {
        guard let archive else { return }
        do {
            try archive.update(source: url, agent: agent, sessionID: sessionID, store: store)
        } catch {
            report.failures.append("archive \(url.lastPathComponent): \(error)")
        }
    }
}
