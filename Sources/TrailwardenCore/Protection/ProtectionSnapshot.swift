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

    public init(
        agent: Agent,
        deny: [String] = [],
        allow: [String] = [],
        mode: String? = nil,
        hooks: [String: Int] = [:])
    {
        self.agent = agent
        self.deny = deny
        self.allow = allow
        self.mode = mode
        self.hooks = hooks
    }

    /// Canonical JSON: sorted keys, so equal snapshots encode (and hash) equal.
    func canonicalJSON() throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try String(decoding: encoder.encode(self), as: UTF8.self)
    }
}
