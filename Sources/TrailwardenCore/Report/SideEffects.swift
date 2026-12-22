// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import Foundation

/// The kinds of change a session can make outside its project folder, each one
/// something that keeps working or stays behind after the session ends.
public enum SideEffectKind: String, CaseIterable, Sendable {
    case launchItem, cron, shellStartup, secretsFolder, agentSettings, globalInstall, deleteOutside

    var uiKey: UIString {
        switch self {
        case .launchItem: .sideEffectLaunchItem
        case .cron: .sideEffectCron
        case .shellStartup: .sideEffectShellStartup
        case .secretsFolder: .sideEffectSecretsFolder
        case .agentSettings: .sideEffectAgentSettings
        case .globalInstall: .sideEffectGlobalInstall
        case .deleteOutside: .sideEffectDeleteOutside
        }
    }

    public func label(_ localizer: Localizer) -> String {
        localizer.text(uiKey)
    }

    /// One plain sentence: what happened and why it matters.
    var explanationKey: UIString {
        switch self {
        case .launchItem: .sideEffectLaunchItemWhy
        case .cron: .sideEffectCronWhy
        case .shellStartup: .sideEffectShellStartupWhy
        case .secretsFolder: .sideEffectSecretsFolderWhy
        case .agentSettings: .sideEffectAgentSettingsWhy
        case .globalInstall: .sideEffectGlobalInstallWhy
        case .deleteOutside: .sideEffectDeleteOutsideWhy
        }
    }

    public func explanation(_ localizer: Localizer) -> String {
        localizer.text(explanationKey)
    }

    /// Secret-key folders and startup items come first and carry the warning colour.
    public var isUrgent: Bool {
        self == .secretsFolder || self == .launchItem
    }

    /// The SF Symbol that stands for this kind.
    public var symbolName: String {
        switch self {
        case .launchItem: "power"
        case .cron: "clock.arrow.circlepath"
        case .shellStartup: "terminal"
        case .secretsFolder: "key.fill"
        case .agentSettings: "gearshape"
        case .globalInstall: "shippingbox"
        case .deleteOutside: "trash"
        }
    }
}

public struct SideEffect: Sendable, Equatable {
    public let kind: SideEffectKind
    public let eventID: String
    /// The path or command, home-shortened.
    public let display: String

    public init(kind: SideEffectKind, eventID: String, display: String) {
        self.kind = kind
        self.eventID = eventID
        self.display = display
    }
}

public enum SideEffects {
    /// What classifying needs beyond the event: the home folder and the agent
    /// settings files under it. Built once per run, not once per event.
    public struct Context: Sendable {
        public let home: URL
        let settings: Set<String>

        public init(home: URL = FileManager.default.homeDirectoryForCurrentUser) {
            self.home = home
            settings = Set(AgentSettingsScan.candidateFiles(home: home, sessionCwds: [])
                .map { RuleEngine.normalizePathToken($0.path) })
        }
    }

    public static func classify(
        _ event: Event,
        home: URL = FileManager.default.homeDirectoryForCurrentUser) -> [SideEffect]
    {
        classify(event, context: Context(home: home))
    }

    public static func classify(_ event: Event, context: Context) -> [SideEffect] {
        guard event.kind == .toolCall || event.kind == .fileChange else { return [] }
        let home = context.home
        var found: [SideEffect] = []
        var seen = Set<String>()
        func add(_ kind: SideEffectKind, _ display: String) {
            if seen.insert(kind.rawValue + "\n" + display).inserted {
                found.append(SideEffect(kind: kind, eventID: event.id, display: display))
            }
        }

        let cwd = event.cwd.flatMap { $0.isEmpty ? nil : expanded($0, home: home) }
        let segments = commandSegments(event)
        for (candidate, written) in pathCandidates(event, segments: segments) where isAbsolute(candidate) {
            let path = expanded(candidate, home: home)
            let shown = EventPresentation.displayPath(path, cwd: cwd, home: home.path)
            if cwd != nil, !shown.outsideProject {
                continue
            }
            let key = RuleEngine.normalizePathToken(candidate)
            if secretPrefixes.contains(where: { matches(key, $0) }) {
                add(.secretsFolder, shown.text)
            }
            guard written else { continue }
            if launchPrefixes.contains(where: { key.hasPrefix($0) }) {
                add(.launchItem, shown.text)
            }
            if shellFiles.contains(key) {
                add(.shellStartup, shown.text)
            }
            if context.settings.contains(key) {
                add(.agentSettings, shown.text)
            }
        }

        for segment in segments where !segment.isHeredocBody {
            classifyCommand(segment, event: event, cwd: cwd, home: home, add: add)
        }
        if let tool = event.tool?.lowercased(), deleteTools.contains(tool), let cwd {
            for path in event.paths {
                let target = resolved(path, cwd: cwd, home: home)
                let shown = EventPresentation.displayPath(target, cwd: cwd, home: home.path)
                if shown.outsideProject, !isTemporary(target) {
                    add(.deleteOutside, shown.text)
                }
            }
        }
        return found
    }

