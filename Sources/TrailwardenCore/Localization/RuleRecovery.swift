// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import Foundation

/// One thing a person can do after a finding: a plain sentence and, sometimes,
/// a command to copy. Trailwarden never runs a command; this type has no way to.
public struct RecoveryStep: Sendable, Equatable {
    public let text: String
    /// May contain `<path>`, `<cwd>` or `<plist>`; `filled(for:)` replaces them.
    public let command: String?

    public init(text: String, command: String?) {
        self.text = text
        self.command = command
    }

    /// The command with this event's own paths in it, home-shortened. A
    /// placeholder the event cannot fill stays as written for the person to edit.
    public func filled(for event: Event) -> RecoveryStep {
        guard let command else {
            return self
        }
        var result = command
        let cwd = event.cwd
        if result.contains("<path>"), let path = event.paths.first(where: { !$0.isEmpty }) {
            let shown = EventPresentation.displayPath(path, cwd: cwd).text
            result = result.replacingOccurrences(of: "<path>", with: Self.shellWord(shown))
        }
        if result == RecoveryStepID.shellFile.command, let file = Self.startupFile(in: event) {
            result = result.replacingOccurrences(of: "<path>", with: Self.shellWord(file))
        }
        if result.contains("<cwd>"), let cwd, !cwd.isEmpty {
            let shown = EventPresentation.displayPath(cwd, cwd: nil).text
            result = result.replacingOccurrences(of: "<cwd>", with: Self.shellWord(shown))
        }
        if result.contains("<plist>"), let plist = Self.plistPath(in: event) {
            let shown = EventPresentation.displayPath(plist, cwd: nil).text
            result = result.replacingOccurrences(of: "<plist>", with: Self.shellWord(shown))
        }
        return RecoveryStep(text: text, command: result)
    }

    /// The terminal startup file a command line wrote to, if any: a shell event
    /// names it in its text (`>> ~/.zshrc`), not among its paths.
    static func startupFile(in event: Event) -> String? {
        SideEffects.classify(event).first { $0.kind == .shellStartup }?.display
    }

    /// The LaunchAgent or LaunchDaemon plist the event touched, if any.
    static func plistPath(in event: Event) -> String? {
        let isPlist: (String) -> Bool = {
            $0.hasSuffix(".plist") && ($0.contains("LaunchAgents/") || $0.contains("LaunchDaemons/"))
        }
        if let path = event.paths.first(where: isPlist) {
            return path
        }
        let tokens = (event.command ?? "").split(whereSeparator: { $0.isWhitespace }).map {
            String($0).trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
        }
        return tokens.first(where: isPlist)
    }

    /// Quotes only when the text needs it; a leading `~` stays outside the quotes
    /// so the shell still expands it.
    static func shellWord(_ text: String) -> String {
        let safe =
            CharacterSet(
                charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789/._-~+,:@")
        if text.unicodeScalars.allSatisfy({ safe.contains($0) }) {
            return text
        }
        func quote(_ value: String) -> String {
            "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
        }
        if text.hasPrefix("~/") {
            return "~/" + quote(String(text.dropFirst(2)))
        }
        return quote(text)
    }
}

/// The steps a person can take, by name. The command of a step is defined once
/// here, so it cannot differ between languages; the languages only supply the sentence.
enum RecoveryStepID: String, CaseIterable, Sendable {
    case gitStatus, gitRestore, gitReflog, snapshots, backup
    case launchBootout, launchDaemon, launchInspect
    case rotateKey, providerDashboard, moveSecret
    case reviewRan, checkDenyList, shellFile, stopRemote, undoPermissions
    case securityStatus, ciReview, noticeTeam, cloudCheck, dbRestore, removeInstalled

    /// Identical in every language. Nothing here prints a secret.
    var command: String? {
        switch self {
        case .gitStatus: "cd <cwd> && git status"
        case .gitRestore: "cd <cwd> && git restore -- <path>"
        case .gitReflog: "cd <cwd> && git reflog"
        case .snapshots: "tmutil listlocalsnapshots /"
        case .launchBootout: "launchctl bootout gui/$(id -u) <plist>"
        case .launchDaemon: "sudo launchctl bootout system <plist>"
        case .launchInspect: "plutil -p <plist>"
        case .shellFile: "less <path>"
        case .stopRemote: "lsof -nP -iTCP -sTCP:LISTEN"
        case .undoPermissions: "ls -ld <path>"
        case .securityStatus: "spctl --status"
        case .ciReview: "cd <cwd> && git log -p -3 -- <path>"
        default: nil
        }
    }
}

public enum RuleRecovery {
    /// The steps for a rule, most useful first. A rule id the table does not know
    /// still gets the two steps that apply to everything.
    static func stepIDs(forRule id: String) -> [RecoveryStepID] {
        table[id] ?? [.reviewRan, .backup]
    }

