// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import Foundation

/// One deny entry Trailwarden could suggest, with what it stops and how many
/// of the flagged commands led to it.
public struct DenySuggestion: Sendable, Equatable, Identifiable {
    /// The entry as pasted into the agent's settings, e.g. `Bash(rm -rf:*)`.
    public let entry: String
    /// The words it matches at the start of a command, e.g. `rm -rf`.
    public let prefix: String
    /// How many findings in the period this entry would have stopped.
    public let findings: Int

    public var id: String {
        entry
    }
}

extension ProtectionCheck {
    /// Deny entries that would have stopped what these critical findings did.
    /// Claude: `Bash(<first two words>:*)`; Gemini: `run_shell_command(<first two words>)`,
    /// the words taken from the first part of the command that does something
    /// (not `cd`/`pushd`, not a bare `NAME=value`). Codex has no deny list.
    /// Deduplicated, in the order first seen, never one that would block everyday
    /// work (see `isTooBroad`). Only text: Trailwarden never writes it into an
    /// agent's settings.
    public static func suggestions(from findings: [Event], agent: Agent) -> [DenySuggestion] {
        guard agent == .claudeCode || agent == .gemini else { return [] }
        var order: [String] = []
        var found: [String: (prefix: String, count: Int)] = [:]
        for event in findings
            where event.agent == agent && event.activeRisk.contains(where: isCatalogueCritical)
        {
            guard RuleEngine.canonicalTool(event.tool) == "Bash",
                  let command = event.command,
                  let words = actingWords(of: command) else { continue }
            let head = Array(words.prefix(2))
            guard !isTooBroad(head) else { continue }
            let prefix = head.joined(separator: " ")
            let entry = agent == .claudeCode ? "Bash(\(prefix):*)" : "run_shell_command(\(prefix))"
            if let known = found[entry] {
                found[entry] = (known.prefix, known.count + 1)
            } else {
                found[entry] = (prefix, 1)
                order.append(entry)
            }
        }
        return order.compactMap { entry in
            found[entry].map { DenySuggestion(entry: entry, prefix: $0.prefix, findings: $0.count) }
        }
    }

    /// The entries alone, in the same order.
    public static func suggestion(from findings: [Event], agent: Agent) -> [String] {
        suggestions(from: findings, agent: agent).map(\.entry)
    }

    /// Tools people use all day: a deny entry that starts with only one of them
    /// would stop ordinary work, not the dangerous thing that was flagged.
    private static let everydayTools: Set<String> = [
        "cat", "echo", "printf", "tee", "python", "python3", "node", "ruby", "perl", "bash", "sh", "zsh",
        "cp", "mv", "mkdir", "touch", "ls", "grep", "sed", "awk", "swift", "npm", "make"
    ]

    /// A second word that names something specific and sensitive makes an
    /// everyday tool's prefix worth blocking (`cat ~/.ssh/id_rsa`).
    private static let sensitiveTargets = [".ssh", ".aws", ".gnupg", ".kube", ".env", "id_rsa", "id_ed25519"]

    /// True when the prefix is a common tool or redirection without a specific
    /// dangerous target: `cat >`, `echo`, `python3 -`, `git` alone, `cp a b`.
    /// `rm -rf`, `git push`, `curl https://…`, `sudo` and the like stay.
    static func isTooBroad(_ head: [Substring]) -> Bool {
        guard let first = head.first else { return true }
        let tool = (String(first) as NSString).lastPathComponent.lowercased()
        let second = head.count > 1 ? head[1] : nil
        if tool == "git" {
            // A bare `git` or an option, not a subcommand like `push` or `reset`.
            return second.map { $0.hasPrefix("-") } ?? true
        }
        guard everydayTools.contains(tool) else { return false }
        guard let second else { return true }
        return !sensitiveTargets.contains { second.contains($0) }
    }
}
