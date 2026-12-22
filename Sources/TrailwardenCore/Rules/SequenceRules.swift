// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import Foundation

/// R31-R33 and R35: things that are only worrying in a row, judged inside one
/// session. They live outside `rules.json` like R29 and R30. R31-R33 are `warn`
/// and never notify: a pattern to look at, which everyday work can also make.
/// R35 is `critical` and notifies like any critical finding: it is precise, and
/// the program it names is already running.
///
/// - R31: an event that reads a secret, then within 10 minutes a command that
///   talks to a non-local host. A secret read is a hit of the secret-reading
///   rules (R4 secret files, R11 environment files, R12 keychain) or a
///   `secretsFolder` side effect, whether or not an allowance covers that
///   single read: allowing a read is not allowing what follows it. The hit
///   goes on the network command, once per run of reads (the reads are used up).
/// - R32: 20 or more deletes or overwrites within 5 minutes. A unit is one
///   target of `rm`/`rmdir`/`unlink`/`trash`/`shred`/`srm`, one path of a delete
///   tool, one `*** Delete File:` entry of a Codex patch, or one whole-file
///   write (`Write`, `write_file`, `create_file`, `create`, `write`) over a path
///   the session had already touched (read, written or edited earlier in the
///   loaded events: a path that was never seen may be new, so it does not
///   count). A patch's other entries are edits, not overwrites. The hit goes on the event that
///   reaches 20; the count then starts over.
/// - R33: 3 or more `mv` commands with the same destination within 10 minutes.
///   The hit goes on the third; that destination then starts over.
/// - R35: something installed for the whole machine (an R34 hit), then within
///   30 minutes an app of the same name started: `open -a`, or a path into its
///   `.app`. Names match when, letters and digits only, one holds the other
///   (`google-chrome` and "Google Chrome"). Opening another app after an
///   install is everyday work and is not a hit. The hit goes on the launch,
///   once per install.
/// - R36: the agent's app told it to continue hours after the reader last
///   wrote, or after the reader dismissed its question (`AutoContinue`), and it
///   ran something. The hit goes on the first tool call after that continue,
///   once; a message from the reader in between ends it.
public enum SequenceRules {
    public static let ids = ["R31", "R32", "R33", "R35", AutoContinue.ruleID]
    /// The sequence rules that never notify live.
    public static let quietIDs: Set<String> = ["R31", "R32", "R33"]

    static let secretReadingRules: Set<String> = ["R4", "R11", "R12"]
    static let secretWindow: TimeInterval = 600
    static let deleteWindow: TimeInterval = 300
    static let deleteThreshold = 20
    static let moveWindow: TimeInterval = 600
    static let moveThreshold = 3
    /// A cask can take minutes to download before its app is first opened.
    static let installWindow: TimeInterval = 1800
    /// The longest window: how far back a pass has to look for earlier events.
    static let lookBack: TimeInterval = installWindow

    /// The hits of every session in `sessionEvents`, each on the event that
    /// completes its sequence, oldest first. Sessions never mix.
    public static func hits(
        in sessionEvents: [Event],
        context: SideEffects.Context = SideEffects.Context()) -> [(eventID: String, hit: RiskHit)]
    {
        var progress: [String: Progress] = [:]
        return hits(in: sessionEvents, context: context, progress: &progress)
    }

    /// `hits(in:)` for sessions read in parts: `progress` holds where each session
    /// stood after its last part, and the events given are the ones since.
    static func hits(
        in sessionEvents: [Event],
        context: SideEffects.Context,
        progress: inout [String: Progress]) -> [(eventID: String, hit: RiskHit)]
    {
        var found: [(ts: Date, id: String, hit: RiskHit)] = []
        let sessions = Dictionary(grouping: sessionEvents, by: \.sessionId)
            .map { (id: $0.key, events: $0.value, progress: progress[$0.key] ?? Progress()) }
        let judged = ParallelMap.map(sessions, chunk: 1) { session in
            var progress = session.progress
            let hits = progress.judge(session.events, context: context)
            return (id: session.id, hits: hits, progress: progress)
        }
        for session in judged {
            found += session.hits.map { ($0.0.ts, $0.0.id, $0.1) }
            progress[session.id] = session.progress
        }
        return found
            .sorted { $0.ts == $1.ts ? ($0.id, $0.hit.ruleId) < ($1.id, $1.hit.ruleId) : $0.ts < $1.ts }
            .map { ($0.id, $0.hit) }
    }

