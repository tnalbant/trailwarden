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
    /// Further text blocks of the same prompt record. Claude Code often puts
    /// injected context first and what was typed later, so none is dropped.
    public let extraPrompts: [Event]
    public let actions: [Event]
    public let reply: Event?
    public let summary: TurnSummary
}

public enum Turns {
    /// Whether any event is a prompt. Without one (rows indexed before roles
    /// existed, whose transcripts are gone) turns would fold the whole session
    /// into one prompt-less turn, so the timeline shows the flat stream.
    public static func hasPrompts(_ events: [Event]) -> Bool {
        events.contains { $0.kind == .message && $0.role == .user }
    }

    /// Splits chronologically ordered events of one session into turns. A turn
    /// starts at each user message; the last assistant message before the next
    /// one is its reply, and everything else (earlier assistant text, tool
    /// calls, results, reasoning) is its actions.
    public static func build(_ events: [Event]) -> [Turn] {
        var turns: [Turn] = []
        var chunk: [Event] = []
        for event in events {
            // Consecutive user messages (one record with several text blocks) are
            // one prompt, not an empty turn followed by another.
            let onlyPrompts = chunk.allSatisfy { $0.kind == .message && $0.role == .user }
            if event.kind == .message, event.role == .user, !chunk.isEmpty, !onlyPrompts {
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
        var extraPrompts: [Event] = []
        if prompt != nil {
            while let next = rest.first, next.kind == .message, next.role == .user {
                extraPrompts.append(rest.removeFirst())
            }
        }
        var reply: Event?
        if let index = rest.lastIndex(where: { $0.kind == .message && $0.role == .assistant }) {
            reply = rest.remove(at: index)
        }
        return Turn(
            id: chunk[0].id, prompt: prompt, extraPrompts: extraPrompts, actions: rest, reply: reply,
            summary: summarize(rest))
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

/// One line of the flattened conversation list. Flat rows let the list stay
/// lazy even when a turn with thousands of actions is open.
public enum TurnRow: Identifiable, Sendable {
    case noPrompt(turn: String)
    case prompt(turn: String, event: Event)
    case actions(turn: Turn)
    case action(turn: String, event: Event)
    case reply(turn: String, event: Event)

    public var id: String {
        switch self {
        case let .noPrompt(turn): "np-\(turn)"
        case let .prompt(_, event), let .action(_, event), let .reply(_, event): event.id
        case let .actions(turn): "ah-\(turn.id)"
        }
    }

    /// The event a row stands for; header rows stand for none.
    public var eventID: String? {
        switch self {
        case let .prompt(_, event), let .action(_, event), let .reply(_, event): event.id
        case .noPrompt, .actions: nil
        }
    }
}

public extension Turns {
    /// The visible rows: prompt, an actions line, the actions when the turn is
    /// open, then the reply.
    static func rows(_ turns: [Turn], expanded: Set<String>) -> [TurnRow] {
        var rows: [TurnRow] = []
        for turn in turns {
            if let prompt = turn.prompt {
                rows.append(.prompt(turn: turn.id, event: prompt))
                rows.append(contentsOf: turn.extraPrompts.map { .prompt(turn: turn.id, event: $0) })
            } else {
                rows.append(.noPrompt(turn: turn.id))
            }
            if !turn.actions.isEmpty {
                rows.append(.actions(turn: turn))
                if expanded.contains(turn.id) {
                    rows.append(contentsOf: turn.actions.map { .action(turn: turn.id, event: $0) })
                }
            }
            if let reply = turn.reply {
                rows.append(.reply(turn: turn.id, event: reply))
            }
        }
        return rows
    }

    /// The event one step up (-1) or down (+1) the visible rows. With nothing
    /// selected (or the selection hidden) down picks the first and up the last.
    static func step(_ rows: [TurnRow], from selected: String?, by delta: Int) -> String? {
        let ids = rows.compactMap(\.eventID)
        guard !ids.isEmpty else { return nil }
        guard let selected, let index = ids.firstIndex(of: selected) else {
            return delta > 0 ? ids.first : ids.last
        }
        return ids[min(max(index + delta, 0), ids.count - 1)]
    }
}

public extension Turns {
    /// Where an event sits: its turn and whether it is one of the turn's
    /// actions (hidden until the turn is opened). Nil when it is not loaded.
    static func location(of eventID: String, in turns: [Turn]) -> (turn: String, isAction: Bool)? {
        for turn in turns {
            if turn.actions.contains(where: { $0.id == eventID }) {
                return (turn.id, true)
            }
            if turn.prompt?.id == eventID || turn.reply?.id == eventID
                || turn.extraPrompts.contains(where: { $0.id == eventID })
            {
                return (turn.id, false)
            }
        }
        return nil
    }
}
