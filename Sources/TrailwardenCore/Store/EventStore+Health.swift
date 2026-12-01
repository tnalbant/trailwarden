// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import Foundation

/// An agent that used to run commands, whose sessions go on, and from which no
/// command has reached the index since `lastToolCall`. When the agent changes
/// its format the parser still finds the prompts but no longer the calls, and
/// the index looks quiet while the agent works; this is how that looks from
/// the index alone, whatever the agent and whatever changed.
public struct ToolCallStall: Sendable, Equatable {
    public let agent: Agent
    public let lastToolCall: Date
    /// Sessions with a prompt after the last call.
    public let sessionsSince: Int

    public init(agent: Agent, lastToolCall: Date, sessionsSince: Int) {
        self.agent = agent
        self.lastToolCall = lastToolCall
        self.sessionsSince = sessionsSince
    }
}

public extension EventStore {
    /// An agent with fewer calls than this has no habit to break.
    static let stallHistory = 20
    /// Sessions with a prompt and no call since the last one. A real index
    /// shows at most one (a closing question); a user can open two only to
    /// ask something. Opencode after its parts moved to their own table: three.
    static let stallSessions = 3

    /// Agents whose commands stopped reaching the index while their sessions
    /// went on, oldest stall first. One pass over the index.
    func toolCallStalls() throws -> [ToolCallStall] {
        let statement = try database.prepare("""
        WITH last AS (
            SELECT agent, MAX(ts) AS ts FROM events
            WHERE kind = 'tool_call' GROUP BY agent HAVING COUNT(*) >= ?
        )
        SELECT last.agent, last.ts, COUNT(DISTINCT events.session_id) FROM last
        JOIN events ON events.agent = last.agent AND events.kind = 'message'
            AND events.role = 'user' AND events.ts > last.ts
        GROUP BY last.agent HAVING COUNT(DISTINCT events.session_id) >= ?
        ORDER BY last.ts
        """)
        try statement.bind([.int(Self.stallHistory), .int(Self.stallSessions)])
        var stalls: [ToolCallStall] = []
        while try statement.step() {
            guard let agent = statement.text(0).flatMap(Agent.init(rawValue:)),
                  let ts = statement.double(1), let sessions = statement.int(2) else { continue }
            stalls.append(ToolCallStall(
                agent: agent,
                lastToolCall: Date(timeIntervalSince1970: ts),
                sessionsSince: sessions))
        }
        return stalls
    }
}
