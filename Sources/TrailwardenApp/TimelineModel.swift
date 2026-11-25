// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import Foundation
import TrailwardenCore

/// What the sidebar has selected.
enum TimelineSelection: Hashable {
    case all
    case project(String)
    case session(String)
}

/// Preset time windows in the filter bar.
enum TimelineWindow: String, CaseIterable, Identifiable {
    case day
    case week
    case month
    case everything

    var id: String {
        rawValue
    }

    var label: String {
        let localizer = LocalizationStore.current
        switch self {
        case .day: return localizer.text(.today)
        case .week: return localizer.text(.last7Days)
        case .month: return localizer.text(.last30Days)
        case .everything: return localizer.text(.allTime)
        }
    }

    /// A popup button label that fits beside four other controls.
    var shortLabel: String {
        let localizer = LocalizationStore.current
        switch self {
        case .day: return localizer.text(.rangeDay)
        case .week: return localizer.text(.rangeWeek)
        case .month: return localizer.text(.rangeMonth)
        case .everything: return localizer.text(.rangeAll)
        }
    }

    var since: Date? {
        switch self {
        case .day: Calendar.current.startOfDay(for: Date())
        case .week: Date().addingTimeInterval(-7 * 86400)
        case .month: Date().addingTimeInterval(-30 * 86400)
        case .everything: nil
        }
    }
}

/// How a selected session reads: as turns (prompt, actions, reply) or as the
/// flat event stream with counters, which is the "Raw stream" chip.
enum TimelineViewMode {
    case turns
    case raw
}

/// Paged event list behind the timeline. Every query runs on the main actor
/// against one connection; a page is 200 rows, which keeps the first paint fast
/// on the 24k-event index this machine produces.
@MainActor
final class TimelineModel: ObservableObject {
    static let pageSize = 200
    /// A session read as turns loads this many of its newest events at a time.
    static let turnsPageSize = 3000

    @Published var selection: TimelineSelection = .all {
        didSet {
            if selection != oldValue {
                expandedTurns = []
                turnsLimit = Self.turnsPageSize
                pendingReveal = nil
                sessionHasNoPrompts = false
            }
            reload()
        }
    }

    @Published var window: TimelineWindow = .month {
        didSet { reload() }
    }

    @Published var agentFilter: Agent? {
        didSet { reload() }
    }

    @Published var findingsOnly = false {
        didSet { reload() }
    }

    /// Token counters and session markers are hidden unless asked for.
    @Published var showRawEvents = false {
        didSet { reload() }
    }

    /// Turns are the default way to read one session; the raw chip switches to
    /// the flat stream.
    var viewMode: TimelineViewMode {
        showRawEvents ? .raw : .turns
    }

    /// Turns apply to a single session only; "All" and project scopes keep the
    /// digest-style stream. A findings-only filter leaves no prompts to group by,
    /// and neither does a session indexed before roles existed.
    var showsTurns: Bool {
        if case .session = selection {
            return viewMode == .turns && !findingsOnly && !sessionHasNoPrompts
        }
        return false
    }

    /// Set when the selected session's events carry no prompt (0.3 rows whose
    /// transcripts are gone): it reads as the flat stream, not one empty turn.
    @Published private(set) var sessionHasNoPrompts = false

    /// The loaded session as turns, oldest first. Empty unless `showsTurns`.
    @Published private(set) var turns: [Turn] = []

    /// Turns whose actions are open. Kept here because the list is lazy and
    /// forgets view state of rows that scroll away.
    @Published var expandedTurns: Set<String> = []

    @Published var search = "" {
        didSet {
            guard search != oldValue else { return }
            scheduleSearch()
        }
    }

    @Published var selectedEventID: String?
    @Published private(set) var events: [Event] = []
    @Published private(set) var total = 0
    @Published private(set) var projects: [ProjectSummary] = []
    @Published private(set) var sessions: [SessionSummary] = []
    @Published private(set) var isLoading = false
    @Published var errorMessage: String?

    private var store: EventStore?
    private var searchTask: Task<Void, Never>?
    private var revealTask: Task<Void, Never>?
    private var turnsTask: Task<Void, Never>?
    private var turnsLoading = false
    /// A deep-link target waiting for the turns load that will contain it.
    private var pendingReveal: String?
    private var turnsLimit = TimelineModel.turnsPageSize

    /// Set once a revealed event is in the loaded page; the list scrolls to it.
    @Published private(set) var scrollTarget: String?

    let databaseURL: URL

