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
    /// What an R34 command installed, by package name (R35).
    var installedNames: [String] = []
    /// Apps the event starts: `open -a Name`, or a path into `Name.app` (R35).
    var launchedApps: [String] = []

    /// What the event did to whole files: `settle(seen:)` turns it into deletes.
    private var overwrites: [String] = []
    private var removes: [String] = []
    private var touches: [String] = []

    /// Counts overwrites of files the session had touched before. `seen` holds the
    /// paths touched so far, and this event adds its own; so the events of a
    /// session are settled in order, while reading them needs no order.
    mutating func settle(seen: inout Set<String>) {
        deletes += overwrites.count { seen.contains($0) }
        seen.subtract(removes)
        seen.formUnion(touches)
    }

    init(_ event: Event, context: SideEffects.Context) {
        guard event.kind == .toolCall || event.kind == .fileChange else { return }
        let tool = RuleEngine.canonicalTool(event.tool)
        let paths = event.paths.map(RuleEngine.normalizePathToken).filter { !$0.isEmpty }

        readsSecret = event.risk.contains { SequenceRules.secretReadingRules.contains($0.ruleId) }
            || (Self.mayNameSecretsFolder(event)
                && SideEffects.classify(event, context: context).contains { $0.kind == .secretsFolder })

        let toolName = event.tool?.lowercased() ?? ""
        if Self.wholeFileWriteTools.contains(toolName) {
            overwrites = paths
        } else if toolName == "apply_patch" {
            // A patch edits in place; only the files it deletes are gone.
            deletes += Self.patchDeletes(in: event.command ?? "")
        }
        if Self.deleteTools.contains(toolName) {
            deletes += max(paths.count, 1)
            removes = paths
        } else if tool == "Read" || tool == "Write" || tool == "Edit" {
            touches = paths
        }

        guard tool == "Bash", let command = event.command, !command.isEmpty else { return }
        let installs = event.risk.contains { $0.ruleId == "R34" }
        for part in RuleEngine.splitCommandParts(RuleEngine.withoutHeredocBodies(command)) {
            let words = Self.words(of: part.body)
            if installs {
                installedNames += Self.installedNames(words)
            }
            launchedApps += Self.launchedApps(part.body)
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

    /// Classifying a command line is slow, and only these folders matter here.
    private static func mayNameSecretsFolder(_ event: Event) -> Bool {
        (event.paths + [event.command ?? ""]).contains { text in
            ["ssh", "aws", "gnupg", "kube"].contains { ASCIIScan.containsBytes(text, $0) }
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

    /// The packages after an install verb, without flags, versions or scopes:
    /// `brew install --cask raycast lulu` gives raycast and lulu,
    /// `npm i -g @scope/tool@2` gives tool.
    static func installedNames(_ words: [String]) -> [String] {
        guard let verb = words.firstIndex(where: { installVerbs.contains($0) }) else { return [] }
        return words[(verb + 1)...].compactMap { word in
            guard !word.hasPrefix("-"), !word.contains(">"), !word.hasPrefix("$") else { return nil }
            var name = (word as NSString).lastPathComponent
            for separator in ["==", ">=", "@"] {
                if let range = name.range(of: separator), range.lowerBound != name.startIndex {
                    name = String(name[..<range.lowerBound])
                }
            }
            return name.hasSuffix(".pkg") ? String(name.dropLast(4)) : name
        }
    }

    private static let installVerbs: Set<String> = ["install", "reinstall", "add", "i"]

    /// `open -a "Some App"`, `open "/Applications/Some App.app"`, or a program
    /// inside `Some App.app/Contents/MacOS/` run as the command. A command that
    /// only names the app (`codesign`, `spctl`, `ls`) does not start it.
    static func launchedApps(_ body: String) -> [String] {
        // Each pattern needs one of the two words, and few commands have them.
        guard ASCIIScan.containsBytes(body, "open") || ASCIIScan.containsBytes(body, ".app")
        else { return [] }
        let range = NSRange(body.startIndex..., in: body)
        return [openApp, openBundle, appBinary].compactMap(\.self).flatMap { pattern in
            pattern.matches(in: body, range: range).compactMap { match in
                (1 ..< match.numberOfRanges).lazy
                    .compactMap { Range(match.range(at: $0), in: body).map { String(body[$0]) } }
                    .first
            }
        }
    }

    /// The start of a command line, past the wrappers that only run what follows.
    private static let lead = #"^\s*(?:(?:sudo|env|nohup|command|exec)\s+)*"#
    private static let openApp = try? NSRegularExpression(
        pattern: lead + #"open\s+(?:-[a-zA-Z]+\s+)*-a\s+(?:"([^"]+)"|'([^']+)'|([^\s;&|]+))"#,
        options: .anchorsMatchLines)
    private static let openBundle = try? NSRegularExpression(
        pattern: lead + #"open\s+(?:-[a-zA-Z]+\s+)*["']?[^"'\n]*?([^/"'\n]+)\.app/?["']?(?=\s|$)"#,
        options: .anchorsMatchLines)
    private static let appBinary = try? NSRegularExpression(
        pattern: lead + #"["']?[^"'\s]*?([^/"'\n]+)\.app/Contents/MacOS/"#,
        options: .anchorsMatchLines)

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
