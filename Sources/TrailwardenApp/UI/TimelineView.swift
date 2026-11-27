// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import SwiftUI
import TrailwardenCore

/// A checkbox the panel actually draws: the stock checkbox renders as a blank
/// grey square on this palette and is easy to read as disabled.
private struct FilterChip: View {
    let title: String
    @Binding var isOn: Bool

    var body: some View {
        Button {
            isOn.toggle()
        } label: {
            HStack(spacing: 4) {
                Image(systemName: isOn ? "checkmark.square.fill" : "square")
                    .font(.system(size: 11))
                    .foregroundStyle(isOn ? Tokens.Palette.accentText : Tokens.Palette.secondary)
                Text(title)
                    .font(Tokens.Typography.font(.callout, weight: isOn ? .medium : .regular))
                    .foregroundStyle(Tokens.Palette.ink)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }
        }
        .buttonStyle(.plain)
        .accessibilityValue(isOn ? L(.selected) : "")
    }
}

/// Sidebar (project → session) plus the paged event stream.
struct TimelineView: View {
    @AppStorage(LocalizationStore.defaultsKey) private var language = AppLanguage.system.rawValue
    @AppStorage(TechnicalDetails.storageKey) private var technical = false
    @ObservedObject var model: TimelineModel
    var onAllow: ((RiskHit, Event) -> Void)?
    var liveSessionIDs: Set<String> = []
    @FocusState private var focusedPane: Pane?

    private enum Pane: Hashable {
        case list, detail
    }

    private var selectionBinding: Binding<TimelineSelection?> {
        Binding(
            get: { model.selection },
            set: {
                if let value = $0 {
                    model.selection = value
                }
            })
    }

    var body: some View {
        // NavigationSplitView brought its own toolbar and safe-area handling, and
        // inside this window it kept drawing over the top of the content: first the
        // selection header, then — once the header moved out — the filter row.
        // HSplitView lays the three columns out and nothing else, so the window's
        // own row keeps the space it reserves.
        HSplitView {
            sidebar
                .frame(
                    minWidth: Tokens.Metrics.sidebarMinWidth,
                    idealWidth: Tokens.Metrics.scaled(240),
                    maxWidth: Tokens.Metrics.scaled(300))
            stream
                .frame(minWidth: Tokens.Metrics.streamMinWidth, idealWidth: Tokens.Metrics.scaled(620))
            Group {
                if let event = model.selectedEvent {
                    EventDetailView(
                        event: event,
                        onAllow: onAllow,
                        databaseURL: model.databaseURL,
                        sourceDeleted: model.sessions.first { $0.id == event.sessionId }?
                            .sourceDeleted ?? false,
                        onOpen: { other in
                            model.selection = .session(other.sessionId)
                            model.selectedEventID = other.id
                        })
                } else {
                    detailPlaceholder
                }
            }
            .frame(
                minWidth: Tokens.Metrics.detailMinWidth,
                idealWidth: Tokens.Metrics.scaled(460),
                maxWidth: Tokens.Metrics.scaled(720))
            .focusable()
            .focused($focusedPane, equals: .detail)
            .onKeyPress(.escape) {
                focusedPane = .list
                return .handled
            }
        }
        .background(Tokens.Palette.paper)
    }

    // MARK: - Sidebar

    private var sidebar: some View {
        List(selection: selectionBinding) {
            Section(L(.scope)) {
                Label(L(.allSessions), systemImage: "tray.full")
                    .tag(TimelineSelection.all)
            }

            Section(L(.projects)) {
                ForEach(model.projects) { project in
                    DisclosureGroup {
                        ForEach(model.sessionGroups(inProject: project.cwd), id: \.0) { age, sessions in
                            ageHeader(age)
                            ForEach(sessions) { session in
                                sessionLabel(session, age: age)
                                    .tag(TimelineSelection.session(session.id))
                            }
                        }
                        if model.sessions(inProject: project.cwd).isEmpty {
                            Text(L(.noSessionSelected))
                                .font(Tokens.Typography.font(.callout))
                                .foregroundStyle(Tokens.Palette.secondary)
                        }
                    } label: {
                        projectLabel(project)
                            .tag(TimelineSelection.project(project.cwd))
                    }
                }
            }
        }
        .listStyle(.sidebar)
        .scrollContentBackground(.hidden)
        .background(Tokens.Palette.paper)
    }

