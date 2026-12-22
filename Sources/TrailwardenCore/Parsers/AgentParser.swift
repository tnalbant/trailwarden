// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import Foundation

/// A parser turns one agent transcript file into normalized events.
///
/// Parsers are deliberately tolerant: agent transcript formats change without
/// notice, so an unreadable or unknown line is counted in
/// `ParseResult.skippedLines` instead of aborting the file.
public protocol AgentParser: Sendable {
    var agent: Agent { get }
    /// Transcript files this parser understands; the scanner skips the rest.
    var fileExtension: String { get }
    func parse(file: URL) throws -> ParseResult
    /// Whether the scanner and the live watcher should hand this file over.
    func accepts(_ url: URL) -> Bool
}

public extension AgentParser {
    var fileExtension: String {
        "jsonl"
    }

    func accepts(_ url: URL) -> Bool {
        url.pathExtension == fileExtension
    }
}

/// The outcome of parsing a single transcript file.
public struct ParseResult: Sendable, Equatable {
    public let events: [Event]
    /// Lines that were not valid JSON, or whose `type` the parser does not know.
    public let skippedLines: Int
    /// Session id to the best title found in this file; an agent-written
    /// title beats the first user message.
    public let titles: [String: SessionTitle]
    /// Usage-allowance readings the transcript carried; empty for most agents.
    public let quota: [QuotaSample]
    /// Approval modes the transcript named; empty for agents that never say.
    public let modes: [SessionModeSample]
    /// Records the source says hold tool calls that the parser could not read:
    /// a format it does not know yet. Empty when everything was read.
    public let gaps: [CoverageGap]
    /// Ids an earlier read of the same file may have stored and these events
    /// replace: the token count of a response that has gone on since.
    public let superseded: [String]
    /// Tool calls, by event id, whose result is not in the file yet.
    public let unanswered: Set<String>

    public init(
        events: [Event],
        skippedLines: Int,
        titles: [String: SessionTitle] = [:],
        quota: [QuotaSample] = [],
        modes: [SessionModeSample] = [],
        gaps: [CoverageGap] = [],
        superseded: [String] = [],
        unanswered: Set<String> = [])
    {
        self.events = events
        self.skippedLines = skippedLines
        self.titles = titles
        self.quota = quota
        self.modes = modes
        self.gaps = gaps
        self.superseded = superseded
        self.unanswered = unanswered
    }

    /// Events as a parser makes them hold unmasked text; the rest does not.
    var withoutEvents: ParseResult {
        ParseResult(
            events: [], skippedLines: skippedLines, titles: titles, quota: quota, modes: modes,
            gaps: gaps, superseded: superseded, unanswered: unanswered)
    }
}

/// The agent's own record says it called tools, and the parser found no call:
/// of the `expected` latest turns that ended by calling tools, `unread` show
/// none. A format change looks like this; reading the rest and saying nothing
/// would make the agent look idle while it runs commands.
public struct CoverageGap: Sendable, Equatable, CustomStringConvertible {
    public let agent: Agent
    public let unread: Int
    public let expected: Int

    public init(agent: Agent, unread: Int, expected: Int) {
        self.agent = agent
        self.unread = unread
        self.expected = expected
    }

    public var description: String {
        "\(agent.rawValue): \(unread) of the latest \(expected) turns that called tools show no call; "
            + "this version of Trailwarden cannot read the format"
    }
}
