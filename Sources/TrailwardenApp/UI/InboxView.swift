// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import SwiftUI
import TrailwardenCore

/// The findings that have not been looked at, worst first, with today's
/// activity underneath. Every row is one element for VoiceOver; the four
/// actions are ordinary buttons, reachable with the keyboard.
struct InboxView: View {
    @AppStorage(LocalizationStore.defaultsKey) private var language = AppLanguage.system.rawValue
    @AppStorage(TechnicalDetails.storageKey) private var technical = false
    @AppStorage(ArchiveSetting.enabledKey) private var archiveEnabled = false
    @EnvironmentObject private var router: DashboardRouter
    @ObservedObject var model: InboxModel
    @ObservedObject var feed: FeedModel
    @ObservedObject var app: AppModel
    /// The finding (or `allKey`) whose text was just copied, for a moment.
    @State private var copied: String?
    /// The kind of warning the reader narrowed the list to, if any.
    @State private var family: RuleFamily?
    private static let allKey = "all"
    var onOpenSession: (String, String?) -> Void
    var onOpenActivity: (ActivityItem) -> Void

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                if let backlog = model.backlog {
                    banner(backlog)
                }
                if model.expiringClaudeSessions > 0, !archiveEnabled {
                    cleanupNotice(model.expiringClaudeSessions)
                    Hairline()
                }
                if let error = model.errorMessage {
                    Text(error)
                        .font(Tokens.Typography.font(.body))
                        .foregroundStyle(Tokens.Palette.accentText)
                        .padding(.horizontal, Tokens.Metrics.gutter)
                        .padding(.vertical, 8)
                }
                if let severity = router.inboxSeverity {
                    severityFilterBar(severity)
                    Hairline()
                }
                if shownFindings.isEmpty {
                    Text(router.inboxSeverity.map(filteredEmptyText) ?? L(.inboxEmpty))
                        .font(Tokens.Typography.font(.body))
                        .foregroundStyle(Tokens.Palette.secondary)
                        .padding(.horizontal, Tokens.Metrics.gutter)
                        .padding(.vertical, 16)
                }
                if severityFiltered.count > 1 {
                    listBar
                    Hairline()
                }
                ForEach(shownFindings) { finding in
                    row(finding)
                    Hairline()
                }
                Text(L(.inboxActivityHeading))
                    .font(Tokens.Typography.font(.subtitle, weight: .semibold))
                    .padding(.horizontal, Tokens.Metrics.gutter)
                    .padding(.top, 20)
                    .accessibilityAddTraits(.isHeader)
                FeedView(model: feed, onOpen: onOpenActivity, embedded: true)
            }
        }
        .background(Tokens.Palette.paper)
        .onChange(of: model.findings.map(\.id)) { _, _ in
            app.refresh()
        }
    }

    private var severityFiltered: [InboxFinding] {
        guard let severity = router.inboxSeverity else { return model.findings }
        return model.findings.filter { $0.severity == severity }
    }

    /// The chosen kind while the list still has one of it; once the last one
    /// is reviewed the list widens again instead of standing empty.
    private var activeFamily: RuleFamily? {
        guard let family, severityFiltered.contains(where: { RuleFamily.of(ruleId: $0.ruleId) == family })
        else { return nil }
        return family
    }

    private var shownFindings: [InboxFinding] {
        guard let activeFamily else { return severityFiltered }
        return severityFiltered.filter { RuleFamily.of(ruleId: $0.ruleId) == activeFamily }
    }

    private func filteredEmptyText(_ severity: Severity) -> String {
        severity == .critical ? L(.inboxEmptyCritical) : L(.inboxEmptyWarning)
    }

    private func severityFilterBar(_ severity: Severity) -> some View {
        HStack(spacing: 10) {
            Text(Lf(.inboxFilterActive, [LocalizationStore.current.severity(severity)]))
                .font(Tokens.Typography.font(.body, weight: .medium))
            Button(L(.inboxFilterClear)) {
                router.inboxSeverity = nil
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            Spacer(minLength: 0)
        }
        .padding(Tokens.Metrics.gutter)
        .background(Tokens.Palette.surface)
        .accessibilityElement(children: .contain)
    }

    // MARK: - Kinds and copying

    /// The kinds of warning in the list, each with its count, to narrow it to
    /// one; and every finding shown, numbered, as text for an AI assistant.
    private var listBar: some View {
        HStack(spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    familyChip(nil, count: severityFiltered.count)
                    ForEach(familiesPresent, id: \.family) { entry in
                        familyChip(entry.family, count: entry.count)
                    }
                }
            }
            Spacer(minLength: 0)
            Button(copied == Self.allKey ? L(.copied) : L(.copyAllExplanations)) {
                copy(
                    FindingExplanation.text(findings: shownFindings, localizer: LocalizationStore.current),
                    as: Self.allKey)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .help(L(.copyExplanationHint))
        }
        .padding(.horizontal, Tokens.Metrics.gutter)
        .padding(.vertical, 6)
    }

    /// The kinds present in the list, in the fixed order, so the chips do not
    /// jump around as findings come and go.
    private var familiesPresent: [(family: RuleFamily, count: Int)] {
        let counts = Dictionary(grouping: severityFiltered) { RuleFamily.of(ruleId: $0.ruleId) }
            .mapValues(\.count)
        return (RuleFamily.shown + [.other]).compactMap { family in
            counts[family].map { (family, $0) }
        }
    }

    private func familyChip(_ chip: RuleFamily?, count: Int) -> some View {
        let name = chip.map { $0.name(LocalizationStore.current) } ?? L(.familyAll)
        let selected = activeFamily == chip
        return Button {
            family = selected ? nil : chip
        } label: {
            Text("\(name) \(count)")
                .font(Tokens.Typography.font(.callout, weight: selected ? .semibold : .regular))
                .foregroundStyle(selected ? Tokens.Palette.accentText : Tokens.Palette.ink)
                .padding(.horizontal, 10)
                .padding(.vertical, 3)
                .background(selected ? Tokens.Palette.accent.opacity(0.09) : Tokens.Palette.surface)
                .clipShape(Capsule())
                .overlay(Capsule().stroke(Tokens.Palette.accent.opacity(selected ? 0.45 : 0)))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .help(L(.familyFilterHint))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func copy(_ text: String, as key: String) {
        Clipboard.copy(text)
        copied = key
        Task {
            try? await Task.sleep(for: .seconds(1.5))
            if copied == key {
                copied = nil
            }
        }
    }

    // MARK: - Backlog banner

    private func banner(_ count: Int) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(count == 1 ? L(.inboxBacklogTitleOne) : Lf(.inboxBacklogTitle, [count]))
                .font(Tokens.Typography.font(.body, weight: .medium))
            HStack(spacing: 12) {
                Button(L(.inboxMarkAllReviewed)) {
                    model.resolveBacklog(markReviewed: true)
                }
                Button(L(.inboxShowThem)) {
                    model.resolveBacklog(markReviewed: false)
                }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .padding(Tokens.Metrics.gutter)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Tokens.Palette.surface)
        .accessibilityElement(children: .contain)
    }

    // MARK: - Claude Code cleanup notice

    private func cleanupNotice(_ count: Int) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(count == 1 ? L(.cleanupNoticeOne) : Lf(.cleanupNoticeMany, [count]))
                .font(Tokens.Typography.font(.body))
            Button(L(.cleanupKeepCopies)) {
                archiveEnabled = true
                // The first copies come from a full scan, so make one now.
                Task { await app.scan() }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .padding(Tokens.Metrics.gutter)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
    }

    // MARK: - Rows

    private func row(_ finding: InboxFinding) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Circle()
                        .fill(Tokens.Palette.severity(finding.severity))
                        .frame(width: 6, height: 6)
                        .accessibilityHidden(true)
                    Text(TechnicalDetails.badge(
                        title: title(finding),
                        ruleId: finding.ruleId,
                        technical: technical))
                        .font(Tokens.Typography.font(.body, weight: .semibold))
                        .foregroundStyle(finding.severity.textTint)
                    Text(RuleFamily.of(ruleId: finding.ruleId).name(LocalizationStore.current))
                        .font(Tokens.Typography.font(.caption))
                        .foregroundStyle(Tokens.Palette.tertiary)
                    Spacer(minLength: 0)
                    Text(EventFormatting.stamp(finding.at))
                        .font(Tokens.Typography.font(.codeSmall))
                        .foregroundStyle(Tokens.Palette.tertiary)
                }
                Text(summary(finding))
                    .font(Tokens.Typography.font(.body))
                    .lineLimit(3)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                Text(context(finding))
                    .font(Tokens.Typography.font(.caption))
                    .foregroundStyle(Tokens.Palette.secondary)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(spokenLabel(finding))
            actions(finding)
        }
        .padding(.horizontal, Tokens.Metrics.gutter)
        .padding(.vertical, 10)
    }

    private func actions(_ finding: InboxFinding) -> some View {
        HStack(spacing: 8) {
            Button(L(.inboxReviewed)) {
                model.review(finding, as: .reviewed)
            }
            if let project = projectPath(finding) {
                Button(L(.inboxExpectedHere)) {
                    Task {
                        let stored = await app.allow(Allowance(
                            ruleId: finding.ruleId,
                            scope: .projectRule(project: project),
                            until: nil))
                        if stored {
                            model.review(finding, as: .expected)
                        }
                    }
                }
            }
            Button(L(.inboxFalseAlarm)) {
                model.review(finding, as: .falsePositive)
            }
            if case let .event(event) = finding.source {
                Button(L(.inboxOpen)) {
                    onOpenSession(event.sessionId, event.id)
                }
            }
            Button(copied == finding.id ? L(.copied) : L(.copyExplanation)) {
                copy(
                    FindingExplanation.text(finding: finding, localizer: LocalizationStore.current),
                    as: finding.id)
            }
            .help(L(.copyExplanationHint))
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
    }

    // MARK: - Text

    private func title(_ finding: InboxFinding) -> String {
        EventPresentation.ruleTitle(
            RiskHit(ruleId: finding.ruleId, severity: finding.severity, message: ""),
            localizer: LocalizationStore.current)
    }

    private func summary(_ finding: InboxFinding) -> String {
        switch finding.source {
        case let .event(event):
            EventPresentation.summary(for: event, localizer: LocalizationStore.current)
        case let .file(path, line, _):
            line.map { "\(path), \(Lf(.inboxLine, [$0]))" } ?? path
        }
    }

    private func projectPath(_ finding: InboxFinding) -> String? {
        guard case let .event(event) = finding.source else { return nil }
        return event.cwd
    }

    private func context(_ finding: InboxFinding) -> String {
        switch finding.source {
        case let .event(event):
            [EventFormatting.agentLabel(event.agent), event.cwd.map(Self.projectName)]
                .compactMap(\.self)
                .joined(separator: " · ")
        case let .file(_, _, preview):
            preview
        }
    }

    private func spokenLabel(_ finding: InboxFinding) -> String {
        [
            LocalizationStore.current.severity(finding.severity),
            title(finding),
            summary(finding),
            context(finding),
            EventFormatting.stamp(finding.at)
        ]
        .filter { !$0.isEmpty }
        .joined(separator: ", ")
    }

    private static func projectName(_ cwd: String) -> String {
        URL(fileURLWithPath: cwd).lastPathComponent
    }
}
