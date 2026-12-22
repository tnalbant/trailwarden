// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import AppKit
import SwiftUI
import TrailwardenCore

/// The right column: what exactly happened, why it was flagged, and the text the
/// agent actually ran.
///
/// Commands wrap. They used to scroll sideways to stay on one line, which meant a
/// long command could only be read one screen-width at a time while the column
/// below it sat empty.
struct EventDetailView: View {
    @AppStorage(LocalizationStore.defaultsKey) private var language = AppLanguage.system.rawValue
    @AppStorage(TechnicalDetails.storageKey) private var technical = false
    let event: Event
    var onAllow: ((RiskHit, Event) -> Void)?
    /// Where to look up other agents' work on the same file.
    var databaseURL: URL?
    /// The agent deleted this session's file; there is nothing to resume.
    var sourceDeleted = false
    var onOpen: ((Event) -> Void)?
    @State private var copiedResume = false

    @State private var copiedField: String?

    private var resumeCommand: String? {
        ResumeCommand.command(agent: event.agent, sessionId: event.sessionId, cwd: event.cwd)
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                // Every part brings the gap above it: the ones that load
                // themselves stay in place while they have nothing to show.
                VStack(alignment: .leading, spacing: 0) {
                    whatHappened
                    EventChangeView(event: event, databaseURL: databaseURL)
                    if !event.paths.isEmpty {
                        pathsSection
                            .padding(.top, EventChangeView.spacing)
                    }
                    if let databaseURL, ChangeContext.isEdit(event) {
                        ChangedFilesView(sessionID: event.sessionId, databaseURL: databaseURL, onOpen: onOpen)
                    }
                    if let databaseURL {
                        SideEffectsView(sessionID: event.sessionId, databaseURL: databaseURL, onOpen: onOpen)
                    }
                    if let databaseURL, let path = event.paths.first {
                        FileNeighborsView(event: event, path: path, databaseURL: databaseURL, onOpen: onOpen)
                            .id(event.id)
                            .padding(.top, EventChangeView.spacing)
                    }
                    if technical, let raw = event.rawJSON {
                        rawSection(raw)
                            .padding(.top, EventChangeView.spacing)
                    }
                }
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            // Pinned: the one action this pane offers should not sit wherever the
            // text happens to end, leaving the rest of the column empty below it.
            // A deleted source with a kept copy gets the Finder button even when
            // the agent has no resume command.
            if resumeCommand != nil || (sourceDeleted && archivedFolder != nil) {
                Hairline()
                resumeSection(resumeCommand, sourceDeleted: sourceDeleted)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 12)
                    .background(Tokens.Palette.paper)
            }
        }
        .background(Tokens.Palette.paper)
        .foregroundStyle(Tokens.Palette.ink)
    }

    private var whatHappened: some View {
        VStack(alignment: .leading, spacing: EventChangeView.spacing) {
            header
            if !event.risk.isEmpty {
                riskSection
                RecoveryCardView(steps: RuleRecovery.steps(
                    for: event,
                    localizer: LocalizationStore.current))
            }
            if let command = event.command {
                textSection(L(.labelCommand), command, field: "command")
            }
            // A path is listed below; it is not said twice.
            if let preview = event.preview, event.command == nil, !event.paths.contains(preview) {
                textSection(L(.labelText), preview, field: "preview")
            }
        }
    }

    // MARK: - Header

    /// One compact block instead of four loose lines: who, what, where, when.
    private var header: some View {
        VStack(alignment: .leading, spacing: 7) {
            // One line when it fits. In a narrow column with large text the tool
            // and the time move under the verb, rather than all three breaking
            // mid-word ("Ausgeführ/t", "run_shel/l_comman/d").
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 7) {
                    verbLine
                    toolTag
                    Spacer(minLength: 6)
                    stamp
                }
                VStack(alignment: .leading, spacing: 4) {
                    verbLine
                    HStack(spacing: 7) {
                        toolTag
                        Spacer(minLength: 6)
                        stamp
                    }
                }
            }
            VStack(alignment: .leading, spacing: 2) {
                if technical {
                    Text(Sessions.shortID(event.sessionId))
                        .font(Tokens.Typography.font(.codeSmall))
                        .foregroundStyle(Tokens.Palette.secondary)
                }
                if let cwd = event.cwd {
                    Text(ProjectName.display(cwd))
                        .font(Tokens.Typography.font(.codeSmall))
                        .foregroundStyle(Tokens.Palette.secondary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Tokens.Palette.surface.opacity(0.45))
        .clipShape(RoundedRectangle(cornerRadius: Tokens.Metrics.radius))
    }

    private var verbLine: some View {
        HStack(spacing: 7) {
            let verb = EventPresentation.verb(for: event)
            Image(systemName: verb.symbolName)
                .font(Tokens.Typography.font(.callout))
                .foregroundStyle(Tokens.Palette.secondary)
                .accessibilityHidden(true)
            Text("\(verb.label(LocalizationStore.current)) · \(event.agent.displayName)")
                .font(Tokens.Typography.font(.heading))
        }
    }

    @ViewBuilder
    private var toolTag: some View {
        if technical {
            Text(event.tool ?? event.kind.rawValue)
                .font(Tokens.Typography.font(.codeSmall))
                .lineLimit(1)
                .padding(.horizontal, 5)
                .padding(.vertical, 1)
                .background(Tokens.Palette.surface)
                .clipShape(RoundedRectangle(cornerRadius: 3))
        }
    }

    private var stamp: some View {
        Text(EventFormatting.stamp(event.ts))
            .font(Tokens.Typography.font(.codeSmall))
            .foregroundStyle(Tokens.Palette.secondary)
            .lineLimit(1)
    }

    // MARK: - Resume

    /// The full copy of a session whose source the agent deleted, if one exists.
    private var archivedFolder: URL? {
        guard let databaseURL else { return nil }
        let root = TranscriptArchive.archiveRoot(databaseURL: databaseURL)
        let folder = TranscriptArchive(root: root).folder(for: event.sessionId, agent: event.agent)
        return FileManager.default.fileExists(atPath: folder.path) ? folder : nil
    }

    /// The one action people ask a history browser for: carry on from here.
    /// With no resume command, only what is left of a deleted source.
    private func resumeSection(_ command: String?, sourceDeleted: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionLabel(text: command == nil ? L(.sourceDeleted) : L(.resumeSession))
            if sourceDeleted, command != nil {
                Text(L(.resumeSourceDeleted))
                    .font(Tokens.Typography.font(.caption))
                    .foregroundStyle(Tokens.Palette.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if sourceDeleted, let folder = archivedFolder {
                Button(L(.showCopyInFinder)) {
                    NSWorkspace.shared.activateFileViewerSelecting([folder])
                }
                .buttonStyle(.plain)
                .font(Tokens.Typography.font(.callout, weight: .medium))
                .foregroundStyle(Tokens.Palette.accentText)
            }
            if let command {
                HStack(alignment: .top, spacing: 8) {
                    Text(command)
                        .font(Tokens.Typography.font(.codeSmall))
                        .lineLimit(3)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                    Spacer(minLength: 6)
                    Button(copiedResume ? L(.copied) : L(.copy)) {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(command, forType: .string)
                        copiedResume = true
                    }
                    .buttonStyle(.plain)
                    .font(Tokens.Typography.font(.callout, weight: .medium))
                    .foregroundStyle(Tokens.Palette.accentText)
                }
                .disabled(sourceDeleted)
                .opacity(sourceDeleted ? 0.5 : 1)
            }
        }
    }

    // MARK: - Sections

    private func badgeTitle(_ hit: RiskHit) -> String {
        EventPresentation.ruleTitle(hit, localizer: LocalizationStore.current)
    }

    private var riskSection: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                SectionLabel(text: L(.whyFlagged))
                Spacer()
                if !event.activeRisk.isEmpty {
                    copyButton(
                        "explanation",
                        FindingExplanation.text(event: event, localizer: LocalizationStore.current),
                        label: L(.copyExplanation))
                        .help(L(.copyExplanationHint))
                }
            }
            ForEach(event.risk, id: \.ruleId) { hit in
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(TechnicalDetails.badge(
                            title: EventPresentation.ruleTitle(hit, localizer: LocalizationStore.current),
                            ruleId: hit.ruleId,
                            technical: technical))
                            .font(Tokens.Typography.font(.callout, weight: .medium))
                            .foregroundStyle(hit.allowed ? Tokens.Palette.secondary : hit.severity.textTint)
                        Text(hit.localizedMessage(LocalizationStore.current))
                            .font(Tokens.Typography.font(.callout))
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 4)
                    if hit.allowed {
                        Text(L(.allowedBadge))
                            .font(Tokens.Typography.font(.caption, weight: .medium))
                            .foregroundStyle(Tokens.Palette.secondary)
                            .accessibilityLabel(Lf(.allowedAccessibility, [badgeTitle(hit)]))
                    } else if let onAllow {
                        Button(L(.allowEllipsis)) { onAllow(hit, event) }
                            .buttonStyle(.plain)
                            .font(Tokens.Typography.font(.caption, weight: .medium))
                            .foregroundStyle(Tokens.Palette.accentText)
                            .help(L(.allowHint))
                    }
                }
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Tokens.Palette.surface.opacity(0.6))
        .clipShape(RoundedRectangle(cornerRadius: Tokens.Metrics.radius))
    }

    /// Everything wraps. A command is the reason the window exists, so it gets the
    /// whole column and as many lines as it needs.
    private func textSection(_ title: String, _ text: String, field: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                SectionLabel(text: title)
                Spacer()
                copyButton(field, text)
            }
            Text(text)
                .font(Tokens.Typography.font(.code))
                .lineSpacing(2.5)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(9)
                .background(Tokens.Palette.surface.opacity(0.55))
                .clipShape(RoundedRectangle(cornerRadius: 6))
        }
    }

    private var pathsSection: some View {
        VStack(alignment: .leading, spacing: 5) {
            SectionLabel(text: L(.labelPaths))
            ForEach(event.paths, id: \.self) { path in
                pathLine(path)
            }
        }
    }

    /// Inside the project the path is relative to it; the full path is for
    /// technical details.
    @ViewBuilder
    private func pathLine(_ path: String) -> some View {
        let shown = EventPresentation.displayPath(path, cwd: event.cwd)
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(technical ? ProjectName.display(path) : shown.text)
                .font(Tokens.Typography.font(.codeSmall))
                .textSelection(.enabled)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
            if shown.outsideProject {
                Text(L(.outsideProject))
                    .font(Tokens.Typography.font(.caption))
                    .foregroundStyle(Tokens.Palette.secondary)
            }
        }
    }

    private func rawSection(_ raw: String) -> some View {
        DisclosureGroup {
            Text(raw)
                .font(Tokens.Typography.font(.codeSmall))
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(6)
        } label: {
            SectionLabel(text: L(.labelRaw))
        }
    }

    private func copyButton(_ field: String, _ text: String, label: String = L(.copy)) -> some View {
        Button {
            Clipboard.copy(text)
            copiedField = field
            Task {
                try? await Task.sleep(for: .seconds(1.2))
                if copiedField == field {
                    copiedField = nil
                }
            }
        } label: {
            Text(copiedField == field ? L(.copied) : label)
                .font(Tokens.Typography.font(.caption, weight: .medium))
                .foregroundStyle(Tokens.Palette.accentText)
        }
        .buttonStyle(.plain)
    }
}

