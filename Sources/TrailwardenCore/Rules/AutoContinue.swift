// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import Foundation

/// A message the agent's own app writes into the conversation to make the model
/// carry on without the reader: OpenCode's "The server restarted while you were
/// working. Continue from where you left off…" and "The previous response was
/// interrupted. Continue…".
///
/// Seconds after the reader's last message it is a dropped connection and
/// harmless. Hours later nobody is watching, and the model takes it as a go:
/// on 1 December 2026 one installed and opened an emulator 25 hours after the
/// reader had dismissed its "shall I install?" question. The parser stores the
/// message as a `.harness` message whose `tool` says which of the three it was;
/// R36 puts a finding on the first command that follows an unattended one.
public enum AutoContinue {
    public static let ruleID = "R36"
    /// Longer than this since the reader last wrote, nobody is watching. The
    /// harmless continues on a real history came within 64 minutes; the two
    /// that were not, after 16 and 25 hours.
    public static let unattendedGap: TimeInterval = 2 * 3600

    /// How the parser judged a continue, kept in the event's `tool`.
    public enum Mark: String, Sendable {
        /// Soon after the reader's last message: a dropped connection.
        case attended = "continue"
        /// Hours after it, with no question pending.
        case unattended = "continue-unattended"
        /// After the reader dismissed or declined the agent's question, at any
        /// distance: the reader had said no, or at least not yes.
        case afterDismissal = "continue-after-dismissal"

        public var startsUnwatchedWork: Bool {
            self != .attended
        }
    }

    /// The stored hit messages; the reader sees the localized ones.
    static let unattendedMessage = "The agent's app told it to continue, hours after the user last wrote"
    static let afterDismissalMessage = "The agent's app told it to continue after the user dismissed its question"

    /// `gap` is the time since the reader's last message in the session, nil
    /// when there is none before it.
    public static func mark(gap: TimeInterval?, dismissed: Bool) -> Mark {
        if dismissed {
            return .afterDismissal
        }
        guard let gap else { return .unattended }
        return gap >= unattendedGap ? .unattended : .attended
    }

    /// The texts OpenCode writes; a message the reader typed never starts so.
    public static func isContinueText(_ text: String) -> Bool {
        text.hasPrefix("The server restarted while you were working.")
            || text.hasPrefix("The previous response was interrupted.")
    }

    static func mark(of event: Event) -> Mark? {
        guard event.kind == .message, event.role == .harness else { return nil }
        return event.tool.flatMap(Mark.init(rawValue:))
    }
}