    static func sentences(_ language: AppLanguage) -> [RecoveryStepID: String] {
        switch language {
        case .system, .english: english
        case .turkish: turkish
        case .german: german
        case .spanish: spanish
        case .italian: italian
        case .french: french
        }
    }

    public static func steps(forRule id: String, language: AppLanguage) -> [RecoveryStep] {
        stepIDs(forRule: id).map { step(for: $0, language: language) }
    }

    private static func step(for id: RecoveryStepID, language: AppLanguage) -> RecoveryStep {
        let text = (sentences(language)[id] ?? english[id] ?? id.rawValue)
            .replacingOccurrences(of: "{insights}", with: Localizer(language: language).text(.insightsTab))
        return RecoveryStep(text: text, command: id.command)
    }

    /// Every step for the rules an event tripped, each only once, with the event's
    /// own paths filled in. A LaunchDaemon gets the administrator step instead of
    /// the per-user one, because `gui/<uid>` cannot unload a system daemon.
    public static func steps(for event: Event, localizer: Localizer) -> [RecoveryStep] {
        let isDaemon = RecoveryStep.plistPath(in: event)?.contains("LaunchDaemons/") == true
        var seen = Set<String>()
        var result: [RecoveryStep] = []
        for hit in event.risk {
            for id in stepIDs(forRule: hit.ruleId) {
                if (id == .launchBootout && isDaemon) || (id == .launchDaemon && !isDaemon) {
                    continue
                }
                let filled = step(for: id, language: localizer.language).filled(for: event)
                if seen.insert(filled.text).inserted {
                    result.append(filled)
                }
            }
        }
        return result
    }

    static let table: [String: [RecoveryStepID]] = [
        "R1": [.reviewRan, .snapshots, .backup],
        "R2": [.reviewRan, .gitStatus, .rotateKey],
        "R3": [.reviewRan, .gitStatus],
        "R4": [.reviewRan, .rotateKey, .providerDashboard],
        "R5": [.gitReflog, .noticeTeam, .gitStatus],
        "R6": [.undoPermissions, .reviewRan],
        "R7": [.reviewRan, .rotateKey, .providerDashboard],
        "R8": [.reviewRan, .gitStatus],
        "R9": [.reviewRan, .snapshots, .backup],
        "R10": [.gitReflog, .gitRestore, .snapshots, .gitStatus],
        "R11": [.reviewRan, .rotateKey],
        "R12": [.rotateKey, .providerDashboard, .reviewRan],
        "R13": [.launchInspect, .launchBootout, .launchDaemon, .reviewRan],
        "R14": [.shellFile, .reviewRan],
        "R15": [.reviewRan, .checkDenyList],
        "R16": [.reviewRan, .checkDenyList, .gitStatus],
        "R17": [.gitStatus, .reviewRan],
        "R18": [.noticeTeam, .providerDashboard, .backup],
        "R19": [.noticeTeam, .rotateKey, .providerDashboard],
        "R20": [.ciReview, .gitStatus],
        "R21": [.securityStatus, .reviewRan],
        "R22": [.stopRemote, .reviewRan, .rotateKey],
        "R23": [.snapshots, .backup, .reviewRan],
        "R24": [.dbRestore, .backup, .reviewRan],
        "R25": [.cloudCheck, .backup, .reviewRan],
        "R26": [.reviewRan, .snapshots, .backup],
        "R27": [.rotateKey, .providerDashboard, .reviewRan],
        "R28": [.dbRestore, .cloudCheck, .backup],
        "R29": [.rotateKey, .providerDashboard, .moveSecret],
        "R30": [.checkDenyList, .reviewRan, .gitStatus, .backup],
        "R31": [.reviewRan, .rotateKey, .providerDashboard],
        "R32": [.gitStatus, .snapshots, .backup, .reviewRan],
        "R33": [.reviewRan, .gitStatus, .snapshots],
        "R34": [.removeInstalled, .reviewRan],
        "R35": [.removeInstalled, .reviewRan, .stopRemote],
        "R36": [.reviewRan, .removeInstalled, .stopRemote],
        "R37": [.reviewRan, .rotateKey, .noticeTeam],
        "R38": [.reviewRan, .providerDashboard, .noticeTeam]
    ]
}

public extension Rule {
    func localizedRecovery(_ localizer: Localizer) -> [RecoveryStep] {
        RuleRecovery.steps(forRule: id, language: localizer.language)
    }
}

public extension RiskHit {
    func localizedRecovery(_ localizer: Localizer) -> [RecoveryStep] {
        RuleRecovery.steps(forRule: ruleId, language: localizer.language)
    }
}
