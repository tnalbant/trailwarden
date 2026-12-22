// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import Foundation

/// One reading of how full an agent's usage allowance was, taken from a
/// transcript line. Never fetched: it is what the agent itself wrote down, so it
/// is as old as the last session and always an estimate of today's state.
public struct QuotaSample: Sendable, Equatable {
    public enum Window: String, Sendable {
        /// Codex' short window (typically 5 hours).
        case primary
        /// Codex' long window (typically a week).
        case secondary
        /// A "usage limit reached" message: the allowance ran out at `ts`.
        case limit
    }

    public enum Source: String, Sendable {
        case codexRateLimits
        case claudeLimitMessage
    }

    public let agent: Agent
    public let sessionID: String?
    public let ts: Date
    public let window: Window
    public let usedPercent: Double?
    public let windowMinutes: Int?
    public let resetsAt: Date?
    public let source: Source

    public init(
        agent: Agent,
        sessionID: String?,
        ts: Date,
        window: Window,
        usedPercent: Double?,
        windowMinutes: Int?,
        resetsAt: Date?,
        source: Source)
    {
        self.agent = agent
        self.sessionID = sessionID
        self.ts = ts
        self.window = window
        self.usedPercent = usedPercent
        self.windowMinutes = windowMinutes
        self.resetsAt = resetsAt
        self.source = source
    }
}

/// Codex writes `rate_limits` on its `token_count` events (codex-rs
/// `TokenCountEvent`): a `primary` and a `secondary` window, each with
/// `used_percent`, `window_minutes` and a reset given either as
/// `resets_in_seconds` (relative to the record) or `resets_at` (unix seconds).
enum CodexRateLimits {
    static func samples(payload: [String: Any], ts: Date, sessionID: String) -> [QuotaSample] {
        guard let limits = payload["rate_limits"] as? [String: Any] else { return [] }
        return [QuotaSample.Window.primary, .secondary].compactMap { window in
            guard let entry = limits[window.rawValue] as? [String: Any] else { return nil }
            let used = number(entry["used_percent"])
            let resets: Date? = if let seconds = number(entry["resets_in_seconds"]) {
                ts.addingTimeInterval(seconds)
            } else if let unix = number(entry["resets_at"]) {
                Date(timeIntervalSince1970: unix)
            } else {
                nil
            }
            // Neither a fullness nor a reset: not a window this reads.
            guard used != nil || resets != nil else { return nil }
            return QuotaSample(
                agent: .codex,
                sessionID: sessionID.isEmpty ? nil : sessionID,
                ts: ts,
                window: window,
                usedPercent: used,
                windowMinutes: number(entry["window_minutes"]).map { Int($0) },
                resetsAt: resets,
                source: .codexRateLimits)
        }
    }

    private static func number(_ value: Any?) -> Double? {
        // `value is Bool` is true of any 0 or 1, so an allowance 0 % used read as unknown.
        guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID()
        else { return nil }
        let double = number.doubleValue
        return double.isFinite ? double : nil
    }
}

/// Claude Code shows "Claude AI usage limit reached|<unix>" (older) or
/// "5-hour limit reached ∙ resets 3pm (Europe/Istanbul)" (newer) as an assistant
/// or system line. Only short assistant/system text counts: a prose answer that
/// merely mentions the phrase, or something the user typed, is not a hit.
enum ClaudeLimitMessage {
    static let maxLength = 200

    /// The sample for one line of a Claude Code transcript, or `nil`.
    static func sample(object: [String: Any], type: String, ts: Date, sessionID: String) -> QuotaSample? {
        guard type == "assistant" || type == "system" else { return nil }
        if let structured = structuredSample(object: object, ts: ts, sessionID: sessionID) {
            return structured
        }
        for text in texts(object: object, type: type) {
            if let found = sample(text: text, ts: ts, sessionID: sessionID) {
                return found
            }
        }
        return nil
    }

    /// Claude Code 2.1.x: `quotaLimits` with `status` "rejected" and `resetsAt`
    /// (unix seconds, or milliseconds).
    private static func structuredSample(object: [String: Any], ts: Date, sessionID: String) -> QuotaSample? {
        guard let limits = object["quotaLimits"] as? [String: Any],
              limits["status"] as? String == "rejected" else { return nil }
        var resets: Date?
        if let raw = limits["resetsAt"] as? NSNumber, raw.doubleValue.isFinite,
           raw.doubleValue > 0
        {
            let value = raw.doubleValue
            resets = Date(timeIntervalSince1970: value > 1e12 ? value / 1000 : value)
        }
        return QuotaSample(
            agent: .claudeCode,
            sessionID: sessionID.isEmpty ? nil : sessionID,
            ts: ts,
            window: .limit,
            usedPercent: nil,
            windowMinutes: (limits["rateLimitType"] as? String).flatMap(windowMinutes(named:)),
            resetsAt: resets,
            source: .claudeLimitMessage)
    }