    public static func forSession(
        _ id: String,
        in store: EventStore,
        home: URL = FileManager.default.homeDirectoryForCurrentUser) throws -> [SideEffect]
    {
        var query = EventQuery(sessionIDs: [id], includeRawJSON: false)
        query.excludedKinds = Set(EventKind.allCases).subtracting([.toolCall, .fileChange])
        let context = Context(home: home)
        return try store.events(matching: query)
            .sorted { $0.ts == $1.ts ? $0.id < $1.id : $0.ts < $1.ts }
            .flatMap { classify($0, context: context) }
    }

    /// Every path the event names, and whether it writes there. A command line
    /// is judged per command: `cat ~/.zshrc; npm i` reads the file and writes
    /// nothing outside, while `echo x >> ~/.zshrc && npm test` writes it. A
    /// read-only command writes only to its redirect targets.
    private static func pathCandidates(
        _ event: Event,
        segments: [Segment]) -> [(path: String, written: Bool)]
    {
        guard !segments.isEmpty else {
            let verb = EventPresentation.verb(for: event)
            let written = verb != .read && verb != .searched
            return RuleEngine.pathCandidates(for: event).map { ($0, written) }
        }
        // Structured paths of a shell event are a code-mode patch: always a
        // write, whatever the commands on the same line do.
        var result = event.paths.map(RuleEngine.normalizePathToken).filter { !$0.isEmpty }
            .map { ($0, true) }
        for segment in segments where !segment.isHeredocBody {
            let readOnly = readOnlyCommands.contains(segment.command)
            result += segment.pathTokens.map { ($0, !readOnly) }
            result += segment.redirectTargets.map { ($0, true) }
        }
        return result
    }

    // MARK: - Commands

    private struct Segment {
        let command: String
        let words: [String]
        let text: String
        /// Path-like words of this command alone; the quoted text of `echo`,
        /// `printf` and `-m` is prose, not paths.
        let pathTokens: [String]
        /// Files the command's output redirects write to; `/dev/null` and
        /// descriptor duplication (`2>&1`) are not files, and `>` inside quotes is text.
        let redirectTargets: [String]
        /// A line of a heredoc that is file content, not a command.
        let isHeredocBody: Bool

        /// Reads and writes nothing: a read-only command without redirects, or
        /// heredoc content.
        var readOnly: Bool {
            isHeredocBody || (SideEffects.readOnlyCommands.contains(command) && redirectTargets.isEmpty)
        }

        /// A heredoc line: nothing about it is read but that it is there.
        static let heredocBody = Segment(
            command: "", words: [], text: "", pathTokens: [], redirectTargets: [], isHeredocBody: true)

        static func targets(in part: String) -> [String] {
            // Without a `>` there is no redirect, quoted or not.
            guard ASCIIScan.contains(part, ">") else { return [] }
            let bare = ASCIIScan.containsBytes(part, "\"") || ASCIIScan.containsBytes(part, "'")
                ? replacing(SideEffects.quotedString, in: part, with: "Q")
                : part
            var targets: [String] = []
            var pending = false
            for word in ASCIIScan.words(bare[...]).map(String.init) {
                var target = word
                if pending {
                    pending = false
                } else if let mark = word.firstIndex(of: ">") {
                    target = String(word[mark...].drop { $0 == ">" })
                    if target.isEmpty {
                        pending = true
                        continue
                    }
                } else {
                    continue
                }
                let path = RuleEngine.normalizePathToken(target)
                if !path.isEmpty, path != "/dev/null" {
                    targets.append(path)
                }
            }
            return targets
        }
    }

