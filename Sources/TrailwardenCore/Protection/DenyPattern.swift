// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import Foundation

/// One entry of an agent's deny list, read the way the agent reads it.
///
/// Claude Code: `Bash(<cmd>:*)` is a command prefix, `Bash(<cmd>)` an exact
/// command, `Read(<glob>)`, `Edit(<glob>)` and `Write(<glob>)` path globs, a bare
/// tool name every use of that tool. Gemini CLI: `run_shell_command(<cmd>)` is a
/// command prefix, a bare tool name every use; Gemini names are compared as the
/// agent wrote them, never through the aliases other agents share. Codex has no
/// deny list. An entry
/// this type cannot judge (an unknown shape, or one Trailwarden masked) does not
/// exist: it can never produce a finding.
public struct DenyPattern: Sendable {
    private enum Kind: Sendable {
        case anyUse
        case commandPrefix(String)
        case commandExact(String)
        case commandWildcard(String)
        case path(glob: String)
    }

    private let kind: Kind
    private let family: String
    private let agent: Agent
    private let cwd: String?
    private let root: String?
    private let home: String

    /// `cwd` is the session's folder, for relative entries. `root` is the project
    /// folder of the settings file the entry came from, for `/x` entries; nil for
    /// a user-level file, whose `/x` entries are not judged.
    public init?(
        _ entry: String,
        agent: Agent,
        cwd: String? = nil,
        root: String? = nil,
        home: String = NSHomeDirectory())
    {
        let text = entry.trimmingCharacters(in: .whitespaces)
        // A masked entry stands for text Trailwarden no longer has.
        guard !text.isEmpty, !text.contains("[redacted:"), agent == .claudeCode || agent == .gemini
        else { return nil }
        let name: String
        var spec: String?
        if let open = text.firstIndex(of: "("), text.hasSuffix(")") {
            name = String(text[..<open]).trimmingCharacters(in: .whitespaces)
            spec = String(text[text.index(after: open) ..< text.index(before: text.endIndex)])
                .trimmingCharacters(in: .whitespaces)
        } else {
            name = text
        }
        guard !name.isEmpty, !name.contains(" ") else { return nil }
        let tool = Self.family(of: name == "ShellTool" ? "run_shell_command" : name, agent: agent)
        family = tool
        self.agent = agent
        self.cwd = cwd
        self.root = root
        self.home = home
        guard let spec, !spec.isEmpty, spec != "*" else {
            kind = .anyUse
            return
        }
        switch tool {
        case "Bash", "run_shell_command":
            if agent == .gemini {
                kind = .commandPrefix(Self.collapse(spec))
            } else if spec.hasSuffix(":*") {
                kind = .commandPrefix(Self.collapse(String(spec.dropLast(2))))
            } else if spec.contains("*") {
                kind = .commandWildcard(Self.collapse(spec))
            } else {
                kind = .commandExact(Self.collapse(spec))
            }
        case "Read", "Edit", "Write":
            // `/x` stands for a folder only a project-level file names.
            let rooted = spec.hasPrefix("/") && !spec.hasPrefix("//")
            guard agent == .claudeCode, !rooted || root != nil else { return nil }
            kind = .path(glob: spec)
        default:
            return nil
        }
    }

    /// Whether this entry forbids `tool` acting on `target`: the command line for a
    /// shell tool, the file path for a file tool. A bare tool entry ignores `target`.
    public func matches(tool: String, target: String) -> Bool {
        matches(tool: tool, target: Target(target))
    }

    /// What a call acted on. A session is judged against every deny entry of its
    /// projects, and splitting its command once serves them all.
    final class Target {
        let text: String
        private(set) lazy var segments = DenyPattern.segments(of: text)
        private(set) lazy var collapsed = DenyPattern.collapse(text)

        init(_ text: String) {
            self.text = text
        }
    }

    func matches(tool: String, target: Target) -> Bool {
        guard Self.family(of: tool, agent: agent) == family else { return false }
        switch kind {
        case .anyUse:
            return true
        case let .commandPrefix(prefix):
            return target.segments.contains { $0 == prefix || $0.hasPrefix(prefix + " ") }
        case let .commandExact(command):
            return target.segments.contains(command) || target.collapsed == command
        case let .commandWildcard(pattern):
            return target.segments.contains { Self.wildcard(pattern, $0) }
        case let .path(glob):
            return pathMatches(glob, target.text)
        }
    }

    // MARK: - Tools

    /// Claude's names are canonical (`MultiEdit` is an Edit); Write is its own tool.
    /// Gemini's are exact: its list_directory, glob and grep_search are not shell
    /// commands, and once aliased they could not be told apart.
    private static func family(of tool: String, agent: Agent) -> String {
        agent == .gemini ? tool : (RuleEngine.canonicalTool(tool) ?? tool)
    }

    // MARK: - Commands

    private static func collapse(_ text: String) -> String {
        RuleEngine.normalizedCommand(text)
    }

    /// The parts of a compound command: an agent judges `cd x && rm -rf y` by its
    /// parts, so a deny entry for `rm -rf` applies to the second one. Split at
    /// unquoted separators with heredoc bodies left out, so a commit message that
    /// mentions `git push` is not a `git push`.
    private static func segments(of command: String) -> [String] {
        let line = RuleEngine.withoutHeredocBodies(command)
        return RuleEngine.splitCommandParts(line).map {
            collapse($0.body).trimmingCharacters(in: CharacterSet(charactersIn: "( "))
        }.filter { !$0.isEmpty }
    }

    /// `*` stands for any run of characters.
    private static func wildcard(_ pattern: String, _ text: String) -> Bool {
        let parts = pattern.components(separatedBy: "*")
        guard parts.count > 1 else { return pattern == text }
        var rest = Substring(text)
        for (index, part) in parts.enumerated() {
            if index == 0 {
                guard rest.hasPrefix(part) else { return false }
                rest = rest.dropFirst(part.count)
            } else if index == parts.count - 1 {
                return rest.hasSuffix(part)
            } else {
                guard let found = rest.range(of: part) else { return false }
                rest = rest[found.upperBound...]
            }
        }
        return true
    }

    // MARK: - Paths

    private func normalised(_ path: String) -> String {
        (path as NSString).standardizingPath
    }

    /// The absolute spelling a deny glob stands for, in Claude's notation: `//x` is
    /// absolute, `~/x` is under home, `/x` is under the folder of the project whose
    /// settings file holds the entry, and anything else is relative to the
    /// session's folder. Nothing is guessed: an entry with no folder to resolve
    /// against matches nothing.
    private func globs(_ raw: String) -> [String] {
        if raw.hasPrefix("//") {
            return [normalised(String(raw.dropFirst()))]
        }
        if raw == "~" || raw.hasPrefix("~/") {
            return [normalised(home + raw.dropFirst())]
        }
        if raw.hasPrefix("/") {
            return root.map { [normalised($0 + raw)] } ?? []
        }
        guard let cwd else { return [] }
        return [normalised(cwd + "/" + raw)]
    }

    private func resolved(target raw: String) -> String? {
        if raw == "~" || raw.hasPrefix("~/") {
            return normalised(home + raw.dropFirst())
        }
        if raw.hasPrefix("/") {
            return normalised(raw)
        }
        guard let cwd else { return nil }
        return normalised(cwd + "/" + raw)
    }

    private func pathMatches(_ glob: String, _ target: String) -> Bool {
        guard let candidate = resolved(target: target) else { return false }
        return globs(glob).contains { pattern in
            Glob.regex(for: pattern).map { Glob.matches($0, candidate) } ?? false
        }
    }
}
