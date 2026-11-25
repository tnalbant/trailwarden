// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import Foundation

/// What one agent settings file said about protections when Trailwarden read it.
/// Values are redacted; the file itself is never written.
public struct ProtectionSnapshot: Codable, Sendable, Equatable {
    public let agent: Agent
    public let deny: [String]
    public let allow: [String]
    /// Claude `defaultMode`, Codex `approval_policy/sandbox_mode`; nil when the file does not say.
    public let mode: String?
    /// Hook event name to the number of configured hook entries.
    public let hooks: [String: Int]
    /// False for the marker written when a file that had a snapshot is gone or
    /// unreadable: nothing from it applies any more. Part of the digest, so it
    /// differs from a genuinely empty file.
    public let present: Bool

    /// The agent has no usable settings file any more.
    public static func absent(_ agent: Agent) -> ProtectionSnapshot {
        ProtectionSnapshot(agent: agent, present: false)
    }

    public init(
        agent: Agent,
        deny: [String] = [],
        allow: [String] = [],
        mode: String? = nil,
        hooks: [String: Int] = [:],
        present: Bool = true)
    {
        self.present = present
        self.agent = agent
        self.deny = deny
        self.allow = allow
        self.mode = mode
        self.hooks = hooks
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            agent: c.decode(Agent.self, forKey: .agent),
            deny: c.decode([String].self, forKey: .deny),
            allow: c.decode([String].self, forKey: .allow),
            mode: c.decodeIfPresent(String.self, forKey: .mode),
            hooks: c.decode([String: Int].self, forKey: .hooks),
            present: c.decodeIfPresent(Bool.self, forKey: .present) ?? true)
    }

    /// Canonical JSON: sorted keys, so equal snapshots encode (and hash) equal.
    func canonicalJSON() throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try String(decoding: encoder.encode(self), as: UTF8.self)
    }
}
