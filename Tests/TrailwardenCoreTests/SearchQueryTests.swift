// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

@testable import TrailwardenCore
import XCTest

final class SearchQueryTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func parse(_ input: String) -> SearchQuery {
        SearchQuery.parse(input, now: now, calendar: calendar)
    }

    func testParsesKeys() {
        let query = parse("agent:codex project:api rule:R4 since:7d retry loop")
        XCTAssertEqual(query.agents, [.codex])
        XCTAssertEqual(query.projects, ["api"])
        XCTAssertEqual(query.ruleIDs, ["R4"])
        XCTAssertEqual(query.since, now.addingTimeInterval(-7 * 86400))
        XCTAssertEqual(query.text, ["retry", "loop"])
    }

    func testProjectTildeIsTheHomeFolder() {
        let home = URL(fileURLWithPath: "/Users/demo")
        XCTAssertEqual(
            SearchQuery.parse("project:~/dev/api", now: now, calendar: calendar, home: home).projects,
            ["/Users/demo/dev/api"])
        XCTAssertEqual(
            SearchQuery.parse("project:~", now: now, calendar: calendar, home: home).projects,
            ["/Users/demo"])
        XCTAssertEqual(
            SearchQuery.parse("project:~other", now: now, calendar: calendar, home: home).projects,
            ["~other"],
            "another user's home is left as typed")
        XCTAssertEqual(
            SearchQuery.parse("project:api", now: now, calendar: calendar, home: home).projects,
            ["api"])
    }

    func testQuotedPhraseIsOneTerm() {
        XCTAssertEqual(parse("\"retry loop\" never").text, ["retry loop", "never"])
        XCTAssertEqual(parse("\"unbalanced phrase").text, ["unbalanced phrase"])
    }

    func testUnknownKeyIsText() {
        XCTAssertEqual(parse("foo:bar").text, ["foo:bar"])
        XCTAssertEqual(parse("agent:unknown").text, ["agent:unknown"])
        XCTAssertTrue(parse("agent:unknown").agents.isEmpty)
    }

    func testBadSinceIsText() {
        let query = parse("since:abc")
        XCTAssertEqual(query.text, ["since:abc"])
        XCTAssertNil(query.since)
    }

    func testAgentNamesAreCaseInsensitive() {
        XCTAssertEqual(
            parse("agent:Claude-Code agent:\"gemini cli\" agent:CODEX").agents,
            [.claudeCode, .gemini, .codex])
    }

    func testSinceForms() {
        XCTAssertEqual(parse("since:3h").since, now.addingTimeInterval(-3 * 3600))
        XCTAssertEqual(parse("since:2w").since, now.addingTimeInterval(-14 * 86400))
        let today = calendar.startOfDay(for: now)
        XCTAssertEqual(parse("since:today").since, today)
        XCTAssertEqual(parse("since:yesterday").since, today.addingTimeInterval(-86400))
        XCTAssertEqual(
            parse("since:2026-01-05").since,
            calendar.date(from: DateComponents(year: 2026, month: 1, day: 5)))
        XCTAssertEqual(parse("since:2026-13-45").text, ["since:2026-13-45"])
    }

    func testEventQueryCarriesTheFilters() {
        let query = parse("agent:codex rule:r4 project:api retry").eventQuery(limit: 20)
        XCTAssertEqual(query.agents, [.codex])
        XCTAssertEqual(query.ruleIDs, ["R4"])
        XCTAssertEqual(query.projectFilters, ["api"])
        XCTAssertEqual(query.limit, 20)
        XCTAssertEqual(query.ftsPhrase, "\"retry\"*")
    }

    func testPhraseIsOneQuotedFTSTermAndInnerQuotesAreDoubled() {
        let query = SearchQuery(text: ["retry loop", "say \"hi\""]).eventQuery(limit: 1)
        XCTAssertEqual(query.ftsPhrase, "\"retry loop\"* \"say \"\"hi\"\"\"*")
    }
}