/// "Who else touched this file?" — the other sessions that changed, read or
/// named the same path, so two agents working on one file are visible from
/// either side.
private struct FileNeighborsView: View {
    let event: Event
    let path: String
    let databaseURL: URL
    var onOpen: ((Event) -> Void)?
    @State private var touches: [FileTouch]?

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            SectionLabel(text: L(.whoTouched))
            if let touches {
                if touches.isEmpty {
                    Text(L(.whoNone))
                        .font(Tokens.Typography.font(.callout))
                        .foregroundStyle(Tokens.Palette.secondary)
                }
                ForEach(touches) { touch in
                    Button {
                        onOpen?(touch.event)
                    } label: {
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text(EventFormatting.agentLabel(touch.event.agent))
                                .font(Tokens.Typography.font(.codeSmall, weight: .medium))
                            Text(touch.action.label(LocalizationStore.current))
                                .font(Tokens.Typography.font(.codeSmall))
                                .foregroundStyle(touch.action == .changed
                                    ? Tokens.Palette.accentText
                                    : Tokens.Palette.secondary)
                            Text(EventFormatting.stamp(touch.event.ts))
                                .font(Tokens.Typography.font(.codeSmall))
                                .foregroundStyle(Tokens.Palette.tertiary)
                            Spacer(minLength: 0)
                            Image(systemName: "chevron.right")
                                .font(.system(size: 7, weight: .semibold))
                                .foregroundStyle(Tokens.Palette.tertiary)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            } else {
                ProgressView()
                    .controlSize(.mini)
            }
        }
        .task {
            let url = databaseURL
            let target = FileHistory.Target(
                absolute: path.hasPrefix("~")
                    ? NSHomeDirectory() + path.dropFirst()
                    : path,
                isDirectory: false)
            let session = event.sessionId
            touches = await Task.detached(priority: .userInitiated) { () -> [FileTouch] in
                guard let store = try? EventStore(url: url),
                      let found = try? FileHistory.touches(of: target, in: store, limit: 40)
                else { return [] }
                return Array(found.filter { $0.event.sessionId != session }.prefix(6))
            }.value
        }
    }
}
