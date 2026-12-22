// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

/// Six kinds of warning, so 38 headlines read as a few groups a reader can
/// filter by: what was deleted, which secret, which program, which Mac
/// setting, which agent control, what changed online.
///
/// Every built-in rule belongs to exactly one; `RuleFamilyTests` fails a rule
/// added without one. `other` is only for a rule Trailwarden does not know (a
/// rules file written by hand, an id from a newer version).
public enum RuleFamily: String, CaseIterable, Sendable {
    case deletion, secrets, software, system, agents, online, other

    /// The families a reader can pick, in the order they are shown.
    public static let shown: [RuleFamily] = [.deletion, .secrets, .software, .system, .agents, .online]

    public static func of(ruleId: String) -> RuleFamily {
        byRule[ruleId] ?? .other
    }

    public func name(_ localizer: Localizer) -> String {
        localizer.text(key)
    }

    static let members: [RuleFamily: [String]] = [
        // Files, folders, disks and data that are gone or buried.
        .deletion: ["R1", "R10", "R23", "R24", "R28", "R32", "R33"],
        // Passwords and keys read, typed, left in a file or sent away.
        .secrets: ["R4", "R7", "R11", "R12", "R27", "R29", "R31"],
        // Code fetched and run, programs installed, jobs that stay behind.
        .software: ["R2", "R13", "R34", "R35"],
        // Administrator rights, permissions, system folders, Mac protections.
        .system: ["R3", "R6", "R8", "R9", "R14", "R21", "R22"],
        // An agent loosening its own leash, or hiding what it did.
        .agents: ["R15", "R16", "R17", "R26", "R30", "R36"],
        // Changes other people see: GitHub, packages, pipelines, cloud, connected services.
        .online: ["R5", "R18", "R19", "R20", "R25", "R37", "R38"]
    ]

    private static let byRule: [String: RuleFamily] = {
        var map: [String: RuleFamily] = [:]
        for (family, ids) in members {
            for id in ids {
                map[id] = family
            }
        }
        return map
    }()

    private var key: UIString {
        switch self {
        case .deletion: .familyDeletion
        case .secrets: .familySecrets
        case .software: .familySoftware
        case .system: .familySystem
        case .agents: .familyAgents
        case .online: .familyOnline
        case .other: .familyOther
        }
    }
}
