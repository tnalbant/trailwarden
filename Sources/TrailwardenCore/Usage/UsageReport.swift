// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import Foundation

/// The days a report covers.
public enum ReportPeriod {
    /// The first moment of a period of `days` calendar days that ends today:
    /// today and the days before it, each of them whole. Counting back
    /// `days × 24` hours instead touches one day more and cuts it in half.
    public static func start(days: Int, now: Date, calendar: Calendar = .current) -> Date {
        let today = calendar.startOfDay(for: now)
        return calendar.date(byAdding: .day, value: -(max(1, days) - 1), to: today) ?? today
    }
}

/// Where the tokens of a period went: per agent, day, model and project, all from
/// one reading of the index, so the parts of a page always add up to each other.
public struct UsageReport: Sendable, Equatable {
    public struct ProjectUsage: Sendable, Equatable {
        public let folder: String
        public let models: [ModelUsage]
    }

    /// The first and the last day of the period, as starts of day. For "all time"
    /// the first is the oldest day with tokens, and a week ago at the latest: a
    /// chart of a single day is one bar as wide as the page.
    public let firstDay: Date
    public let lastDay: Date
    public private(set) var byAgent: [Agent: TokenTotals] = [:]
    /// Days and agents with tokens, oldest day first.
    public private(set) var daily: [DailyAgentTokens] = []
    /// Most processed first. Events that name no model are left out.
    public private(set) var byModel: [ModelUsage] = []
    /// Events that name no folder are left out.
    public private(set) var byProject: [ProjectUsage] = []

    /// Every token the agents processed.
    public var total: Int {
        byAgent.values.reduce(0) { $0.saturatingAdd($1.processed) }
    }

    /// Days on which any agent used a token.
    public var activeDays: Int {
        Set(daily.map(\.day)).count
    }

    /// The calendar days from the first to the last, both included.
    public func dayCount(calendar: Calendar = .current) -> Int {
        max(1, (calendar.dateComponents([.day], from: firstDay, to: lastDay).day ?? 0) + 1)
    }

    /// The days a chart of the period names below its bars, oldest first: every
    /// day of a week, else about seven, spread evenly over the period. The last
    /// one stays clear of the edge, where its label would be cut.
    public func axisDays(calendar: Calendar = .current) -> [Date] {
        let count = dayCount(calendar: calendar)
        let step = max(1, Int((Double(count) / 8).rounded(.up)))
        return stride(from: count - 1 - step / 2, through: 0, by: -step)
            .compactMap { calendar.date(byAdding: .day, value: $0, to: firstDay) }
            .reversed()
    }

    /// Agents with any tokens or context, the busiest first.
    public var agents: [Agent] {
        Agent.allCases
            .filter { (byAgent[$0]?.processed ?? 0) > 0 || (byAgent[$0]?.peakContext ?? 0) > 0 }
            .enumerated()
            .sorted { lhs, rhs in
                let left = byAgent[lhs.element]?.processed ?? 0
                let right = byAgent[rhs.element]?.processed ?? 0
                return left == right ? lhs.offset < rhs.offset : left > right
            }
            .map(\.element)
    }

    /// A period in which nothing was used.
    public static func empty(at now: Date) -> UsageReport {
        UsageReport(events: [], since: nil, until: now)
    }

    public static func build(
        from store: EventStore,
        days: Int,
        allTime: Bool = false,
        now: Date = Date(),
        calendar: Calendar = .current) throws -> UsageReport
    {
        let since = allTime
            ? Date(timeIntervalSince1970: 0)
            : ReportPeriod.start(days: days, now: now, calendar: calendar)
        return try UsageReport(
            events: store.tokenEvents(matching: EventQuery(since: since, until: now)),
            projects: ProjectFolders(store: store),
            since: allTime ? nil : since,
            until: now,
            calendar: calendar)
    }

    /// The same report from token events already loaded; `since` is `nil` for all time.
    init(
        events: [Event],
        projects: ProjectFolders = ProjectFolders(),
        since: Date?,
        until: Date,
        calendar: Calendar = .current)
    {
        struct DayAgent: Hashable {
            let day: Date
            let agent: Agent
        }
        var byDay: [DayAgent: Int] = [:]
        var projectEvents: [String: [Event]] = [:]
        for event in events {
            if let project = projects.project(session: event.sessionId, cwd: event.cwd) {
                projectEvents[project, default: []].append(event)
            }
            guard let totals = EventStore.totals(of: event) else { continue }
            byAgent[event.agent, default: TokenTotals()].add(totals)
            if totals.processed > 0 {
                let key = DayAgent(day: calendar.startOfDay(for: event.ts), agent: event.agent)
                byDay[key] = byDay[key, default: 0].saturatingAdd(totals.processed)
            }
        }
        daily = byDay
            .map { DailyAgentTokens(day: $0.key.day, agent: $0.key.agent, tokens: $0.value) }
            .sorted { ($0.day, $0.agent.rawValue) < ($1.day, $1.agent.rawValue) }
        byModel = EventStore.modelUsage(of: events)
        byProject = projectEvents
            .map { ProjectUsage(folder: $0.key, models: EventStore.modelUsage(of: $0.value)) }
            .filter { !$0.models.isEmpty }
            .sorted { $0.folder < $1.folder }
        lastDay = calendar.startOfDay(for: until)
        let week = ReportPeriod.start(days: 7, now: until, calendar: calendar)
        firstDay = since.map { calendar.startOfDay(for: $0) } ?? min(daily.first?.day ?? week, week)
    }
}

public extension PriceTable {
    /// What each project's tokens would have cost, most expensive first. Projects
    /// that come to nothing (free models, or none with a price) are left out.
    func costByProject(_ usage: [UsageReport.ProjectUsage]) -> [(folder: String, dollars: Double)] {
        usage
            .map { (folder: $0.folder, dollars: estimate($0.models).dollars) }
            .filter { $0.dollars > 0 }
            .sorted { $0.dollars == $1.dollars ? $0.folder < $1.folder : $0.dollars > $1.dollars }
    }
}