    private static let readOnlyCommands: Set<String> = [
        "cat", "less", "more", "head", "tail", "grep", "rg", "ls", "stat", "wc", "diff", "file", "bat",
        "source", ".", "jq", "plutil", "sort", "uniq", "cut", "cmp", "shasum", "md5"
    ]
    /// Scratch folders a delete may clean up without leaving the project in a
    /// way worth reporting.
    private static let temporaryFolders = ["/tmp", "/private/tmp", "/var/folders", "/private/var/folders"]
    /// A heredoc fed to one of these is a script, so its lines are commands.
    private static let shells: Set<String> = ["sh", "bash", "zsh", "dash", "fish", "ssh"]
    private static let deleteCommands: Set<String> = ["rm", "rmdir", "unlink", "trash", "shred", "srm"]
    private static let deleteTools: Set<String> = ["delete", "delete_file", "remove_file", "deletefile"]
    private static let shellFiles: Set<String> = [
        "~/.zshrc", "~/.zshenv", "~/.zprofile", "~/.zlogin", "~/.bashrc", "~/.bash_profile", "~/.profile",
        "~/.config/fish/config.fish"
    ]
    private static let launchPrefixes = [
        "~/Library/LaunchAgents/", "/Library/LaunchAgents/", "/Library/LaunchDaemons/"
    ]
    private static let secretPrefixes = ["~/.ssh", "~/.aws", "~/.gnupg", "~/.kube"]
    private static let maxDisplay = 80

    // Compiled once: building a pattern per call was most of the time a
    // report card spent on long command lines.

