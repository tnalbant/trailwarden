// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import AppKit
import SwiftUI
import TrailwardenCore

/// The update check in the menu bar panel: the bar under the title for a newer
/// version, and the "Check for updates" row that answers where it was clicked.
extension MenuBarView {
    /// The bar under the title is kept for news that should outlive the open
    /// list: a newer version. Checking, up to date and failed are answered on
    /// the "Check for updates" row itself, where the reader clicked.
    var updateBarVisible: Bool {
        if case .available = updates.state {
            return true
        }
        return false
    }

    /// The result of the check on the row under the title; the version number
    /// and the check itself live in the places list.
    var updateBar: some View {
        HStack(spacing: 6) {
            if let line = updateLine {
                Image(systemName: line.icon)
                    .font(.system(size: 9))
                    .foregroundStyle(line.tint)
                Text(line.text)
                    .font(Tokens.Typography.font(.caption, weight: line.weight))
                    .foregroundStyle(line.tint)
                    .lineLimit(1)
                    .truncationMode(.tail)
                if let link = line.link {
                    Button(L(.releaseNotes)) {
                        NSWorkspace.shared.open(link)
                    }
                    .buttonStyle(.plain)
                    .font(Tokens.Typography.font(.caption, weight: .medium))
                    .foregroundStyle(Tokens.Palette.accentText)
                }
            }
            Spacer(minLength: 2)
        }
        .padding(.horizontal, Tokens.Metrics.gutter)
        .padding(.bottom, 9)
    }

    /// The result of the one network call the reader can start. It lives in the
    /// panel rather than in a modal: a version number does not deserve an alert.
    struct UpdateLine {
        let icon: String
        let text: String
        let tint: Color
        let weight: Font.Weight
        let link: URL?
    }

    var updateLine: UpdateLine? {
        switch updates.state {
        case .idle:
            return nil
        case .checking:
            return UpdateLine(
                icon: "arrow.triangle.2.circlepath", text: L(.checkingUpdates),
                tint: Tokens.Palette.secondary, weight: .regular, link: nil)
        case .upToDate:
            return UpdateLine(
                icon: "checkmark.seal", text: L(.upToDate),
                tint: Tokens.Palette.secondary, weight: .regular, link: nil)
        case let .available(feed):
            let text = Lf(.updateAvailable, [feed.version])
            return UpdateLine(
                icon: "arrow.down.circle", text: feed.notes.map { "\(text) — \($0)" } ?? text,
                tint: Tokens.Palette.accentText, weight: .medium, link: feed.url)
        case .failed:
            return UpdateLine(
                icon: "exclamationmark.triangle", text: L(.updateCheckFailed),
                tint: Tokens.Palette.secondary, weight: .regular, link: nil)
        }
    }

    /// The check stays where it was started: the list stays open and the
    /// answer appears on the same row. With a newer version out, the row opens
    /// its release page instead of checking again.
    var updateRow: some View {
        Button {
            if case let .available(feed) = updates.state, let link = feed.url {
                NSWorkspace.shared.open(link)
                return
            }
            checkedHere = true
            Task { await updates.check() }
        } label: {
            HStack(spacing: 6) {
                Text(L(.checkUpdates))
                    .font(Tokens.Typography.font(.body))
                    .foregroundStyle(Tokens.Palette.ink)
                    .lineLimit(1)
                Spacer(minLength: 6)
                if let result = updateRowResult {
                    if updates.state == .checking {
                        ProgressView()
                            .controlSize(.mini)
                    } else {
                        Image(systemName: result.icon)
                            .font(.system(size: 9))
                            .foregroundStyle(result.tint)
                    }
                    Text(result.text)
                        .font(Tokens.Typography.font(.caption, weight: result.weight))
                        .foregroundStyle(result.tint)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                }
            }
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(updates.state == .checking)
        .help(updateRowHelp)
    }

    var updateRowResult: UpdateLine? {
        switch updates.state {
        case .idle:
            nil
        case .checking:
            UpdateLine(
                icon: "arrow.triangle.2.circlepath", text: L(.checkingUpdates),
                tint: Tokens.Palette.secondary, weight: .regular, link: nil)
        case .upToDate:
            checkedHere ? UpdateLine(
                icon: "checkmark.circle", text: L(.updateInlineUpToDate),
                tint: Tokens.Palette.secondary, weight: .regular, link: nil) : nil
        case let .available(feed):
            UpdateLine(
                icon: "arrow.down.circle", text: Lf(.updateInlineAvailable, [feed.version]),
                tint: Tokens.Palette.accentText, weight: .medium, link: feed.url)
        case .failed:
            checkedHere ? UpdateLine(
                icon: "exclamationmark.triangle", text: L(.updateInlineFailed),
                tint: Tokens.Palette.secondary, weight: .regular, link: nil) : nil
        }
    }

    var updateRowHelp: String {
        switch updates.state {
        case .available: L(.releaseNotes)
        case .upToDate where checkedHere: L(.upToDate)
        case .failed where checkedHere: L(.updateCheckFailed)
        default: L(.checkUpdates)
        }
    }
}
