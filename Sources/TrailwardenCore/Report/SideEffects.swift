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
        for (candidate, written) in pathCandidates(event) where isAbsolute(candidate) {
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

        for segment in commandSegments(event) where !segment.isHeredocBody {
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
    private static func pathCandidates(_ event: Event) -> [(path: String, written: Bool)] {
        let segments = commandSegments(event)
        guard !segments.isEmpty else {
            let verb = EventPresentation.verb(for: event)
            let written = verb != .read && verb != .searched
            return RuleEngine.pathCandidates(for: event).map { ($0, written) }
        }
        // Structured paths of a shell event (a code-mode patch) are written
        // unless every command of the line only reads.
        let lineWrites = !segments.allSatisfy(\.readOnly)
        var result = event.paths.map(RuleEngine.normalizePathToken).filter { !$0.isEmpty }
            .map { ($0, lineWrites) }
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

        static func targets(in part: String) -> [String] {
            let bare = part.replacingOccurrences(
                of: #""[^"]*"|'[^']*'"#, with: "Q", options: .regularExpression)
            var targets: [String] = []
            var pending = false
            for word in bare.split(whereSeparator: \.isWhitespace).map(String.init) {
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
        "~/.zshrc", "~/.zprofile", "~/.bashrc", "~/.bash_profile", "~/.profile", "~/.config/fish/config.fish"
    ]
    private static let launchPrefixes = [
        "~/Library/LaunchAgents/", "/Library/LaunchAgents/", "/Library/LaunchDaemons/"
    ]
    private static let secretPrefixes = ["~/.ssh", "~/.aws", "~/.gnupg", "~/.kube"]
    private static let maxDisplay = 80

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
        let plain = command
            .replacingOccurrences(of: #"\d*>&-?\d+"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: "&>", with: ">")
        var result: [Segment] = []
        var terminator: String?
        for line in plain.split(separator: "\n", omittingEmptySubsequences: false).map(String.init) {
            if let end = terminator {
                if line.trimmingCharacters(in: .whitespaces) == end {
                    terminator = nil
                } else {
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
        line
            .replacingOccurrences(of: "&&", with: ";").replacingOccurrences(of: "||", with: ";")
            .split(whereSeparator: { $0 == ";" || $0 == "|" || $0 == "&" })
            .compactMap { part -> Segment? in
                var words = part.split(whereSeparator: \.isWhitespace).map(String.init)
                while let first = words.first, first == "sudo" || first == "env" || first.contains("=") {
                    words.removeFirst()
                }
                guard let command = words.first else { return nil }
                let text = words.joined(separator: " ")
                let tokens = RuleEngine.tokens(in: RuleEngine.strippingQuotedArguments(String(part)))
                    .dropFirst()
                    .filter { !$0.contains(">") && !$0.contains("<") }
                    .map(RuleEngine.normalizePathToken)
                return Segment(
                    command: (command as NSString).lastPathComponent,
                    words: Array(words.dropFirst()),
                    text: text.count > maxDisplay ? String(text.prefix(maxDisplay - 1)) + "…" : text,
                    pathTokens: heredocBody ? [] : tokens,
                    redirectTargets: heredocBody ? [] : Segment.targets(in: String(part)),
                    isHeredocBody: heredocBody)
            }
    }

    /// The terminator of a `<<WORD` (or `<<-'WORD'`) on this line, if any.
    private static func heredocMarker(in line: String) -> String? {
        guard let match = line.range(of: #"<<-?\s*['"]?\w+"#, options: .regularExpression) else { return nil }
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
