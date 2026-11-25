// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import Foundation

/// R31-R33: things that are only worrying in a row, judged inside one session.
/// They live outside `rules.json` like R29 and R30, and are always `warn`.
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
public enum SequenceRules {
    public static let ids = ["R31", "R32", "R33"]

    static let secretReadingRules: Set<String> = ["R4", "R11", "R12"]
    static let secretWindow: TimeInterval = 600
    static let deleteWindow: TimeInterval = 300
    static let deleteThreshold = 20
    static let moveWindow: TimeInterval = 600
    static let moveThreshold = 3
    /// The longest window: how far back a pass has to look for earlier events.
    static let lookBack: TimeInterval = 600

    /// The hits of every session in `sessionEvents`, each on the event that
    /// completes its sequence, oldest first. Sessions never mix.
    public static func hits(
        in sessionEvents: [Event],
        context: SideEffects.Context = SideEffects.Context()) -> [(eventID: String, hit: RiskHit)]
    {
        var found: [(ts: Date, id: String, hit: RiskHit)] = []
        for events in Dictionary(grouping: sessionEvents, by: \.sessionId).values {
            for (event, hit) in judge(events, context: context) {
                found.append((event.ts, event.id, hit))
            }
        }
        return found
            .sorted { $0.ts == $1.ts ? ($0.id, $0.hit.ruleId) < ($1.id, $1.hit.ruleId) : $0.ts < $1.ts }
            .map { ($0.id, $0.hit) }
    }

    private static func judge(_ events: [Event], context: SideEffects.Context) -> [(Event, RiskHit)] {
        let ordered = events.sorted { $0.ts == $1.ts ? $0.id < $1.id : $0.ts < $1.ts }
        var found: [(Event, RiskHit)] = []
        var secretReads: [Date] = []
        var deleteTimes: [Date] = []
        var firstLive = 0
        var moves: [String: [Date]] = [:]
        var seenPaths = Set<String>()

        for event in ordered {
            let facts = SequenceFacts(event, seen: &seenPaths, context: context)
            let ts = event.ts

            if facts.talksToRemoteHost {
                secretReads.removeAll { ts.timeIntervalSince($0) > secretWindow }
                if !secretReads.isEmpty {
                    found.append((
                        event,
                        hit("R31", "A secret was read, then something was sent to another machine")))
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
                      ts.timeIntervalSince(deleteTimes[firstLive]) > deleteWindow
                {
                    firstLive += 1
                }
                if deleteTimes.count - firstLive >= deleteThreshold, !deleted {
                    found.append((
                        event,
                        hit("R32", "Many files were deleted or overwritten in a few minutes")))
                    deleted = true
                    deleteTimes.removeAll()
                    firstLive = 0
                }
            }

            for destination in facts.moveDestinations {
                var times = (moves[destination] ?? []).filter { ts.timeIntervalSince($0) <= moveWindow }
                times.append(ts)
                if times.count >= moveThreshold {
                    found.append((event, hit("R33", "Several files were moved to the same place")))
                    times = []
                }
                moves[destination] = times
            }
        }
        // One hit per rule per event.
        var seen = Set<String>()
        return found.filter { seen.insert($0.0.id + $0.1.ruleId).inserted }
    }

    private static func hit(_ id: String, _ message: String) -> RiskHit {
        RiskHit(ruleId: id, severity: .warn, message: message)
    }
}