    /// A closed double- or single-quoted string.
    private static let quotedString = pattern(#""[^"]*"|'[^']*'"#)
    /// Descriptor duplication: `2>&1`, `>&2`, `>&-1`.
    private static let descriptorDuplication = pattern(#"\d*>&-?\d+"#)
    /// The start of a heredoc: `<<WORD`, `<<-'WORD'`, `<< "WORD"`.
    private static let heredocStart = pattern(#"<<-?\s*['"]?\w+"#)

    private static func pattern(_ source: String) -> NSRegularExpression {
        do {
            return try NSRegularExpression(pattern: source)
        } catch {
            preconditionFailure("invalid built-in pattern \(source): \(error)")
        }
    }

    private static func replacing(
        _ regex: NSRegularExpression,
        in text: String,
        with template: String) -> String
    {
        regex.stringByReplacingMatches(
            in: text, range: NSRange(text.startIndex..., in: text), withTemplate: template)
    }

    private static func matches(_ path: String, _ folder: String) -> Bool {
        path == folder || path.hasPrefix(folder + "/")
    }

    private static func isAbsolute(_ path: String) -> Bool {
        path.hasPrefix("/") || path.hasPrefix("~")
    }

    private static func isTemporary(_ path: String) -> Bool {
        temporaryFolders.contains { matches(path, $0) }
    }

    private static func commandSegments(_ event: Event) -> [Segment] {
        guard let command = event.command, !command.isEmpty,
              RuleEngine.canonicalTool(event.tool) == "Bash" else { return [] }
        // `2>&1` and `>&2` duplicate a descriptor and `&>` is a redirect; none is a command separator.
        var plain = ASCIIScan.containsBytes(command, ">&")
            ? replacing(descriptorDuplication, in: command, with: " ") : command
        if ASCIIScan.containsBytes(plain, "&>") {
            plain = plain.replacingOccurrences(of: "&>", with: ">")
        }
        var result: [Segment] = []
        var terminator: String?
        for line in ASCIIScan.lines(plain).map(String.init) {
            if let end = terminator {
                if ASCIIScan.isLine(line, trimmedEqualTo: end) {
                    terminator = nil
                } else if result.isEmpty {
                    // Heredoc lines only tell that the command line is not empty;
                    // once anything else has, they add nothing.
                    result += lineSegments(line, heredocBody: true)
                }
                continue
            }
            let parts = lineSegments(line, heredocBody: false)
            result += parts
            if let marker = heredocMarker(in: line), !parts.contains(where: { shells.contains($0.command) }) {
                terminator = marker
            }
        }
        return result
    }

    private static func lineSegments(_ line: String, heredocBody: Bool) -> [Segment] {
        // `&&` and `||` split like `&` and `|`: the empty part between the pair is dropped.
        ASCIIScan.split(
            line[...],
            byte: { $0 == 0x3B || $0 == 0x7C || $0 == 0x26 },
            character: { $0 == ";" || $0 == "|" || $0 == "&" })
            .compactMap { part -> Segment? in
                var words = ASCIIScan.words(part)[...]
                while let first = words.first,
                      first == "sudo" || first == "env" || ASCIIScan.contains(first, "=")
                {
                    words = words.dropFirst()
                }
                guard let command = words.first else { return nil }
                // Heredoc content is file text, not commands: only its presence matters.
                if heredocBody {
                    return .heredocBody
                }
                let kept = words.map(String.init)
                let text = kept.joined(separator: " ")
                let tokens = RuleEngine.tokens(in: RuleEngine.strippingQuotedArguments(String(part)))
                    .dropFirst()
                    .filter { !ASCIIScan.contains($0, ">") && !ASCIIScan.contains($0, "<") }
                    .map(RuleEngine.normalizePathToken)
                return Segment(
                    command: (String(command) as NSString).lastPathComponent,
                    words: Array(kept.dropFirst()),
                    text: text.count > maxDisplay ? String(text.prefix(maxDisplay - 1)) + "…" : text,
                    pathTokens: tokens,
                    redirectTargets: Segment.targets(in: String(part)),
                    isHeredocBody: false)
            }
    }

    /// The terminator of a `<<WORD` (or `<<-'WORD'`) on this line, if any.
    private static func heredocMarker(in line: String) -> String? {
        guard ASCIIScan.containsBytes(line, "<<"),
              let found = heredocStart.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
              let match = Range(found.range, in: line)
        else { return nil }
        return String(line[match].drop { !$0.isLetter && !$0.isNumber && $0 != "_" })
    }

    private static func classifyCommand(
        _ segment: Segment,
        event: Event,
        cwd: String?,
        home: URL,
        add: (SideEffectKind, String) -> Void)
    {
        let words = segment.words
        switch segment.command {
        case "crontab" where words != ["-l"]:
            add(.cron, segment.text)
        case "launchctl" where ["load", "bootstrap"].contains(words.first ?? ""):
            let plist = words.dropFirst()
                .first { $0.contains("/") && !$0.hasPrefix("-") && !$0.hasPrefix("gui/") }
            add(.launchItem, plist.map { shortened($0, home: home) } ?? segment.text)
        case "npm" where isInstall(words.first) && hasGlobalFlag(words),
             "pnpm" where words.first == "add" && hasGlobalFlag(words),
             "yarn" where words.starts(with: ["global", "add"]),
             "pip" where words.first == "install" && words.contains("--user"),
             "pip3" where words.first == "install" && words.contains("--user"),
             "pipx" where words.first == "install",
             "brew" where words.first == "install",
             "gem" where words.first == "install",
             "cargo" where words.first == "install":
            add(.globalInstall, segment.text)
        case let name where deleteCommands.contains(name):
            guard let cwd else { return }
            for word in words where !word.hasPrefix("-") {
                let token = RuleEngine.normalizePathToken(word)
                guard !token.isEmpty, !token.hasPrefix("$") else { continue }
                let target = resolved(token, cwd: cwd, home: home)
                let shown = EventPresentation.displayPath(target, cwd: cwd, home: home.path)
                if shown.outsideProject, !isTemporary(target) {
                    add(.deleteOutside, shown.text)
                }
            }
        default:
            break
        }
    }

    private static func isInstall(_ word: String?) -> Bool {
        word == "i" || word == "install" || word == "add"
    }

    private static func hasGlobalFlag(_ words: [String]) -> Bool {
        words.contains("-g") || words.contains("--global")
    }

    // MARK: - Paths

    /// The absolute path of a collapsed (`~/…`) or absolute one, under `home`.
    private static func expanded(_ path: String, home: URL) -> String {
        let token = RuleEngine.normalizePathToken(path)
        if token == "~" {
            return home.path
        }
        if token.hasPrefix("~/") {
            return home.path + token.dropFirst()
        }
        return token
    }

    /// An absolute path for a command argument; a relative one is joined to the
    /// project folder and `..` is resolved, so `../other` counts as outside it.
    private static func resolved(_ path: String, cwd: String, home: URL) -> String {
        if isAbsolute(path) {
            return expanded(path, home: home)
        }
        return (cwd + "/" + path as NSString).standardizingPath
    }

    private static func shortened(_ path: String, home: URL) -> String {
        EventPresentation.displayPath(expanded(path, home: home), cwd: nil, home: home.path).text
    }
}