    init(databaseURL: URL) {
        self.databaseURL = databaseURL
        do {
            store = try EventStore(url: databaseURL)
        } catch {
            errorMessage = TechnicalDetails.errorText(error)
        }
        #if DEBUG
            if ProcessInfo.processInfo.environment["TRAILWARDEN_SELECT_FINDING"] == "1" {
                findingsOnly = true
            }
        #endif
        reload()
    }

    // MARK: - Loading

    func reload() {
        guard let store else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            projects = try store.projects()
            sessions = try store.sessions()
            if showsTurns {
                reloadTurns()
                return
            }
            turnsTask?.cancel()
            turns = []
            total = try store.eventCount(matching: makeQuery(offset: 0, paged: false))
            events = try store.events(matching: makeQuery(offset: 0))
            keepSelection()
            errorMessage = nil
        } catch {
            errorMessage = TechnicalDetails.errorText(error)
        }
    }

    /// Opens on something rather than an empty panel; a selection the user made
    /// and that is still in the page survives a reload.
    private func keepSelection() {
        if selectedEventID == nil || !events.contains(where: { $0.id == selectedEventID }) {
            selectedEventID = events.first?.id
            #if DEBUG
                // Screenshots open on a finding, so the inspector shows a rule.
                if ProcessInfo.processInfo.environment["TRAILWARDEN_SELECT_FINDING"] == "1",
                   let finding = events.first(where: { !$0.activeRisk.isEmpty })
                {
                    selectedEventID = finding.id
                }
            #endif
        }
    }

    /// Reads the newest `turnsLimit` events of the session on a background
    /// task and builds the turns there; a newer reload makes this one stale.
    private func reloadTurns() {
        turnsTask?.cancel()
        let query = makeQuery(offset: 0, paged: false)
        let limited: EventQuery = {
            var copy = query
            copy.limit = turnsLimit
            return copy
        }()
        let url = databaseURL
        turnsLoading = true
        turnsTask = Task { [weak self] in
            let result = await Task.detached(priority: .userInitiated) {
                TimelineModel.loadTurns(url: url, query: query, limited: limited)
            }.value
            guard let self, !Task.isCancelled else { return }
            turnsLoading = false
            switch result {
            case let .success(value):
                guard Turns.hasPrompts(value.1) else {
                    showFlatStream()
                    return
                }
                total = value.0
                events = value.1
                turns = value.2
            case let .failure(error):
                pendingReveal = nil
                errorMessage = TechnicalDetails.errorText(error)
                return
            }
            keepSelection()
            errorMessage = nil
            applyPendingReveal()
        }
    }

    /// A session without prompts switches to the flat stream; a deep link
    /// waiting for its turns is handed to the flat reveal.
    private func showFlatStream() {
        let waiting = pendingReveal
        pendingReveal = nil
        sessionHasNoPrompts = true
        turns = []
        reload()
        if let waiting {
            reveal(waiting)
        }
    }

    /// Selects and scrolls to the awaited event once its turn is loaded. An
    /// event older than the loaded range asks for another batch first, unless
    /// the turns query cannot contain it (an excluded kind, another session).
    private func applyPendingReveal() {
        guard let id = pendingReveal, showsTurns, !turnsLoading else { return }
        if let place = Turns.location(of: id, in: turns) {
            pendingReveal = nil
            if place.isAction {
                expandedTurns.insert(place.turn)
            }
            selectedEventID = id
            scrollTarget = id
        } else if events.count < total, turnsQueryCouldInclude(id) {
            turnsLimit += Self.turnsPageSize
            reload()
        } else {
            pendingReveal = nil
        }
    }

    private func turnsQueryCouldInclude(_ eventID: String) -> Bool {
        guard let event = try? store?.event(id: eventID) else { return false }
        return makeQuery(offset: 0, paged: false).couldInclude(event)
    }

    private nonisolated static func loadTurns(
        url: URL, query: EventQuery, limited: EventQuery) -> Result<(Int, [Event], [Turn]), Error>
    {
        Result {
            let store = try EventStore(url: url)
            let count = try store.eventCount(matching: query)
            let loaded = try store.events(matching: limited)
            return (count, loaded, Turns.build(loaded.reversed()))
        }
    }

    /// Reads another batch of older events into the turn list.
    func loadEarlierTurns() {
        turnsLimit += Self.turnsPageSize
        reload()
    }

    /// True when the turn list holds only the newest part of the session.
    var turnsAreCapped: Bool {
        showsTurns && events.count < total
    }

    func loadMore() {
        guard let store, events.count < total, !isLoading, !showsTurns else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            let more = try store.events(matching: makeQuery(offset: events.count))
            events.append(contentsOf: more)
        } catch {
            errorMessage = TechnicalDetails.errorText(error)
        }
    }

    /// Selects an event from a deep link, loading further pages until it is in
    /// the list (at most 20 pages). A page per main-actor turn keeps the UI live.
    func reveal(_ eventID: String) {
        revealTask?.cancel()
        // A debounced search reload would reset the page and drop the selection.
        searchTask?.cancel()
        scrollTarget = nil
        if showsTurns {
            // The session's events may still be on their way; the load that
            // lands them finishes the reveal.
            pendingReveal = eventID
            applyPendingReveal()
            return
        }
        pendingReveal = nil
        revealTask = Task { [weak self] in
            for _ in 0 ..< 20 {
                guard let self, !Task.isCancelled else { return }
                if events.contains(where: { $0.id == eventID }) {
                    break
                }
                guard events.count < total else {
                    return
                }
                loadMore()
                await Task.yield()
            }
            guard let self, !Task.isCancelled,
                  events.contains(where: { $0.id == eventID }) else { return }
            selectedEventID = eventID
            scrollTarget = eventID
        }
    }

    /// Called once the list has scrolled, so a later remount does not scroll again.
    func consumeScrollTarget() {
        scrollTarget = nil
    }

    func sessions(inProject cwd: String) -> [SessionSummary] {
        sessions
            .filter { $0.cwd == cwd }
            .sorted { $0.startedAt > $1.startedAt }
    }

    /// A project's sessions in Today / Yesterday / This week / Older buckets.
    func sessionGroups(inProject cwd: String) -> [(SessionAge, [SessionSummary])] {
        SessionGrouping.group(sessions.filter { $0.cwd == cwd }, now: Date(), calendar: .current)
    }

    var selectedEvent: Event? {
        guard let selectedEventID else { return nil }
        return events.first { $0.id == selectedEventID }
    }

    var filteredSessions: [SessionSummary] {
        switch selection {
        case let .session(id): sessions.filter { $0.id == id }
        case let .project(cwd): sessions(inProject: cwd)
        case .all: []
        }
    }

    /// What the reader is looking at, in words: "All sessions", a folder name, or
    /// the session's title — never a bare id floating in the row.
    var selectionLabel: String {
        switch selection {
        case .all: LocalizationStore.current.text(.allSessions)
        case let .project(cwd): ProjectName.short(cwd)
        case let .session(id):
            if let session = sessions.first(where: { $0.id == id }) {
                session.title ?? LocalizationStore.current.text(.untitledSession)
            } else {
                Sessions.shortID(id)
            }
        }
    }

    var selectionIcon: String {
        switch selection {
        case .all: "tray.full"
        case .project: "folder"
        case .session: "clock.arrow.circlepath"
        }
    }

    var selectionTitle: String {
        switch selection {
        case .all: LocalizationStore.current.text(.allSessions)
        case let .project(cwd): ProjectName.short(cwd)
        case let .session(id): Sessions.shortID(id)
        }
    }

    // MARK: - Query

    private func makeQuery(offset: Int, paged: Bool = true) -> EventQuery {
        var query = EventQuery()
        query.since = window.since
        if let agentFilter {
            query.agents = [agentFilter]
        }
        if findingsOnly {
            query.onlyFindings = true
        }
        if !showRawEvents {
            query.excludedKinds = [.tokenUsage, .sessionStart]
        }
        // The box takes the palette's syntax: agent: project: rule: since: and
        // quoted phrases. A filter typed here wins over the picker beside it.
        let trimmed = search.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            let parsed = SearchQuery.parse(trimmed, now: Date(), calendar: .current)
            let typed = parsed.eventQuery(limit: Self.pageSize)
            query.searchTerms = typed.searchTerms
            query.projectFilters = typed.projectFilters
            query.ruleIDs = typed.ruleIDs
            if let since = typed.since {
                query.since = since
            }
            if let agents = typed.agents {
                query.agents = agents
            }
        }
        switch selection {
        case .all: break
        case let .project(cwd): query.projects = [cwd]
        case let .session(id): query.sessionIDs = [id]
        }
        if paged {
            query.limit = Self.pageSize
            query.offset = offset
        }
        return query
    }

    private func scheduleSearch() {
        searchTask?.cancel()
        // Searching is a question about everything, but the field sits next to a
        // project or session someone picked earlier. Left alone, the query runs
        // inside that selection and answers "nothing found" — which reads as a
        // broken search rather than a narrow filter.
        if !search.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            if case .all = selection {} else {
                selection = .all
            }
        }
        searchTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            self?.reload()
        }
    }
}
