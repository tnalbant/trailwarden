// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import CryptoKit
import Foundation

/// Reads, never writes, the protection settings of Claude Code, Codex CLI and
/// Gemini CLI, and remembers what they said and when.
public enum ProtectionReader {
    public static func read(_ file: URL, agent: Agent) -> ProtectionSnapshot? {
        guard case let .content(data) = PatientReader.shared.read(file) else { return nil }
        return snapshot(of: data, agent: agent)
    }

    private static func snapshot(of data: Data, agent: Agent) -> ProtectionSnapshot? {
        guard let text = String(data: data, encoding: .utf8) else { return nil }
        let redactor = Redactor()
        switch agent {
        case .codex:
            return codex(text)
        case .claudeCode:
            guard let root = object(data) else { return nil }
            return claude(root, redactor)
        case .gemini:
            guard let root = object(data) else { return nil }
            return gemini(root, redactor)
        default:
            return nil
        }
    }

    /// Snapshots every candidate settings file whose content changed since the
    /// newest stored snapshot of that path, or that was modified after Trailwarden
    /// last saw it. Returns the number written.
    public static func refresh(
        store: EventStore,
        home: URL = FileManager.default.homeDirectoryForCurrentUser,
        sessionCwds: [String],
        now: Date) throws -> Int
    {
        try refreshed(store: store, home: home, sessionCwds: sessionCwds, now: now).written
    }

    /// `refresh`, and whether a file could not be opened yet. What was stored
    /// about that file stays as it is, and a later pass has to ask again.
    static func refreshed(
        store: EventStore,
        home: URL,
        sessionCwds: [String],
        now: Date,
        reader: PatientReader = .shared) throws -> (written: Int, isWaiting: Bool)
    {
        var written = 0
        var isWaiting = false
        for (file, path) in candidates(home: home, sessionCwds: sessionCwds) {
            guard let agent = agent(for: file) else { continue }
            let answer = reader.read(file)
            if answer == .waiting {
                isWaiting = true
                continue
            }
            let snapshot: ProtectionSnapshot
            if case let .content(data) = answer, let read = Self.snapshot(of: data, agent: agent) {
                snapshot = read
            } else if try store.hasSnapshots(path: path) {
                // The file is gone or unparsable: the agent ignores it, so what it
                // said no longer applies.
                snapshot = .absent(agent)
            } else {
                continue
            }
            let modified = (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?
                .contentModificationDate
            if try store.recordSnapshot(snapshot, path: path, at: now, modifiedAt: modified) {
                written += 1
            }
        }
        return (written, isWaiting)
    }

    /// The keys `refresh` stores under for one project: the user-level files
    /// plus that cwd's project-level files. Task 17 looks snapshots up with these.
    public static func pathKeys(forCwd cwd: String, home: URL) -> [String] {
        candidates(home: home, sessionCwds: [cwd]).map(\.key)
    }

    /// The project folder a stored key's `/x` deny entries stand under:
    /// `~/dev/app/.claude/settings.json` gives `<home>/dev/app`. Nil for the
    /// user-level files, which belong to no project.
    public static func projectRoot(forKey key: String, home: URL) -> String? {
        let userKeys = Set(candidates(home: home, sessionCwds: []).map(\.key))
        guard !userKeys.contains(key),
              key.hasSuffix("/.claude/settings.json") || key.hasSuffix("/.claude/settings.local.json")
        else { return nil }
        let full = key.hasPrefix("~/") ? home.path + key.dropFirst() : key
        let root = URL(fileURLWithPath: full).deletingLastPathComponent().deletingLastPathComponent().path
        return root.hasPrefix("/") ? root : nil
    }

    private static func candidates(home: URL, sessionCwds: [String]) -> [(file: URL, key: String)] {
        AgentSettingsScan.candidateFiles(home: home, sessionCwds: sessionCwds)
            .map { ($0, AgentSettingsScan.shortPath($0, home: home)) }
    }

    static func digest(of json: String) -> String {
        SHA256.hash(data: Data(json.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    private static func agent(for file: URL) -> Agent? {
        switch file.deletingLastPathComponent().lastPathComponent {
        case ".codex": .codex
        case ".gemini": .gemini
        case ".claude": .claudeCode
        default: nil
        }
    }

    private static func object(_ data: Data) -> [String: Any]? {
        (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }

    private static func strings(_ value: Any?, _ redactor: Redactor) -> [String] {
        (value as? [Any] ?? []).compactMap { ($0 as? String).map(redactor.redact) }
    }

    private static func claude(_ root: [String: Any], _ redactor: Redactor) -> ProtectionSnapshot {
        let permissions = root["permissions"] as? [String: Any] ?? [:]
        var hooks: [String: Int] = [:]
        for (event, entries) in root["hooks"] as? [String: Any] ?? [:] {
            hooks[event] = (entries as? [Any])?.count ?? 0
        }
        return ProtectionSnapshot(
            agent: .claudeCode,
            deny: strings(permissions["deny"], redactor),
            allow: strings(permissions["allow"], redactor),
            mode: (permissions["defaultMode"] as? String).map(redactor.redact),
            hooks: hooks)
    }

    /// Gemini's approval-mode key is not confirmed yet (Task 22 checks it on a
    /// real install), so `mode` stays nil.
    private static func gemini(_ root: [String: Any], _ redactor: Redactor) -> ProtectionSnapshot {
        let tools = root["tools"] as? [String: Any] ?? [:]
        return ProtectionSnapshot(
            agent: .gemini,
            deny: strings(tools["exclude"], redactor) + strings(root["excludeTools"], redactor),
            allow: strings(tools["core"], redactor) + strings(root["coreTools"], redactor))
    }

    /// Both keys give `approval_policy/sandbox_mode`; with only one set, that
    /// value alone; with neither, nil.
    private static func codex(_ text: String) -> ProtectionSnapshot {
        let top = TOMLLite.topLevel(text)
        let parts = [top["approval_policy"], top["sandbox_mode"]].compactMap(\.self)
        return ProtectionSnapshot(
            agent: .codex,
            mode: parts.isEmpty ? nil : Redactor().redact(parts.joined(separator: "/")))
    }
}
