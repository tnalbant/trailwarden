// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import CryptoKit
import Foundation

/// Reads, never writes, the protection settings of Claude Code, Codex CLI and
/// Gemini CLI, and remembers what they said and when.
public enum ProtectionReader {
    public static func read(_ file: URL, agent: Agent) -> ProtectionSnapshot? {
        guard let data = try? Data(contentsOf: file, options: .mappedIfSafe),
              let text = String(data: data, encoding: .utf8)
        else { return nil }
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
    /// newest stored snapshot of that path. Returns the number written.
    public static func refresh(
        store: EventStore,
        home: URL = FileManager.default.homeDirectoryForCurrentUser,
        sessionCwds: [String],
        now: Date) throws -> Int
    {
        var written = 0
        for file in AgentSettingsScan.candidateFiles(home: home, sessionCwds: sessionCwds) {
            guard let agent = agent(for: file),
                  let snapshot = read(file, agent: agent)
            else { continue }
            let path = AgentSettingsScan.shortPath(file, home: home)
            if try store.recordSnapshot(snapshot, path: path, at: now) {
                written += 1
            }
        }
        return written
    }

    static func digest(of json: String) -> String {
        SHA256.hash(data: Data(json.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    private static func agent(for file: URL) -> Agent? {
        let path = file.path
        if path.contains("/.codex/") {
            return .codex
        }
        if path.contains("/.gemini/") {
            return .gemini
        }
        if path.contains("/.claude/") {
            return .claudeCode
        }
        return nil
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
