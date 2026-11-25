// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import Foundation

/// What an agent got done in one long, unattended stretch: the numbers behind
/// the optional "session finished" note.
public struct SessionEndedSummary: Sendable, Equatable {
    public let sessionID: String
    public let agent: Agent
    public let commands: Int
    public let filesChanged: Int
    public let warnings: Int
    public let criticals: Int
    /// The estimated API-equivalent dollars; nil when nothing could be priced.
    public let cost: Double?
    /// The newest event the summary covers: what `markNotified` records.
    public let lastEventTs: Date?

    public init(
        sessionID: String,
        agent: Agent,
        commands: Int,
        filesChanged: Int,
        warnings: Int,
        criticals: Int,
        cost: Double?,
        lastEventTs: Date? = nil)
    {
        self.sessionID = sessionID
        self.agent = agent
        self.commands = commands
        self.filesChanged = filesChanged
        self.warnings = warnings
        self.criticals = criticals
        self.cost = cost
        self.lastEventTs = lastEventTs
    }

    func costing(_ dollars: Double?) -> SessionEndedSummary {
        SessionEndedSummary(
            sessionID: sessionID, agent: agent, commands: commands, filesChanged: filesChanged,
            warnings: warnings, criticals: criticals, cost: dollars, lastEventTs: lastEventTs)
    }

    /// "Codex finished" and "412 commands · 23 files changed · 1 warning · ≈ $3.10".
    /// A part with a count of zero is left out, and so is an unknown cost.
    public func text(_ localizer: Localizer) -> (title: String, body: String) {
        func count(_ number: Int, one: UIString, many: UIString) -> String {
            number == 1 ? localizer.text(one) : localizer.format(many, number)
        }
        var parts: [String] = []
        if commands > 0 {
            parts.append(count(commands, one: .turnCommandOne, many: .turnCommands))
        }
        if filesChanged > 0 {
            parts.append(count(filesChanged, one: .sessionEndedFileOne, many: .sessionEndedFiles))
        }
        if criticals > 0 {
            parts.append(count(criticals, one: .sessionEndedCriticalOne, many: .sessionEndedCriticals))
        }
        if warnings > 0 {
            parts.append(count(warnings, one: .sessionEndedWarningOne, many: .sessionEndedWarnings))
        }
        if let cost {
            parts.append(localizer.format(.sessionEndedCost, Self.dollars(cost)))
        }
        return (
            localizer.format(.sessionEndedTitle, agent.displayName),
            parts.isEmpty ? localizer.format(.turnCommands, 0) : parts.joined(separator: " · "))
    }

    /// Whole dollars from $100, cents below, a cent floor under that: the same
    /// rounding the usage screen uses.
    static func dollars(_ value: Double) -> String {
        let locale = Locale(identifier: "en_US")
        switch value {
        case 100...:
            return "$" + value.formatted(.number.precision(.fractionLength(0)).locale(locale))
        case 0.01...:
            return "$" + value.formatted(.number.precision(.fractionLength(2)).locale(locale))
        case 0:
            return "$0"
        default:
            return "<$0.01"
        }
    }
}

/// Finds the sessions worth a "finished" note. Nothing here posts anything;
/// the app asks, posts, and then records that it did.
public enum SessionEnded {
    /// A session must have run at least this long ...
    static let minimumDuration: TimeInterval = 30 * 60
    /// ... done at least this many things ...
    static let minimumActions = 50
    /// ... and have been quiet for this long.
    static let quietFor: TimeInterval = 10 * 60
    /// A person who wrote anything in the last stretch of work was watching.
    static let watchedWindow: TimeInterval = 20 * 60
    /// Only sessions that went quiet within this long are looked at, so a check
    /// every minute never reads old history. A session that has been quiet for
    /// longer than this and was never announced stays unannounced: the note is
    /// news, not a record.
    static let horizon: TimeInterval = 24 * 60 * 60

    static func key(_ sessionID: String) -> String {
        "summary.notified.\(sessionID)"
    }

