// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import Foundation

/// How a session ran with respect to approval: whether a person was asked
/// before the agent acted. Read from what the agent wrote in its transcript;
/// a session with no such record has no mode at all, never a guessed one.
public enum SessionMode: String, Codable, Sendable, CaseIterable {
    /// Nothing asked, nothing fenced in.
    case unattended
    /// Nothing asked, but the agent was kept inside a sandbox.
    case sandbox
    /// Edits were accepted automatically; other actions were still asked.
    case auto
    /// The agent's normal approval flow.
    case `default`

    /// Higher is looser. `strongest` keeps the loosest mode a session ever had.
    private var rank: Int {
        switch self {
        case .unattended: 3
        case .auto: 2
        case .sandbox: 1
        case .default: 0
        }
    }

    /// Claude Code's `permissionMode` (`permissionMode` on user records, `permission-mode` records).
    /// Values this version does not know give `nil`.
    public static func from(claude permissionMode: String) -> SessionMode? {
        switch permissionMode {
        case "bypassPermissions": .unattended
        case "acceptEdits", "auto": .auto
        case "plan", "default": .default
        default: nil
        }
    }

    /// Codex's `turn_context`: `approval_policy` together with the sandbox
    /// (`sandbox_mode`, or `sandbox_policy` as a name or an object).
    /// Spellings are compared without case, dashes and underscores, so
    /// `danger-full-access` and `dangerFullAccess` are the same.
    public static func from(codexApproval: String?, sandbox: String?) -> SessionMode? {
        guard let approval = codexApproval.map(normalize) else { return nil }
        switch approval {
        case "onrequest", "onfailure", "untrusted", "unlesstrusted":
            return .default
        case "never":
            switch sandbox.map(normalize) {
            case "dangerfullaccess": return .unattended
            case "workspacewrite", "readonly": return .sandbox
            default: return nil
            }
        default:
            return nil
        }
    }

    /// Gemini CLI's YOLO approval mode.
    public static func from(geminiApprovalMode mode: String) -> SessionMode? {
        normalize(mode) == "yolo" ? .unattended : nil
    }

    /// The loosest of the modes, `unattended > auto > sandbox > default`;
    /// `nil` for none.
    public static func strongest(_ modes: [SessionMode]) -> SessionMode? {
        modes.max { $0.rank < $1.rank }
    }

    private static func normalize(_ text: String) -> String {
        text.lowercased().filter { $0 != "-" && $0 != "_" }
    }
}

/// One reading of a session's mode found in a transcript.
public struct SessionModeSample: Sendable, Equatable {
    public let sessionID: String
    public let mode: SessionMode

    public init(sessionID: String, mode: SessionMode) {
        self.sessionID = sessionID
        self.mode = mode
    }
}
