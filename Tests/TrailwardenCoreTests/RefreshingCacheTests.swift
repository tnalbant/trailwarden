// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

@testable import TrailwardenCore
import XCTest

@MainActor
final class RefreshingCacheTests: XCTestCase {
    /// A clock the test moves by hand; the cache's waits move it too.
    @MainActor
    private final class Clock {
        var now = Date(timeIntervalSince1970: 1_800_000_000) // 2027-01-15 08:00 UTC
        var waits: [TimeInterval] = []

        func wait(_ seconds: TimeInterval) {
            waits.append(seconds)
            now += seconds
        }
    }

    /// Counts builds per key and can hold them until the test lets them go.
    private actor Builder {
        private(set) var builds: [Int: Int] = [:]
        private var held = false
        private var waiting: [CheckedContinuation<Void, Never>] = []

        func hold() {
            held = true
        }

        func release() {
            held = false
            waiting.forEach { $0.resume() }
            waiting = []
        }

        func build(_ key: Int) async -> String {
            builds[key, default: 0] += 1
            let number = builds[key] ?? 0
            if held {
                await withCheckedContinuation { waiting.append($0) }
            }
            return "\(key)#\(number)"
        }

        func count(_ key: Int) -> Int {
            builds[key] ?? 0
        }
    }

    private var clock = Clock()
    private var builder = Builder()

    override func setUp() async throws {
        clock = Clock()
        builder = Builder()
    }

    private func makeCache() -> RefreshingCache<Int, String> {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .current
        let clock = clock
        let builder = builder
        return RefreshingCache(
            minimumInterval: 30,
            calendar: calendar,
            now: { clock.now },
            sleep: { seconds in await clock.wait(seconds) },
            build: { key in await builder.build(key) })
    }

    private func untilBuilding(_ cache: RefreshingCache<Int, String>, _ key: Int) async {
        while !cache.isBuilding(key) {
            await Task.yield()
        }
    }

    func testBuildsOnceAndKeepsTheValueForTheSameVersion() async {
        let cache = makeCache()
        XCTAssertNil(cache.value(for: 7))
        await cache.refresh(7, version: 1)
        await cache.refresh(7, version: 1)
        XCTAssertEqual(cache.value(for: 7), "7#1")
        let builds = await builder.count(7)
        XCTAssertEqual(builds, 1)
        XCTAssertFalse(cache.isBuilding(7))
    }

    func testRequestsDuringABuildJoinIt() async {
        let cache = makeCache()
        await builder.hold()
        let first = Task { await cache.refresh(30, version: 1) }
        await untilBuilding(cache, 30)
        let second = Task { await cache.refresh(30, version: 1) }
        for _ in 0 ..< 20 {
            await Task.yield()
        }
        await builder.release()
        await first.value
        await second.value
        let builds = await builder.count(30)
        XCTAssertEqual(builds, 1)
        XCTAssertEqual(cache.value(for: 30), "30#1")
    }

    func testANewVersionSoonAfterABuildWaitsOutTheInterval() async {
        let cache = makeCache()
        await cache.refresh(7, version: 1)
        clock.now += 10
        await cache.refresh(7, version: 2)
        XCTAssertEqual(clock.waits, [20])
        XCTAssertEqual(cache.value(for: 7), "7#2")
        let builds = await builder.count(7)
        XCTAssertEqual(builds, 2)
    }

    func testANewVersionAfterTheIntervalRebuildsAtOnce() async {
        let cache = makeCache()
        await cache.refresh(7, version: 1)
        clock.now += 31
        await cache.refresh(7, version: 2)
        XCTAssertEqual(clock.waits, [])
        XCTAssertEqual(cache.value(for: 7), "7#2")
    }

    func testTheOldValueStaysWhileItIsRebuilt() async {
        let cache = makeCache()
        await cache.refresh(90, version: 1)
        clock.now += 60
        await builder.hold()
        let refresh = Task { await cache.refresh(90, version: 2) }
        await untilBuilding(cache, 90)
        XCTAssertEqual(cache.value(for: 90), "90#1")
        await builder.release()
        await refresh.value
        XCTAssertEqual(cache.value(for: 90), "90#2")
    }

    func testEachKeyKeepsItsOwnValue() async {
        let cache = makeCache()
        await cache.refresh(7, version: 1)
        await cache.refresh(30, version: 1)
        await cache.refresh(7, version: 1)
        XCTAssertEqual(cache.value(for: 7), "7#1")
        XCTAssertEqual(cache.value(for: 30), "30#1")
        let sevens = await builder.count(7)
        let thirties = await builder.count(30)
        XCTAssertEqual([sevens, thirties], [1, 1])
    }

    func testAValueFromAnEarlierDayIsRebuilt() async {
        let cache = makeCache()
        await cache.refresh(7, version: 1)
        clock.now += 86400
        await cache.refresh(7, version: 1)
        XCTAssertEqual(cache.value(for: 7), "7#2")
    }

    func testACancelledWaitBuildsNothing() async {
        let clock = clock
        let builder = builder
        let cache = RefreshingCache<Int, String>(
            now: { clock.now },
            sleep: { _ in throw CancellationError() },
            build: { key in await builder.build(key) })
        await cache.refresh(7, version: 1)
        clock.now += 5
        await cache.refresh(7, version: 2)
        XCTAssertEqual(cache.value(for: 7), "7#1")
        let builds = await builder.count(7)
        XCTAssertEqual(builds, 1)
    }

    func testABuildWhoseCallerWasCancelledIsStillStored() async {
        let cache = makeCache()
        await builder.hold()
        let refresh = Task { await cache.refresh(7, version: 1) }
        await untilBuilding(cache, 7)
        refresh.cancel()
        await builder.release()
        await refresh.value
        XCTAssertEqual(cache.value(for: 7), "7#1")
        await cache.refresh(7, version: 1)
        let builds = await builder.count(7)
        XCTAssertEqual(builds, 1)
    }

    func testOnChangeReportsTheStartAndTheEndOfABuild() async {
        let cache = makeCache()
        var changes = 0
        cache.onChange = { changes += 1 }
        await cache.refresh(7, version: 1)
        XCTAssertEqual(changes, 2)
    }
}