    /// The summaries that are due at `now`. A session that was announced is due
    /// again only for work after the point it covered, and only when that work
    /// is itself long enough and has gone quiet.
    public static func due(
        store: EventStore,
        now: Date,
        prices: PriceTable) throws -> [SessionEndedSummary]
    {
        try due(store: store, now: now, prices: { prices })
    }

    /// Same, but the price table is built only when some note is due, so a check
    /// every minute does not read price files for nothing.
    public static func due(
        store: EventStore,
        now: Date,
        prices: () -> PriceTable) throws -> [SessionEndedSummary]
    {
        var rejected: [String: Shape] = [:]
        return try due(store: store, now: now, prices: prices, rejected: &rejected)
    }

    /// A session's end and size as stored: while both stay the same, its events
    /// did not change and neither would a verdict on them.
    struct Shape: Equatable {
        let endedAt: Double
        let events: Int
    }

    /// Same, skipping each session in `rejected` whose shape is unchanged since
    /// it was found not worth a note, and recording the sessions found so now.
    /// Sessions no longer candidates are dropped from `rejected`.
    static func due(
        store: EventStore,
        now: Date,
        prices: () -> PriceTable,
        rejected: inout [String: Shape]) throws -> [SessionEndedSummary]
    {
        let candidates = try store.prepareRowStatement("""
        SELECT id, ended_at, event_count FROM sessions
        WHERE ended_at >= ? AND ended_at <= ? AND ended_at - started_at >= ?
        """)
        try candidates.bind([
            .double(now.addingTimeInterval(-horizon).timeIntervalSince1970),
            .double(now.addingTimeInterval(-quietFor).timeIntervalSince1970),
            .double(minimumDuration)
        ])
        var shapes: [String: Shape] = [:]
        while try candidates.step() {
            if let id = candidates.text(0), let ended = candidates.double(1) {
                shapes[id] = Shape(endedAt: ended, events: candidates.int(2) ?? 0)
            }
        }
        rejected = rejected.filter { shapes[$0.key] == $0.value }
        // Counts first: the cost is worked out only for the notes that are due.
        var drafts: [(summary: SessionEndedSummary, usage: [ModelUsage])] = []
        for (id, shape) in shapes.sorted(by: { $0.key < $1.key }) where rejected[id] == nil {
            if let draft = try summary(for: id, store: store) {
                drafts.append(draft)
            } else {
                rejected[id] = shape
            }
        }
        guard !drafts.isEmpty else { return [] }
        let table = prices()
        return drafts.map { draft in
            let estimate = draft.usage.isEmpty ? nil : table.estimate(draft.usage)
            return draft.summary.costing(estimate.flatMap { $0.pricedTokens > 0 ? $0.dollars : nil })
        }
    }

    /// Records that the note for everything up to `lastEventTs` was posted.
    public static func markNotified(_ id: String, lastEventTs: Date, store: EventStore) throws {
        try store.setMetaValue(String(lastEventTs.timeIntervalSince1970), for: key(id))
    }

    /// Records that `summary` was posted, so it is not due again until the agent
    /// works and goes quiet once more.
    public static func markNotified(_ summary: SessionEndedSummary, store: EventStore) throws {
        guard let last = summary.lastEventTs else { return }
        try markNotified(summary.sessionID, lastEventTs: last, store: store)
    }

