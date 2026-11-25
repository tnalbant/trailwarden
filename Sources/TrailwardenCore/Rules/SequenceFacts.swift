// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import Foundation

/// What one event contributes to the sequence rules.
struct SequenceFacts {
    var readsSecret = false
    var talksToRemoteHost = false
    /// Delete or overwrite units (see `SequenceRules`).
    var deletes = 0
    /// Where each `mv` of the event puts its files.
    var moveDestinations: [String] = []

    /// `seen` holds the paths the session has touched so far; this event adds its own.
    init(_ event: Event, seen: inout Set<String>, context: SideEffects.Context) {
        guard event.kind == .toolCall || event.kind == .fileChange else { return }
        let tool = RuleEngine.canonicalTool(event.tool)
        let paths = event.paths.map(RuleEngine.normalizePathToken).filter { !$0.isEmpty }

        readsSecret = event.risk.contains { SequenceRules.secretReadingRules.contains($0.ruleId) }
            || SideEffects.classify(event, context: context).contains { $0.kind == .secretsFolder }

        let toolName = event.tool?.lowercased() ?? ""
        if Self.wholeFileWriteTools.contains(toolName) {
            deletes += paths.filter { seen.contains($0) }.count
        } else if toolName == "apply_patch" {
            // A patch edits in place; only the files it deletes are gone.
            deletes += Self.patchDeletes(in: event.command ?? "")
        }
        if Self.deleteTools.contains(toolName) {
            deletes += max(paths.count, 1)
            seen.subtract(paths)
        } else if tool == "Read" || tool == "Write" || tool == "Edit" {
            seen.formUnion(paths)
        }

        guard tool == "Bash", let command = event.command, !command.isEmpty else { return }
        for part in RuleEngine.splitCommandParts(RuleEngine.withoutHeredocBodies(command)) {
            let words = Self.words(of: part.body)
            guard let name = words.first.map({ ($0 as NSString).lastPathComponent.lowercased() })
            else { continue }
            let arguments = Array(words.dropFirst())
            if Self.deleteCommands.contains(name) {
                deletes += arguments.filter { !$0.hasPrefix("-") && !$0.hasPrefix("$") }.count
            } else if name == "mv", let target = Self.moveDestination(arguments, cwd: event.cwd) {
                moveDestinations.append(target)
            }
            if !talksToRemoteHost, NetworkCommand.remoteHost(
                name: name,
                arguments: arguments,
                body: part.body) != nil
            {
                talksToRemoteHost = true
            }
        }
    }

    /// Tools that replace a whole file. Codex's `apply_patch` shares the `Write`
    /// family name but edits in place, so it is not one of them.
    private static let wholeFileWriteTools: Set<String> = ["write", "write_file", "create_file", "create"]

    /// The `*** Delete File:` entries of a Codex patch.
    private static func patchDeletes(in patch: String) -> Int {
        patch.split(whereSeparator: \.isNewline).count {
            $0.trimmingCharacters(in: .whitespaces).hasPrefix("*** Delete File:")
        }
    }

    private static let deleteTools: Set<String> = ["delete", "delete_file", "remove_file", "deletefile"]
    private static let deleteCommands: Set<String> = ["rm", "rmdir", "unlink", "trash", "shred", "srm"]
    private static let wrappers: Set<String> = ["sudo", "env", "time", "nohup", "command"]

    /// The words of one command without the wrappers in front of it and without quotes around them.
    static func words(of body: String) -> [String] {
        var words = body.split(whereSeparator: \.isWhitespace).map {
            String($0).trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
        }
        while let first = words.first,
              wrappers.contains(first) || (first.contains("=") && !first.hasPrefix("-"))
        {
            words.removeFirst()
        }
        return words
    }

    /// The folder or file `mv` moves into: `-t dir`, else the last argument. Relative
    /// destinations are made absolute with the event's folder so `out/` in two
    /// projects is not the same place.
    private static func moveDestination(_ arguments: [String], cwd: String?) -> String? {
        var destination: String?
        var rest: [String] = []
        var index = 0
        while index < arguments.count {
            let word = arguments[index]
            if word == "-t" || word == "--target-directory", index + 1 < arguments.count {
                destination = arguments[index + 1]
                index += 2
                continue
            }
            if let value = word.split(separator: "=", maxSplits: 1).last,
               word.hasPrefix("--target-directory=")
            {
                destination = String(value)
            } else if !word.hasPrefix("-") {
                rest.append(word)
            }
            index += 1
        }
        guard let target = destination ?? (rest.count >= 2 ? rest.last : nil) else { return nil }
        var path = RuleEngine.normalizePathToken(target)
        guard !path.isEmpty, !path.hasPrefix("$") else { return nil }
        if !path.hasPrefix("/"), !path.hasPrefix("~"), let cwd, !cwd.isEmpty {
            path = cwd + "/" + path
        }
        while path.count > 1, path.hasSuffix("/") {
            path.removeLast()
        }
        return path
    }
}