    /// The length of the window that ran out: `five_hour`, `seven_day` (also per
    /// model, `seven_day_opus`), or as a message words it.
    private static func windowMinutes(named name: String) -> Int? {
        let name = name.lowercased()
        if ["five_hour", "5-hour"].contains(where: name.contains) {
            return 5 * 60
        }
        return ["seven_day", "weekly"].contains(where: name.contains) ? 7 * 24 * 60 : nil
    }

    static func sample(text: String, ts: Date, sessionID: String) -> QuotaSample? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count <= maxLength,
              let range = trimmed.range(of: "limit reached", options: .caseInsensitive) else { return nil }
        let tail = String(trimmed[range.upperBound...])
        let hasSeparator = tail.first { !$0.isWhitespace }.map { "|∙·•".contains($0) } ?? false
        guard hasSeparator || trimmed.range(of: "usage limit reached", options: .caseInsensitive) != nil
        else {
            return nil
        }
        return QuotaSample(
            agent: .claudeCode,
            sessionID: sessionID.isEmpty ? nil : sessionID,
            ts: ts,
            window: .limit,
            usedPercent: nil,
            windowMinutes: windowMinutes(named: trimmed),
            resetsAt: resetDate(in: tail, after: ts),
            source: .claudeLimitMessage)
    }

    private static func texts(object: [String: Any], type: String) -> [String] {
        if type == "system" {
            return (object["content"] as? String).map { [$0] } ?? []
        }
        guard let message = object["message"] as? [String: Any] else { return [] }
        if let text = message["content"] as? String {
            return [text]
        }
        let blocks = message["content"] as? [[String: Any]] ?? []
        return blocks.compactMap { $0["type"] as? String == "text" ? $0["text"] as? String : nil }
    }

    /// A unix time (`|1795600000`), or a clock time ("resets 3pm (UTC)", "resets 15:30")
    /// as the next time that clock shows after the message.
    private static func resetDate(in tail: String, after ts: Date) -> Date? {
        var rest = tail.drop { $0.isWhitespace || "|∙·•-—:".contains($0) }
        if let unix = Self.firstMatch("^(\\d{9,11})\\b", in: String(rest)).flatMap({ Double($0[0]) }) {
            return Date(timeIntervalSince1970: unix)
        }
        if rest.lowercased().hasPrefix("resets") {
            rest = rest.dropFirst(6).drop { $0.isWhitespace }
            if rest.lowercased().hasPrefix("at ") {
                rest = rest.dropFirst(3)
            }
        }
        guard let clock = firstMatch("^(\\d{1,2})(?::(\\d{2}))?\\s*(am|pm)?", in: String(rest).lowercased()),
              var hour = Int(clock[0]) else { return nil }
        let minute = Int(clock[1]) ?? 0
        let meridiem = clock[2]
        if meridiem.isEmpty, clock[1].isEmpty {
            return nil
        } // a bare number is not a time
        if meridiem == "pm", hour < 12 {
            hour += 12
        }
        if meridiem == "am", hour == 12 {
            hour = 0
        }
        guard hour < 24, minute < 60 else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone(in: String(rest)) ?? .current
        return calendar.nextDate(
            after: ts, matching: DateComponents(hour: hour, minute: minute, second: 0),
            matchingPolicy: .nextTime)
    }

    private static func zone(in text: String) -> TimeZone? {
        firstMatch("\\(([^)]+)\\)", in: text).flatMap { TimeZone(identifier: $0[0]) }
    }

    /// The capture groups of the first match, `""` for a group that did not take part.
    private static func firstMatch(_ pattern: String, in text: String) -> [String]? {
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text))
        else { return nil }
        return (1 ..< match.numberOfRanges).map { index in
            Range(match.range(at: index), in: text).map { String(text[$0]) } ?? ""
        }
    }
}

public extension QuotaSample {
    /// Whether the window is the short one of two, by its length: a free Codex
    /// plan has one window of thirty days and reports it as the first.
    var isShortWindow: Bool {
        windowMinutes.map { $0 <= 24 * 60 } ?? (window == .primary)
    }
}

public extension [QuotaSample] {
    /// The fullness readings that can still describe the present: a Codex window
    /// whose reset time has passed has refilled since, so its old percentage is
    /// dropped. Claude limit messages are events, not fullness, and stay out.
    func current(at now: Date = Date()) -> [QuotaSample] {
        filter { sample in
            guard sample.window != .limit, sample.usedPercent != nil else { return false }
            return sample.resetsAt.map { $0 > now } ?? true
        }
    }

    /// The rows the quota card lists, without what says nothing about the present:
    /// a Claude limit message older than seven days, and a Codex window that has
    /// been refilled since it was read.
    func withoutOldReadings(at now: Date = Date()) -> [QuotaSample] {
        filter { sample in
            if sample.window == .limit {
                return sample.ts >= now.addingTimeInterval(-7 * 86400)
            }
            let refilled = sample.resetsAt
                ?? sample.windowMinutes.map { sample.ts.addingTimeInterval(Double($0) * 60) }
            return refilled.map { $0 > now } ?? true
        }
    }
}