    /// What the events of one session so far mean for the next ones.
    struct Progress: Sendable {
        private var secretReads: [Date] = []
        private var deleteTimes: [Date] = []
        private var firstLive = 0
        private var moves: [String: [Date]] = [:]
        private var seenPaths = Set<String>()
        private var installs: [(name: String, ts: Date)] = []
        private var unwatched: AutoContinue.Mark?

        mutating func judge(_ events: [Event], context: SideEffects.Context) -> [(Event, RiskHit)] {
            let ordered = events.sorted { $0.ts == $1.ts ? $0.id < $1.id : $0.ts < $1.ts }
            var found: [(Event, RiskHit)] = []

            let read = ParallelMap.map(ordered, chunk: 256) { SequenceFacts($0, context: context) }
            for (event, facts) in zip(ordered, read) {
                var facts = facts
                facts.settle(seen: &seenPaths)
                let ts = event.ts

                if event.kind == .message, event.role == .user {
                    unwatched = nil
                } else if let mark = AutoContinue.mark(of: event) {
                    unwatched = mark.startsUnwatchedWork ? mark : nil
                } else if event.kind == .toolCall, let mark = unwatched {
                    let message = mark == .afterDismissal
                        ? AutoContinue.afterDismissalMessage : AutoContinue.unattendedMessage
                    found.append((event, SequenceRules.hit(AutoContinue.ruleID, message)))
                    unwatched = nil
                }

                if facts.talksToRemoteHost {
                    secretReads.removeAll { ts.timeIntervalSince($0) > SequenceRules.secretWindow }
                    if !secretReads.isEmpty {
                        found.append((
                            event,
                            SequenceRules.hit(
                                "R31",
                                "A secret was read, then something was sent to another machine")))
                        secretReads.removeAll()
                    }
                }
                if facts.readsSecret {
                    secretReads.append(ts)
                }

                var deleted = false
                for _ in 0 ..< facts.deletes {
                    deleteTimes.append(ts)
                    while firstLive < deleteTimes.count,
                          ts.timeIntervalSince(deleteTimes[firstLive]) > SequenceRules.deleteWindow
                    {
                        firstLive += 1
                    }
                    if deleteTimes.count - firstLive >= SequenceRules.deleteThreshold, !deleted {
                        found.append((
                            event,
                            SequenceRules.hit(
                                "R32",
                                "Many files were deleted or overwritten in a few minutes")))
                        deleted = true
                        deleteTimes.removeAll()
                        firstLive = 0
                    }
                }

                for destination in facts.moveDestinations {
                    var times = (moves[destination] ?? [])
                        .filter { ts.timeIntervalSince($0) <= SequenceRules.moveWindow }
                    times.append(ts)
                    if times.count >= SequenceRules.moveThreshold {
                        found.append((
                            event,
                            SequenceRules.hit("R33", "Several files were moved to the same place")))
                        times = []
                    }
                    moves[destination] = times
                }

                // Installed and started in one command is a hit too: add first.
                installs.removeAll { ts.timeIntervalSince($0.ts) > SequenceRules.installWindow }
                installs += facts.installedNames.map { ($0, ts) }
                if let index = installs.firstIndex(where: { installed in
                    facts.launchedApps.contains { SequenceRules.sameSoftware(installed.name, $0) }
                }) {
                    found.append((
                        event,
                        SequenceRules.hit("R35", "Something was installed and then started")))
                    installs.remove(at: index)
                }
            }
            // One hit per rule per event.
            var seen = Set<String>()
            return found.filter { seen.insert($0.0.id + $0.1.ruleId).inserted }
        }
    }

    /// Letters and digits only, one holds the other; four letters at least, so
    /// `go` or `jq` never stand for an app.
    static func sameSoftware(_ package: String, _ app: String) -> Bool {
        func key(_ text: String) -> String {
            String(text.lowercased().unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }
                .map(Character.init))
        }
        let package = key(package), app = key(app)
        guard package.count >= 4, app.count >= 4 else { return !package.isEmpty && package == app }
        return package.contains(app) || app.contains(package)
    }

    fileprivate static func hit(_ id: String, _ message: String) -> RiskHit {
        RiskHit(ruleId: id, severity: quietIDs.contains(id) ? .warn : .critical, message: message)
    }
}
