// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import Foundation

/// Keeps the last built value per key and decides when it is worth building
/// again: a value made for an older index version, or on an earlier day, is
/// rebuilt, but at most once per `minimumInterval`; a key never has two builds
/// running at once — a second request waits for the running one.
///
/// It is what lets an expensive page (the Insights report card) show the card
/// it already has while a fresh one is built, instead of blanking on every
/// view rebuild and rebuilding on every live pass.
@MainActor
public final class RefreshingCache<Key: Hashable & Sendable, Value: Sendable> {
    public typealias Builder = @Sendable (Key) async -> Value
    public typealias Sleeper = @Sendable (TimeInterval) async throws -> Void

    private struct Entry {
        let value: Value
        let version: Int
        let builtAt: Date
    }

    private enum Decision {
        case fresh
        case build
        case wait(TimeInterval)
    }

    public let minimumInterval: TimeInterval
    /// Called after a value is stored or a build starts or ends, so an
    /// observable owner can publish the change.
    public var onChange: (() -> Void)?

    private let build: Builder
    private let now: @MainActor () -> Date
    private let sleep: Sleeper
    private let calendar: Calendar
    private var entries: [Key: Entry] = [:]
    private var running: [Key: Task<Void, Never>] = [:]

    public init(
        minimumInterval: TimeInterval = 30,
        calendar: Calendar = .current,
        now: @escaping @MainActor () -> Date = { Date() },
        sleep: @escaping Sleeper = { try await Task.sleep(for: .seconds($0)) },
        build: @escaping Builder)
    {
        self.minimumInterval = minimumInterval
        self.calendar = calendar
        self.now = now
        self.sleep = sleep
        self.build = build
    }

    /// The last value built for `key`, however old.
    public func value(for key: Key) -> Value? {
        entries[key]?.value
    }

    /// Whether a build of `key` is running now.
    public func isBuilding(_ key: Key) -> Bool {
        running[key] != nil
    }

    /// Brings `key` up to `version`. Returns at once when the stored value is
    /// current; joins a build already running for `key`; waits out the rest of
    /// `minimumInterval` when the stored value is stale but was built recently.
    /// A cancelled caller stops waiting, but a build it started still finishes
    /// and is stored.
    public func refresh(_ key: Key, version: Int) async {
        while !Task.isCancelled {
            if let task = running[key] {
                await task.value
                continue
            }
            switch decision(for: key, version: version) {
            case .fresh:
                return
            case .build:
                await start(key, version: version).value
            case let .wait(seconds):
                do {
                    try await sleep(seconds)
                } catch {
                    return
                }
            }
        }
    }

    private func decision(for key: Key, version: Int) -> Decision {
        guard let entry = entries[key] else { return .build }
        let current = now()
        if entry.version == version, calendar.isDate(entry.builtAt, inSameDayAs: current) {
            return .fresh
        }
        let elapsed = current.timeIntervalSince(entry.builtAt)
        return elapsed >= minimumInterval ? .build : .wait(minimumInterval - elapsed)
    }

    private func start(_ key: Key, version: Int) -> Task<Void, Never> {
        let build = build
        let task = Task { [weak self] in
            let value = await build(key)
            self?.store(value, for: key, version: version)
        }
        running[key] = task
        onChange?()
        return task
    }

    private func store(_ value: Value, for key: Key, version: Int) {
        entries[key] = Entry(value: value, version: version, builtAt: now())
        running[key] = nil
        onChange?()
    }
}