    /// The note for one session without its cost, and the token usage the
    /// cost is worked out from; nil when the session is not worth a note.
    private static func summary(
        for sessionID: String,
        store: EventStore) throws -> (summary: SessionEndedSummary, usage: [ModelUsage])?
    {
        let covered = try store.metaValue(key(sessionID)).flatMap(Double.init) ?? -.infinity
        let statement = try store.prepareRowStatement("""
        SELECT \(EventStore.eventColumnsWithoutRaw) FROM events
        WHERE session_id = ? AND ts > ?
        ORDER BY ts ASC, id ASC
        """)
        try statement.bind([.text(sessionID), .double(covered)])
        var events: [Event] = []
        while try statement.step() {
            if let event = EventStore.event(from: statement) {
                events.append(event)
            }
        }
        guard let first = events.first?.ts, let last = events.last?.ts,
              let agent = events.first?.agent,
              last.timeIntervalSince(first) >= minimumDuration else { return nil }
        let watchedFrom = last.addingTimeInterval(-watchedWindow)
        guard !events.contains(where: { $0.role == .user && $0.ts >= watchedFrom }) else { return nil }

        var actions = 0, commands = 0, warnings = 0, criticals = 0
        var files = Set<String>()
        for event in events {
            for hit in event.activeRisk {
                switch hit.severity {
                case .critical: criticals += 1
                case .warn: warnings += 1
                case .info: break
                }
            }
            guard event.kind == .toolCall || event.kind == .fileChange else { continue }
            actions += 1
            if EventPresentation.verb(for: event) == .ran {
                commands += 1
            }
            if ChangeContext.isEdit(event) {
                files.formUnion(event.paths.filter { !$0.isEmpty })
            }
        }
        guard actions >= minimumActions else { return nil }

        let summary = SessionEndedSummary(
            sessionID: sessionID,
            agent: agent,
            commands: commands,
            filesChanged: files.count,
            warnings: warnings,
            criticals: criticals,
            cost: nil,
            lastEventTs: last)
        return (summary, EventStore.modelUsage(of: events.filter { $0.kind == .tokenUsage }))
    }
}

/// Runs the check and posts the notes. It does no locking around the store:
/// the caller serialises store access (the live worker holds its own lock
/// while calling `check`). Its only state, `stopped`, sits behind a private
/// leaf lock that is never held while anything else runs, so `stop()` can be
/// called from any thread, including from inside `post`, and cannot deadlock.
public final class SessionEndedNotifier: @unchecked Sendable {
    /// A note older than this is history: enabling the setting, or starting the
    /// app after a long absence, marks old sessions as covered without a banner.
    public static let freshNote: TimeInterval = 60 * 60

    private let store: EventStore
    private let isEnabled: @Sendable () -> Bool
    private let now: @Sendable () -> Date
    private let prices: @Sendable () -> PriceTable
    private let post: @Sendable (SessionEndedSummary) -> Void
    private let flag = NSLock()
    private var stopped = false
    /// Sessions already found not worth a note, by their shape at the time: one
    /// is read again only once it changes. Behind `flag`, like `stopped`.
    private var rejected: [String: SessionEnded.Shape] = [:]

    public init(
        store: EventStore,
        isEnabled: @escaping @Sendable () -> Bool,
        now: @escaping @Sendable () -> Date = { Date() },
        prices: @escaping @Sendable () -> PriceTable,
        post: @escaping @Sendable (SessionEndedSummary) -> Void)
    {
        self.store = store
        self.isEnabled = isEnabled
        self.now = now
        self.prices = prices
        self.post = post
    }

    /// After this, `check` posts nothing, even one already past its first test.
    public func stop() {
        flag.lock()
        stopped = true
        flag.unlock()
    }

    private var isActive: Bool {
        flag.lock()
        let running = !stopped
        flag.unlock()
        return running && isEnabled()
    }

    /// Posts a note for each due session. The setting and `stop()` are read
    /// again before every note, so a switch turned off mid-loop posts no more.
    public func check() {
        guard isActive else { return }
        flag.lock()
        var known = rejected
        flag.unlock()
        defer {
            flag.lock()
            rejected = known
            flag.unlock()
        }
        do {
            let moment = now()
            for summary in try SessionEnded.due(store: store, now: moment, prices: prices, rejected: &known) {
                guard isActive else { return }
                // Mark first: a note that fails to post is lost, a note posted
                // twice is noise, and the second is the worse error.
                try SessionEnded.markNotified(summary, store: store)
                if let last = summary.lastEventTs, moment.timeIntervalSince(last) <= Self.freshNote {
                    post(summary)
                }
            }
        } catch {
            NSLog("Trailwarden could not check for finished sessions: %@", String(describing: error))
        }
    }
}
