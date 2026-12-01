// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import Foundation

/// A warning as text a reader can paste into an AI assistant and ask what it
/// means: what happened in plain words, the explanation and possible result,
/// which agent and folder, the command, the suggested steps, and the question.
///
/// The text may leave this Mac, so it carries nothing that points at it: paths
/// are home-shortened, and no session or event id is written. Commands are as
/// stored, which means already redacted.
public enum FindingExplanation {
    /// A longer list is cut, and says how much was left out.
    public static let listLimit = 50
    /// A command longer than this is cut; a heredoc can run to pages.
    static let commandLimit = 1500

    /// One event and every finding on it that no allowance covers.
    public static func text(event: Event, localizer: Localizer, home: String = NSHomeDirectory()) -> String {
        body(event: event, hits: event.activeRisk, localizer: localizer, home: home)
            + "\n\n" + question(localizer, many: false)
    }

    /// One inbox finding: an event's hit for this rule only, or a file.
    public static func text(
        finding: InboxFinding,
        localizer: Localizer,
        home: String = NSHomeDirectory()) -> String
    {
        body(finding: finding, localizer: localizer, home: home) + "\n\n" + question(localizer, many: false)
    }

    /// Several findings, numbered, with the question asked once at the end.
    public static func text(
        findings: [InboxFinding],
        localizer: Localizer,
        home: String = NSHomeDirectory()) -> String
    {
        var parts = ["\(localizer.text(.explainTitleMany)) · \(findings.count)"]
        for (index, finding) in findings.prefix(listLimit).enumerated() {
            parts.append("— \(index + 1) —\n" + body(finding: finding, localizer: localizer, home: home))
        }
        if findings.count > listLimit {
            parts.append(localizer.format(.explainLeftOut, findings.count - listLimit))
        }
        parts.append(question(localizer, many: true))
        return parts.joined(separator: "\n\n")
    }

    // MARK: - Parts

    private static func body(finding: InboxFinding, localizer: Localizer, home: String) -> String {
        switch finding.source {
        case let .event(event):
            let own = event.activeRisk.filter { $0.ruleId == finding.ruleId }
            let hits = own.isEmpty
                ? [RiskHit(ruleId: finding.ruleId, severity: finding.severity, message: "")] : own
            return body(event: event, hits: hits, localizer: localizer, home: home)
        case let .file(path, line, preview):
            let hit = RiskHit(ruleId: finding.ruleId, severity: finding.severity, message: "")
            var lines = [header(finding.severity, at: finding.at, localizer: localizer)]
            lines += what(hit, localizer: localizer)
            let shown = EventPresentation.displayPath(path, cwd: nil, home: home).text
            let place = line.map { "\(shown), \(localizer.format(.inboxLine, $0))" } ?? shown
            lines.append("\(localizer.text(.explainFile)): \(place)")
            if !preview.isEmpty {
                lines.append("\(localizer.text(.explainFound)): \(preview)")
            }
            lines += steps(
                RuleRecovery.steps(forRule: finding.ruleId, language: localizer.language),
                localizer)
            return lines.joined(separator: "\n")
        }
    }

    private static func body(event: Event, hits: [RiskHit], localizer: Localizer, home: String) -> String {
        let worst = hits.map(\.severity).max() ?? .info
        var lines = [header(worst, at: event.ts, localizer: localizer)]
        for hit in hits {
            lines += what(hit, localizer: localizer)
        }
        var place = "\(localizer.text(.explainAgent)): \(event.agent.displayName)"
        if let cwd = event.cwd, !cwd.isEmpty {
            let folder = EventPresentation.displayPath(cwd, cwd: nil, home: home).text
            place += " · \(localizer.text(.explainFolder)): \(folder)"
        }
        lines.append(place)
        if let command = event.command, !command.isEmpty {
            lines.append(commandLines(command, localizer: localizer))
        } else if let path = event.paths.first(where: { !$0.isEmpty }) {
            let shown = EventPresentation.displayPath(path, cwd: nil, home: home).text
            lines.append("\(localizer.text(.explainFile)): \(shown)")
        }
        lines += steps(RuleRecovery.steps(for: event.withRisk(hits), localizer: localizer), localizer)
        return lines.joined(separator: "\n")
    }

    private static func header(_ severity: Severity, at date: Date, localizer: Localizer) -> String {
        let level = localizer.severity(severity).capitalized(with: localizer.locale)
        return "\(localizer.text(.explainTitleOne)) · \(DateText.dateTime(date, locale: localizer.locale)) · \(level)"
    }

    private static func what(_ hit: RiskHit, localizer: Localizer) -> [String] {
        var lines =
            ["\(localizer.text(.explainWhat)): \(EventPresentation.ruleTitle(hit, localizer: localizer))"]
        // The rule's own name helps an assistant that knows the term.
        let rule = EventPresentation.technicalTitle(ruleId: hit.ruleId, localizer: localizer)
        lines
            .append("\(localizer.text(.explainFamily)): \(RuleFamily.of(ruleId: hit.ruleId).name(localizer))")
        lines.append("\(localizer.text(.explainRule)): \(rule) (\(hit.ruleId))")
        let message = hit.localizedMessage(localizer)
        if !message.isEmpty {
            lines.append("\(localizer.text(.explainWhy)): \(message)")
        }
        lines.append("\(localizer.text(.explainResult)): \(hit.localizedConsequence(localizer))")
        return lines
    }

    /// One line when the command is one; a fenced block when it runs over
    /// several, so the assistant reads it as code.
    private static func commandLines(_ command: String, localizer: Localizer) -> String {
        var shown = command.trimmingCharacters(in: .whitespacesAndNewlines)
        if shown.count > commandLimit {
            shown = String(shown.prefix(commandLimit)) + "…"
        }
        let label = localizer.text(.labelCommand)
        return shown.contains("\n") ? "\(label):\n```\n\(shown)\n```" : "\(label): \(shown)"
    }

    private static func steps(_ steps: [RecoveryStep], _ localizer: Localizer) -> [String] {
        guard !steps.isEmpty else { return [] }
        return ["\(localizer.text(.explainSteps)):"] + steps.enumerated().map { index, step in
            let command = step.command.map { " — \($0)" } ?? ""
            return "\(index + 1). \(step.text)\(command)"
        }
    }

    private static func question(_ localizer: Localizer, many: Bool) -> String {
        "\(localizer.text(.explainQuestionLabel)): "
            + localizer.text(many ? .explainQuestionMany : .explainQuestionOne)
    }
}
