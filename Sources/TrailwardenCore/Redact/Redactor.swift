// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import Foundation

/// How aggressively text is scrubbed before it is stored, shown or exported.
public enum RedactionLevel: String, Codable, Sendable, CaseIterable {
    /// Credentials and key material. Keeps paths readable.
    case normal
    /// `normal` plus e-mail addresses and user names in home paths.
    case strict
}

/// Masking pass for everything that leaves the store: previews, commands, raw
/// JSON lines and exported reports.
///
/// Patterns run most-specific first, so a GitHub token is reported as a token
/// rather than swallowed by the generic long-blob rule.
public struct Redactor: Sendable {
    public let level: RedactionLevel

    public init(level: RedactionLevel = .normal) {
        self.level = level
    }

    /// Base64 and a long file path share an alphabet, so a deep path would be
    /// stored as `/[redacted:blob]` without this. A path has many short segments
    /// of mostly lower-case words; base64 has a slash only every 64 characters or
    /// so, by chance, and is dense with digits and capitals. All three must look
    /// like a path before a match is kept — a credential that merely happens to
    /// contain three slashes is still masked.
    @Sendable static func isPathLike(_ text: Substring) -> Bool {
        let segments = text.split(separator: "/", omittingEmptySubsequences: false)
        guard segments.count >= 4, segments.allSatisfy({ $0.count <= 48 }) else { return false }
        let letters = text.unicodeScalars.filter { CharacterSet.letters.contains($0) }
        let digits = text.unicodeScalars.filter { CharacterSet.decimalDigits.contains($0) }.count
        let capitals = letters.filter { CharacterSet.uppercaseLetters.contains($0) }.count
        let length = max(1, text.unicodeScalars.count)
        return Double(digits) / Double(length) <= 0.08
            && Double(capitals) / Double(max(1, letters.count)) <= 0.3
    }

    /// Only applied at `.strict`.
    static let strictRules: [Rule] = [
        compile("\\b[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\\.[A-Za-z]{2,}\\b", "[redacted:email]"),
        compile("/(?:Users|home)/[^/\\s\"']+", "~")
    ].compactMap(\.self)

    static var ruleCount: Int {
        baseRules.count + strictRules.count
    }

    private var activeRules: [Rule] {
        switch level {
        case .normal: Self.baseRules
        case .strict: Self.baseRules + Self.strictRules
        }
    }

    // MARK: - Redaction

    public func redact(_ text: String) -> String {
        var result = text
        // One pass finds the words of every rule; raw transcript lines run to
        // megabytes, and most hold no secret.
        let found = Self.hintScanner.scanASCII(text)
        for rule in activeRules {
            if !rule.hints.isEmpty, !rule.hints.contains(where: { found.contains($0) }) {
                continue
            }
            if let shape = rule.shape, !shape.mayBe(in: result) {
                continue
            }
            let range = NSRange(result.startIndex..., in: result)
            if let keep = rule.keep {
                // Replace from the end so earlier ranges stay valid.
                for match in rule.regex.matches(in: result, range: range).reversed() {
                    guard let found = Range(match.range(at: rule.valueGroup), in: result),
                          !keep(result[found]) else { continue }
                    result.replaceSubrange(found, with: rule.template)
                }
                continue
            }
            result = rule.regex.stringByReplacingMatches(
                in: result,
                options: [],
                range: range,
                withTemplate: rule.template)
        }
        return result
    }

    /// The lines of `text` that hold a secret, with the line number (1-based)
    /// and the line as redacted. A line is a hit when redaction changes it.
    public func secretLines(in text: String) -> [(line: Int, redacted: String)] {
        var result: [(line: Int, redacted: String)] = []
        var number = 0
        text.enumerateLines { line, _ in
            number += 1
            let redacted = redact(line)
            if redacted != line {
                result.append((number, redacted))
            }
        }
        return result
    }

    /// `/Users/<name>/work` -> `~/work` (and `/home/<name>` on Linux exports).
    public func shortenHome(_ path: String) -> String {
        let range = NSRange(path.startIndex..., in: path)
        guard let rule = Self.strictRules.last else { return path }
        return rule.regex.stringByReplacingMatches(
            in: path,
            options: [],
            range: range,
            withTemplate: "~")
    }

    /// Redacts an event without touching identity or classification: the same id,
    /// time, agent, kind, tool and rule hits survive so the record stays auditable.
    /// Paths stay absolute here — the store keeps the real location, exports shorten it.
    public func redact(_ event: Event) -> Event {
        Event(
            id: event.id,
            ts: event.ts,
            agent: event.agent,
            sessionId: event.sessionId,
            kind: event.kind,
            cwd: event.cwd.map(redact),
            gitBranch: event.gitBranch.map(redact),
            tool: event.tool,
            command: event.command.map(redact),
            paths: event.paths.map(redact),
            preview: event.preview.map(redact),
            risk: event.risk,
            rawJSON: event.rawJSON.map(redact),
            usage: event.usage,
            role: event.role,
            diff: event.diff.map(redact))
    }

    /// `redact(_:)` of every event, in order, on all processor cores, on its way
    /// into the index. The raw record is cut to what the index keeps, except for
    /// the agents whose whole record R30 still has to read.
    func redactForIndex(_ events: [Event]) -> [Event] {
        ParallelMap.map(events, chunk: 64) { event in
            guard !ProtectionCheck.agents.contains(event.agent),
                  let raw = event.rawJSON else { return redact(event) }
            return redact(event.withRawJSON(nil)).withRawJSON(redactStart(of: raw))
        }
    }

    /// The start of a raw record, masked and cut to `EventStore.rawJSONLimit`. A
    /// record can run to megabytes, so only its first part is masked, unless
    /// masking shrank that part so much that the place it was cut would show: a
    /// secret cut in two there is no longer recognised.
    private func redactStart(of raw: String) -> String? {
        let part = 64 << 10
        if raw.utf8.count > 2 * part,
           let end = raw.utf8.index(raw.startIndex, offsetBy: part).samePosition(in: raw.unicodeScalars)
        {
            let masked = redact(String(raw[..<end]))
            if masked.utf8.count > part / 2 {
                return EventStore.cappedRawJSON(masked)
            }
        }
        return EventStore.cappedRawJSON(redact(raw))
    }

    /// What leaves the machine: secrets masked *and* the user name in home paths
    /// shortened to `~`.
    public func redactForExport(_ event: Event) -> Event {
        let base = redact(event)
        return Event(
            id: base.id,
            ts: base.ts,
            agent: base.agent,
            sessionId: base.sessionId,
            kind: base.kind,
            cwd: base.cwd.map(shortenHome),
            gitBranch: base.gitBranch,
            tool: base.tool,
            command: base.command.map(shortenHome),
            paths: base.paths.map(shortenHome),
            // Many previews are a path or a command; the user name goes too.
            preview: base.preview.map(shortenHome),
            risk: base.risk,
            rawJSON: base.rawJSON,
            usage: base.usage,
            role: base.role,
            diff: base.diff.map(shortenHome))
    }
}
