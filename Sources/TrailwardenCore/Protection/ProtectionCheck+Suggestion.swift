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
    /// The entry also stops ordinary use of a common tool (`sudo`, `curl -s`,
    /// a bare `git push`), so it starts unticked.
    public let blocksNormalUse: Bool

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
    /// work (see `denyHead`). Only text: Trailwarden never writes it into an
    /// agent's settings.
    public static func suggestions(from findings: [Event], agent: Agent) -> [DenySuggestion] {
        guard agent == .claudeCode || agent == .gemini else { return [] }
        var order: [String] = []
        var found: [String: DenySuggestion] = [:]
        for event in findings
            where event.agent == agent && event.activeRisk.contains(where: isCatalogueCritical)
        {
            guard RuleEngine.canonicalTool(event.tool) == "Bash",
                  let command = event.command,
                  let words = actingWords(of: command),
                  let head = denyHead(of: words) else { continue }
            let prefix = head.words.joined(separator: " ")
            let entry = agent == .claudeCode ? "Bash(\(prefix):*)" : "run_shell_command(\(prefix))"
            if let known = found[entry] {
                found[entry] = DenySuggestion(
                    entry: entry, prefix: prefix, findings: known.findings + 1,
                    blocksNormalUse: known.blocksNormalUse)
            } else {
                found[entry] = DenySuggestion(
                    entry: entry, prefix: prefix, findings: 1, blocksNormalUse: head.broad)
                order.append(entry)
            }
        }
        return order.compactMap { found[$0] }
    }

    /// The entries alone, in the same order.
    public static func suggestion(from findings: [Event], agent: Agent) -> [String] {
        suggestions(from: findings, agent: agent).map(\.entry)
    }

    /// Tools people use all day: a deny entry that starts with only one of them
    /// would stop ordinary work, not the dangerous thing that was flagged.
    private static let everydayTools: Set<String> = [
        "cat", "echo", "printf", "tee", "bash", "sh", "zsh", "cp", "mv", "mkdir", "touch", "ls", "grep",
        "sed", "awk", "swift", "npm", "pnpm", "yarn", "bun", "deno", "cargo", "go", "make", "env", "xargs",
        "find", "time", "open"
    ]

    /// Interpreters and package tools that come with a version suffix:
    /// `python3.12`, `pip3`, `node18`.
    private static let versionedTools =
        try? NSRegularExpression(pattern: "^(python|ruby|perl|node|php|pip)[0-9.]*$")

    /// Commands whose name alone says what is dangerous, so the entry does not
    /// stop everyday work. They keep one word (the target after it is not part
    /// of the entry) or two (`rm -rf`, `security find-…`).
    private static let specificOneWord = ["dropdb", "dropuser", "mkfs", "shred", "srm"]
    private static let specificTwoWords: Set<String> = ["rm", "security", "diskutil"]

    /// A second word that names something specific and sensitive makes an
    /// everyday tool's prefix worth blocking (`cat ~/.ssh/id_rsa`).
    private static let sensitiveTargets = [".ssh", ".aws", ".gnupg", ".kube", ".env", "id_rsa", "id_ed25519"]

    private static func isEveryday(_ tool: String) -> Bool {
        if everydayTools.contains(tool) {
            return true
        }
        return versionedTools?.firstMatch(
            in: tool, range: NSRange(tool.startIndex..., in: tool)) != nil
    }

    /// The words an entry should start with, and whether it would also block
    /// normal use; `nil` when no entry would help (a common tool or redirection
    /// without a dangerous target, or a pattern tied to one URL).
    static func denyHead(of words: [Substring]) -> (words: [String], broad: Bool)? {
        guard let first = words.first else { return nil }
        let tool = (String(first) as NSString).lastPathComponent.lowercased()
        let rest = words.dropFirst().map(String.init)
        if tool == "git" {
            return gitHead(rest)
        }
        if tool == "curl" || tool == "wget", rest.prefix(2).contains(where: { $0.contains("://") }) {
            return nil
        }
        if isEveryday(tool) {
            guard let second = rest.first,
                  sensitiveTargets.contains(where: { second.contains($0) }) else { return nil }
            return ([String(first), second], false)
        }
        if specificOneWord.contains(where: { tool.hasPrefix($0) }) {
            return ([String(first)], false)
        }
        let head = [String(first)] + rest.prefix(1)
        return (head, !specificTwoWords.contains(tool))
    }

    /// `git push --force`, `git reset --hard`, `git clean -f…` keep the flag that
    /// makes them dangerous; another subcommand keeps just its name and would
    /// also block normal use. A bare `git` or an option gives nothing.
    private static func gitHead(_ rest: [String]) -> (words: [String], broad: Bool)? {
        guard let sub = rest.first, !sub.hasPrefix("-") else { return nil }
        let flags = rest.dropFirst()
        let danger: String? = switch sub {
        case "push": flags.first { ["--force", "-f", "--force-with-lease"].contains($0) }
        case "reset": flags.first { $0 == "--hard" }
        case "clean": flags
            .first { $0 == "--force" || ($0.hasPrefix("-") && !$0.hasPrefix("--") && $0.contains("f")) }
        default: nil
        }
        if let danger {
            return (["git", sub, danger], false)
        }
        return (["git", sub], true)
    }
}