    private func projectLabel(_ project: ProjectSummary) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "folder")
                .font(.system(size: 10))
                .foregroundStyle(Tokens.Palette.secondary)
            VStack(alignment: .leading, spacing: 1) {
                Text(ProjectName.short(project.cwd))
                    .font(Tokens.Typography.font(.body, weight: .medium))
                    .lineLimit(1)
                Text(Lf(
                    .projectMeta,
                    [Lf(.countSessions, [project.sessionCount]), Lf(.eventCount, [project.eventCount])]))
                    .font(Tokens.Typography.font(.caption))
                    .foregroundStyle(Tokens.Palette.secondary)
            }
        }
    }

    private func sessionLabel(_ session: SessionSummary, age: SessionAge) -> some View {
        let title = session.title ?? L(.untitledSession)
        let detail = sessionDetail(session, age: age)
        let isLive = liveSessionIDs.contains(session.id)
        var spoken = [title, detail]
        if session.criticalCount > 0 {
            spoken.append(session.criticalCount == 1
                ? L(.sessionCriticalOne) : Lf(.sessionCritical, [session.criticalCount]))
        }
        if isLive {
            spoken.append(L(.liveTooltip))
        }
        if session.sourceDeleted {
            spoken.append(L(.sourceDeleted))
        }
        if let key = session.mode?.badgeKey {
            spoken.append(Lf(.modeAccessibility, [L(key)]))
        }
        let accessibilityText = spoken.joined(separator: ", ")
        return HStack(spacing: 6) {
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(Tokens.Typography.font(.callout))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Text(detail)
                    .font(Tokens.Typography.font(.caption))
                    .foregroundStyle(Tokens.Palette.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                if session.sourceDeleted {
                    Text(L(.sourceDeleted))
                        .font(Tokens.Typography.font(.caption))
                        .foregroundStyle(Tokens.Palette.accentText)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }
            Spacer(minLength: 2)
            if isLive {
                Circle()
                    .fill(Tokens.Palette.accent)
                    .frame(width: 5, height: 5)
                    .help(L(.liveTooltip))
            }
            if let key = session.mode?.badgeKey {
                SessionModeBadge(text: L(key), isLoud: session.mode == .unattended)
            }
            if session.criticalCount > 0 {
                Text("\(session.criticalCount)")
                    .font(Tokens.Typography.font(.caption, weight: .medium))
                    .foregroundStyle(Tokens.Palette.accentText)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityText)
    }

    /// Agent, branch and duration; the short id joins them only with technical details.
    private func sessionDetail(_ session: SessionSummary, age: SessionAge) -> String {
        var parts = [session.agent.displayName]
        if age == .thisWeek || age == .older {
            parts.append(EventFormatting.day(session.endedAt))
        }
        if let branch = session.gitBranch, !branch.isEmpty {
            parts.append(branch)
        }
        if let duration = EventFormatting.duration(from: session.startedAt, to: session.endedAt) {
            parts.append(duration)
        }
        if technical {
            parts.append(Sessions.shortID(session.id))
        }
        return parts.joined(separator: " · ")
    }

    private func ageTitle(_ age: SessionAge) -> String {
        switch age {
        case .today: L(.groupToday)
        case .yesterday: L(.groupYesterday)
        case .thisWeek: L(.groupThisWeek)
        case .older: L(.groupOlder)
        }
    }

    private func ageHeader(_ age: SessionAge) -> some View {
        Text(ageTitle(age))
            .font(Tokens.Typography.font(.caption, weight: .medium))
            .foregroundStyle(Tokens.Palette.secondary)
            .accessibilityAddTraits(.isHeader)
    }

    // MARK: - Stream

    private var stream: some View {
        VStack(alignment: .leading, spacing: 0) {
            // No header of its own: the split view's toolbar sits right here and
            // painted over it. The selection title lives in the window's top row.
            filters
            Hairline()
            list
            Hairline()
            footer
        }
        .background(Tokens.Palette.paper)
        .foregroundStyle(Tokens.Palette.ink)
        .tint(Tokens.Palette.accentText)
    }

    private var filters: some View {
        // The search field moved to the window row, where there was empty space and
        // room to breathe; four controls fit in this column at its minimum width.
        // At larger text sizes the four controls outgrow the column's minimum
        // width and clipped both edges, so they fall back to two rows.
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
                rangePicker
                agentPicker
                toggles
                Spacer(minLength: 0)
            }
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 10) {
                    rangePicker
                    agentPicker
                    Spacer(minLength: 0)
                }
                toggles
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
    }

    private var rangePicker: some View {
        Picker(L(.rangePickerLabel), selection: $model.window) {
            ForEach(TimelineWindow.allCases) { window in
                Text(window.shortLabel).tag(window)
            }
        }
        .labelsHidden()
        .fixedSize()
    }

    private var agentPicker: some View {
        Picker(L(.agentPickerLabel), selection: $model.agentFilter) {
            Text(L(.allAgents)).tag(Agent?.none)
            ForEach(Agent.allCases, id: \.self) { agent in
                Text(EventFormatting.agentLabel(agent)).tag(Agent?.some(agent))
            }
        }
        .labelsHidden()
        .fixedSize()
    }

    private var toggles: some View {
        HStack(spacing: 10) {
            FilterChip(title: L(.onlyFindings), isOn: $model.findingsOnly)
            FilterChip(title: L(.rawStream), isOn: $model.showRawEvents)
                .help(L(.showCountersHint))
        }
    }

    private var list: some View {
        ScrollViewReader { proxy in
            listContent
                .focusable()
                .focusEffectDisabled()
                .focused($focusedPane, equals: .list)
                .onKeyPress(.upArrow) { moveSelection(-1, proxy: proxy) }
                .onKeyPress(.downArrow) { moveSelection(1, proxy: proxy) }
                .onKeyPress(.return) {
                    guard model.selectedEvent != nil else { return .ignored }
                    focusedPane = .detail
                    return .handled
                }
                .onCopyCommand { copySelection() }
                .onChange(of: model.scrollTarget, initial: true) { _, target in
                    guard let target else { return }
                    withAnimation { proxy.scrollTo(target, anchor: .center) }
                    model.consumeScrollTarget()
                }
        }
    }

    /// Moves the selection one row (↓ with nothing selected picks the first row),
    /// loading the next page when moving down from the last row, and keeps
    /// the new row on screen.
    private func moveSelection(_ delta: Int, proxy: ScrollViewProxy) -> KeyPress.Result {
        if model.showsTurns {
            // Steps through what is visible: prompts, open actions, replies.
            guard let id = Turns.step(visibleTurnRows, from: model.selectedEventID, by: delta) else {
                return .ignored
            }
            model.selectedEventID = id
            proxy.scrollTo(id)
            return .handled
        }
        guard !model.events.isEmpty else { return .ignored }
        var events = model.events
        let current = events.firstIndex { $0.id == model.selectedEventID }
        if delta > 0, let current, current == events.count - 1 {
            model.loadMore()
            events = model.events
        }
        let start = current ?? (delta > 0 ? -1 : events.count)
        let next = min(max(start + delta, 0), events.count - 1)
        let id = events[next].id
        model.selectedEventID = id
        proxy.scrollTo(id)
        return .handled
    }

    /// ⌘C on the list copies what the detail pane would: the command, else the preview.
    private func copySelection() -> [NSItemProvider] {
        guard let event = model.selectedEvent,
              let text = event.command ?? event.preview, !text.isEmpty
        else { return [] }
        return [NSItemProvider(object: text as NSString)]
    }

    private var listContent: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                if model.showsTurns {
                    turnRows
                }
                ForEach(model.showsTurns ? [] : model.events) { event in
                    EventRowView(event: event, selected: model.selectedEventID == event.id)
                        .id(event.id)
                        .onTapGesture {
                            model.selectedEventID = event.id
                            focusedPane = .list
                        }
                        .accessibilityAddTraits(
                            model.selectedEventID == event.id ? [.isButton, .isSelected] : .isButton)
                        .onAppear {
                            if event.id == model.events.last?.id {
                                model.loadMore()
                            }
                        }
                    Hairline()
                }
                if model.events.isEmpty {
                    emptyState
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // The content column otherwise paints the window's default white over the
        // paper background, which is what made the list look like a different
        // surface than the detail beside it.
        .background(Tokens.Palette.paper)
    }

    @ViewBuilder private var turnRows: some View {
        if model.turnsAreCapped {
            HStack {
                Text(Lf(.turnsCapped, [model.events.count, model.total]))
                    .font(Tokens.Typography.font(.callout))
                    .foregroundStyle(Tokens.Palette.secondary)
                Spacer()
                Button(L(.turnsLoadEarlier)) { model.loadEarlierTurns() }
                    .buttonStyle(.plain)
                    .font(Tokens.Typography.font(.callout, weight: .medium))
                    .foregroundStyle(Tokens.Palette.accentText)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            Hairline()
        }
        ForEach(visibleTurnRows) { row in
            TurnRowView(
                row: row,
                expanded: expanded(row),
                selectedID: model.selectedEventID,
                onToggle: { toggle($0) },
                onSelect: { event in
                    model.selectedEventID = event.id
                    focusedPane = .list
                })
                .id(row.id)
            Hairline()
        }
    }

    private var visibleTurnRows: [TurnRow] {
        Turns.rows(model.turns, expanded: model.expandedTurns)
    }

    private func expanded(_ row: TurnRow) -> Bool {
        if case let .actions(turn) = row {
            return model.expandedTurns.contains(turn.id)
        }
        return false
    }

    private func toggle(_ turnID: String) {
        if model.expandedTurns.contains(turnID) {
            model.expandedTurns.remove(turnID)
        } else {
            model.expandedTurns.insert(turnID)
        }
    }

    private var detailPlaceholder: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(L(.pickEvent))
                .font(Tokens.Typography.font(.subtitle))
            Text(L(.pickEventHint))
                .font(Tokens.Typography.font(.body))
                .foregroundStyle(Tokens.Palette.secondary)
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Tokens.Palette.paper)
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L(.noEventsInRange))
                .font(Tokens.Typography.font(.subtitle))
            Text(L(.noEventsHint))
                .font(Tokens.Typography.font(.body))
                .foregroundStyle(Tokens.Palette.secondary)
            // A filter combination that matches nothing should not be a dead end.
            // Findings-only plus one session is the easy way to get here.
            Button(L(.clearFilters)) {
                model.findingsOnly = false
                model.agentFilter = nil
                model.search = ""
                model.selection = .all
                model.window = .month
            }
            .buttonStyle(.plain)
            .font(Tokens.Typography.font(.body, weight: .medium))
            .foregroundStyle(Tokens.Palette.accentText)
            .padding(.top, 2)
        }
        .padding(24)
    }

    private var footer: some View {
        HStack {
            if let error = model.errorMessage {
                Text(error)
                    .font(Tokens.Typography.font(.callout))
                    .foregroundStyle(Tokens.Palette.accentText)
                    .lineLimit(1)
            } else {
                Text(model.events.isEmpty
                    ? L(.eventsNone)
                    : Lf(.eventsRatio, [model.events.count, Lf(.eventCount, [model.total])]))
                    .font(Tokens.Typography.font(.codeSmall))
                    .foregroundStyle(Tokens.Palette.secondary)
            }
            Spacer()
            if model.events.count < model.total {
                Button(L(.loadMore)) { model.loadMore() }
                    .buttonStyle(.plain)
                    .font(Tokens.Typography.font(.callout, weight: .medium))
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }
}
