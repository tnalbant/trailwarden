// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import AppKit
import SwiftUI
import TrailwardenCore

/// What a change was for and what it was: the request behind an edit, what the
/// agent said it would do, then the diff.
///
/// The timeline list leaves diffs out to stay fast, so the full event is read
/// here, off the main thread, when an edit is selected.
struct EventChangeView: View {
    let event: Event
    let databaseURL: URL?
    @State private var loaded: Loaded?
    @State private var copied = false

    private struct Loaded {
        let eventID: String
        let lines: [DiffLine]?
        let context: ChangeContext
    }

    /// Only what was loaded for the event on screen; a selection change never
    /// shows the previous event's diff.
    private var current: Loaded? {
        guard let loaded, loaded.eventID == event.id else { return nil }
        return loaded
    }

    /// The space between the parts of the detail pane.
    static let spacing: CGFloat = 16

    private var isEmpty: Bool {
        current?.lines == nil && current?.context.prompt == nil && current?.context.explanation == nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Self.spacing) {
            if let context = current?.context, context.prompt != nil || context.explanation != nil {
                whySection(context)
            }
            if let lines = current?.lines {
                diffSection(lines)
            }
        }
        // It stays in place to load; the gap above it comes with the content.
        .padding(.top, isEmpty ? 0 : Self.spacing)
        .task(id: event.id) {
            loaded = nil
            let target = event
            let url = databaseURL
            // Parsing happens once, off the main thread.
            loaded = await Task.detached(priority: .userInitiated) { () -> Loaded in
                var stored: String?
                var context = ChangeContext(prompt: nil, explanation: nil)
                if let url, ChangeContext.isEdit(target), let store = try? EventStore(url: url) {
                    stored = (try? store.event(id: target.id))?.diff
                    context = (try? ChangeContext.load(for: target, in: store)) ?? context
                }
                // A stored diff always shows, even the binary placeholder or a
                // header-only diff; otherwise the command text may hold one.
                let lines = stored.flatMap(DiffExtractor.storedLines)
                    ?? DiffExtractor.diff(in: target.command ?? target.preview ?? "")
                return Loaded(eventID: target.id, lines: lines, context: context)
            }.value
        }
    }

    private func whySection(_ context: ChangeContext) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel(text: L(.changeWhy))
            if let prompt = context.prompt {
                quote(L(.changePrompt), prompt)
            }
            if let explanation = context.explanation {
                quote(L(.changeExplanation), explanation)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Tokens.Palette.surface.opacity(0.6))
        .clipShape(RoundedRectangle(cornerRadius: Tokens.Metrics.radius))
    }

    private func quote(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(Tokens.Typography.font(.caption, weight: .medium))
                .foregroundStyle(Tokens.Palette.secondary)
            Text(text)
                .font(Tokens.Typography.font(.callout))
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func diffSection(_ lines: [DiffLine]) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                SectionLabel(text: L(.labelDiff))
                Spacer()
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(
                        lines.map { Self.prefix(for: $0.kind) + $0.text }.joined(separator: "\n"),
                        forType: .string)
                    copied = true
                    Task {
                        try? await Task.sleep(for: .seconds(1.2))
                        copied = false
                    }
                } label: {
                    Text(copied ? L(.copied) : L(.copy))
                        .font(Tokens.Typography.font(.caption, weight: .medium))
                        .foregroundStyle(Tokens.Palette.accentText)
                }
                .buttonStyle(.plain)
            }
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                    Text(Self.prefix(for: line.kind) + line.text)
                        .font(Tokens.Typography.font(.code))
                        .foregroundStyle(Self.color(for: line.kind))
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1)
                }
            }
            .padding(.vertical, 4)
            .background(Tokens.Palette.surface.opacity(0.55))
            .clipShape(RoundedRectangle(cornerRadius: 6))
        }
    }

    private static func prefix(for kind: DiffLine.Kind) -> String {
        switch kind {
        case .addition: "+"
        case .removal: "-"
        case .context: " "
        case .header: ""
        }
    }

    private static func color(for kind: DiffLine.Kind) -> Color {
        switch kind {
        case .addition: Tokens.Palette.diffAddition
        case .removal: Tokens.Palette.diffRemoval
        case .header: Tokens.Palette.diffHeader
        case .context: Tokens.Palette.ink.opacity(0.78)
        }
    }
}

/// The files the selected event's session changed, newest first. A row opens the
/// last edit to that file.
struct ChangedFilesView: View {
    let sessionID: String
    let databaseURL: URL
    var onOpen: ((Event) -> Void)?
    @State private var files: [ChangedFile]?

    private static let shown = 8

    var body: some View {
        // A stack, not a `Group`: SwiftUI never starts the `.task` of an empty
        // `Group`, and this is empty until the task has run.
        VStack(alignment: .leading, spacing: 5) {
            if let files, !files.isEmpty {
                VStack(alignment: .leading, spacing: 5) {
                    SectionLabel(text: L(.changedFiles))
                    ForEach(files.prefix(Self.shown)) { file in
                        Button {
                            open(file)
                        } label: {
                            HStack(alignment: .firstTextBaseline, spacing: 6) {
                                Text(file.displayPath.text)
                                    .font(Tokens.Typography.font(.codeSmall))
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                Spacer(minLength: 4)
                                Text(file.edits == 1
                                    ? L(.changedFileEditOne)
                                    : Lf(.changedFileEdits, [file.edits]))
                                    .font(Tokens.Typography.font(.caption))
                                    .foregroundStyle(Tokens.Palette.secondary)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.top, EventChangeView.spacing)
            }
        }
        .task(id: sessionID) {
            files = nil
            let url = databaseURL
            let session = sessionID
            let found = await Task.detached(priority: .userInitiated) { () -> [ChangedFile] in
                guard let store = try? EventStore(url: url) else { return [] }
                return (try? ChangeContext.changedFiles(sessionID: session, in: store)) ?? []
            }.value
            // Another session was selected meanwhile; its own task answers.
            if !Task.isCancelled {
                files = found
            }
        }
    }

    private func open(_ file: ChangedFile) {
        let url = databaseURL
        let id = file.lastEventID
        Task {
            let event = await Task.detached(priority: .userInitiated) { () -> Event? in
                guard let store = try? EventStore(url: url) else { return nil }
                return try? store.event(id: id)
            }.value
            if let event {
                onOpen?(event)
            }
        }
    }
}
