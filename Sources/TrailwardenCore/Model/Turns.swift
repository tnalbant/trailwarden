// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import Foundation

/// What an agent did between two prompts, in counts.
public struct TurnSummary: Sendable, Equatable {
    public let edits: Int
    public let commands: Int
    public let reads: Int
    /// Rule hits no allowance covers.
    public let findings: Int
    /// Every action counted: edits, commands, reads, searches and other tool
    /// calls. Results, reasoning and the agent's text are not actions.
    public let total: Int

    public init(edits: Int, commands: Int, reads: Int, findings: Int, total: Int) {
        self.edits = edits
        self.commands = commands
        self.reads = reads
        self.findings = findings
        self.total = total
    }
}

/// One prompt, what the agent did about it, and what it said at the end.
public struct Turn: Sendable, Identifiable {
    /// The first event's id.
    public let id: String
    /// Nil for events that come before the session's first prompt.
    public let prompt: Event?
    public let actions: [Event]
    public let reply: Event?
    public let summary: TurnSummary
}

public enum Turns {
    /// Splits chronologically ordered events of one session into turns. A turn
    /// starts at each user message; the last assistant message before the next
    /// one is its reply, and everything else (earlier assistant text, tool
    /// calls, results, reasoning) is its actions.
    public static func build(_ events: [Event]) -> [Turn] {
        var turns: [Turn] = []
        var chunk: [Event] = []
        for event in events {
            if event.kind == .message, event.role == .user, !chunk.isEmpty {
                turns.append(makeTurn(chunk))
                chunk = []
            }
            chunk.append(event)
        }
        if !chunk.isEmpty {
            turns.append(makeTurn(chunk))
        }
        return turns
    }

    private static func makeTurn(_ chunk: [Event]) -> Turn {
        var rest = chunk
        var prompt: Event?
        if let first = rest.first, first.kind == .message, first.role == .user {
            prompt = first
            rest.removeFirst()
        }
        var reply: Event?
        if let index = rest.lastIndex(where: { $0.kind == .message && $0.role == .assistant }) {
            reply = rest.remove(at: index)
        }
        return Turn(
            id: chunk[0].id, prompt: prompt, actions: rest, reply: reply, summary: summarize(rest))
    }

    private static func summarize(_ actions: [Event]) -> TurnSummary {
        var edits = 0, commands = 0, reads = 0, findings = 0, total = 0
        for event in actions where event.kind == .toolCall || event.kind == .fileChange {
            total += 1
            findings += event.activeRisk.count
            switch EventPresentation.verb(for: event) {
            case .edited, .wrote: edits += 1
            case .ran: commands += 1
            case .read, .searched: reads += 1
            default: break
            }
        }
        return TurnSummary(
            edits: edits, commands: commands, reads: reads, findings: findings, total: total)
    }
}
