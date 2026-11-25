// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

@testable import TrailwardenCore
import XCTest

/// The orchestration around `SessionEnded.due`: the setting, `stop()`, the
/// freshness of a note, and that none of it can block.
final class SessionEndedNotifierTests: XCTestCase {
    private final class Box<T>: @unchecked Sendable {
        private let lock = NSLock()
        private var value: T
        init(_ value: T) {
            self.value = value
        }

        func update(_ change: (inout T) -> Void) {
            lock.lock()
            change(&value)
            lock.unlock()
        }

        var get: T {
            lock.lock()
            defer { lock.unlock() }
            return value
        }
    }

    private let now = Date(timeIntervalSince1970: 1_795_000_000)

    /// `sessions` sessions of 60 events over 45 minutes, quiet for `quietFor`
    /// minutes; the first `messages` events of each are messages, not actions.
    private func store(sessions: Int, quietFor: Double = 15, messages: Int = 0) throws -> EventStore {
        let store = try EventStore()
        var events: [Event] = []
        for session in 0 ..< sessions {
            let last = now.addingTimeInterval(-quietFor * 60)
            let first = last.addingTimeInterval(-2700)
            for index in 0 ..< 60 {
                let ts = first.addingTimeInterval(last.timeIntervalSince(first) * Double(index) / 59)
                events.append(Event(
                    id: "n\(session)-\(index)", ts: ts, agent: .codex, sessionId: "n\(session)",
                    kind: index < messages ? .message : .toolCall, tool: "Bash", command: "ls", preview: "x"))
            }
        }
        try store.insert(events: events)
        return store
    }

    private func notifier(
        _ store: EventStore,
        enabled: Box<Bool> = Box(true),
        posted: Box<[String]>,
        priceCalls: Box<Int> = Box(0),
        onPost: @escaping @Sendable () -> Void = {}) -> SessionEndedNotifier
    {
        let moment = now
        return SessionEndedNotifier(
            store: store,
            isEnabled: { enabled.get },
            now: { moment },
            prices: {
                priceCalls.update { $0 += 1 }
                return PriceTable.builtIn
            },
            post: { summary in
                posted.update { $0.append(summary.sessionID) }
                onPost()
            })
    }

    func testPostsOnceThenNeverAgain() throws {
        let posted = Box<[String]>([])
        let sut = try notifier(store(sessions: 3), posted: posted)
        sut.check()
        sut.check()
        XCTAssertEqual(posted.get.sorted(), ["n0", "n1", "n2"])
    }

    func testNothingPostsWhenTheSettingIsOff() throws {
        let posted = Box<[String]>([])
        let prices = Box(0)
        let sut = try notifier(store(sessions: 2), enabled: Box(false), posted: posted, priceCalls: prices)
        sut.check()
        XCTAssertTrue(posted.get.isEmpty)
        XCTAssertEqual(prices.get, 0)
    }

    func testPricesAreNotBuiltWhenNothingIsACandidate() throws {
        let prices = Box(0)
        let sut = try notifier(store(sessions: 0), posted: Box([]), priceCalls: prices)
        sut.check()
        XCTAssertEqual(prices.get, 0)
    }

    func testSettingTurnedOffMidLoopPostsNoMore() throws {
        let enabled = Box(true)
        let posted = Box<[String]>([])
        let sut = try notifier(store(sessions: 4), enabled: enabled, posted: posted) {
            enabled.update { $0 = false }
        }
        sut.check()
        XCTAssertEqual(posted.get.count, 1)
    }

    func testNothingPostsAfterStop() throws {
        let posted = Box<[String]>([])
        let sut = try notifier(store(sessions: 2), posted: posted)
        sut.stop()
        sut.check()
        XCTAssertTrue(posted.get.isEmpty)
    }

    func testStopFromInsideAPostDoesNotBlockAndEndsTheLoop() throws {
        let posted = Box<[String]>([])
        let holder = Box<SessionEndedNotifier?>(nil)
        let sut = try notifier(store(sessions: 4), posted: posted) { holder.get?.stop() }
        holder.update { $0 = sut }
        let done = expectation(description: "check returns")
        DispatchQueue.global().async {
            sut.check()
            done.fulfill()
        }
        wait(for: [done], timeout: 5)
        XCTAssertEqual(posted.get.count, 1)
    }

    func testStartCheckStopWithAConcurrentStopNeverBlocks() throws {
        let posted = Box<[String]>([])
        let sut = try notifier(store(sessions: 2), posted: posted)
        let done = expectation(description: "both return")
        done.expectedFulfillmentCount = 2
        DispatchQueue.global().async {
            sut.check()
            done.fulfill()
        }
        DispatchQueue.global().async {
            sut.stop()
            done.fulfill()
        }
        wait(for: [done], timeout: 5)
        sut.check()
        XCTAssertLessThanOrEqual(posted.get.count, 2)
    }

    func testAStaleSessionIsMarkedButNotPosted() throws {
        // Quiet for 5 hours: history, not news.
        let posted = Box<[String]>([])
        let store = try store(sessions: 1, quietFor: 300)
        let sut = notifier(store, posted: posted)
        sut.check()
        XCTAssertTrue(posted.get.isEmpty)
        XCTAssertNotNil(try store.metaValue(SessionEnded.key("n0")))
    }

    // MARK: - Sessions already found not worth a note

    func testARejectedSessionIsNotReadAgainUntilItChanges() throws {
        // 40 actions and 20 messages: too little for a note.
        let posted = Box<[String]>([])
        let prices = Box(0)
        let store = try store(sessions: 1, messages: 20)
        let sut = notifier(store, posted: posted, priceCalls: prices)
        sut.check()
        XCTAssertTrue(posted.get.isEmpty)
        XCTAssertEqual(prices.get, 0, "prices are built only once a note is due")

        // The stored events change but the session's end and size do not: it is
        // not read again, so the verdict stands.
        try store.database.execute("UPDATE events SET kind = 'tool_call' WHERE session_id = 'n0'")
        sut.check()
        XCTAssertTrue(posted.get.isEmpty)
        XCTAssertEqual(prices.get, 0)

        // A new launch has no such memory and reads it.
        notifier(store, posted: posted).check()
        XCTAssertEqual(posted.get, ["n0"])
    }

    func testARejectedSessionIsReadAgainOnceItGrows() throws {
        let posted = Box<[String]>([])
        let store = try store(sessions: 1, messages: 20)
        let sut = notifier(store, posted: posted)
        sut.check()
        XCTAssertTrue(posted.get.isEmpty)
        // Ten more actions, still quiet for ten minutes: now long enough.
        try store.insert(events: (0 ..< 10).map { index in
            Event(
                id: "more-\(index)", ts: now.addingTimeInterval(-12 * 60 + Double(index)), agent: .codex,
                sessionId: "n0", kind: .toolCall, tool: "Bash", command: "ls", preview: "x")
        })
        sut.check()
        XCTAssertEqual(posted.get, ["n0"])
    }
}
