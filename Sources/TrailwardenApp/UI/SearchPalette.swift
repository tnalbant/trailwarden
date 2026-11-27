// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import AppKit
import SwiftUI
import TrailwardenCore

/// ⌘K: a centred palette that finds a session by what was said or done in it.
/// ↑/↓ move, ⏎ opens, ⌘⏎ copies the resume command, Esc closes.
struct SearchPalette: View {
    @StateObject private var model: SearchModel
    @FocusState private var focused: Bool
    @State private var copiedID: String?

    let onOpen: (SessionHit) -> Void
    let onClose: () -> Void

    private static let filterKeys = ["agent:", "project:", "rule:", "since:"]

    init(databaseURL: URL, onOpen: @escaping (SessionHit) -> Void, onClose: @escaping () -> Void) {
        _model = StateObject(wrappedValue: SearchModel(databaseURL: databaseURL))
        self.onOpen = onOpen
        self.onClose = onClose
    }

    var body: some View {
        ZStack(alignment: .top) {
            Color.black.opacity(0.18)
                .ignoresSafeArea()
                .onTapGesture { onClose() }
            VStack(spacing: 0) {
                field
                Hairline()
                results
            }
            // No outer height cap: a flexible frame grows to the cap and centres
            // the field in empty space. Only the result list is capped.
            .frame(width: 620)
            .background(Tokens.Palette.paper)
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .overlay {
                RoundedRectangle(cornerRadius: 10)
                    .stroke(Tokens.Palette.hairline, lineWidth: 1)
            }
            .shadow(color: .black.opacity(0.25), radius: 18, y: 8)
            .padding(.top, 70)
            .accessibilityElement(children: .contain)
            .accessibilityAddTraits(.isModal)
        }
        .background {
            // Esc and ⌘⏎ as hidden buttons: they work whichever child has focus.
            Group {
                Button("") { onClose() }
                    .keyboardShortcut(.cancelAction)
                Button("") {
                    if let hit = model.selectedHit {
                        copyResume(hit)
                    }
                }
                .keyboardShortcut(.return, modifiers: .command)
            }
            .opacity(0)
            .frame(width: 0, height: 0)
            .accessibilityHidden(true)
        }
        .onAppear { focused = true }
    }

    // MARK: - Field

    private var field: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 13))
                .foregroundStyle(Tokens.Palette.tertiary)
            TextField(L(.palettePlaceholder), text: $model.input)
                .textFieldStyle(.plain)
                .font(Tokens.Typography.font(.subtitle))
                .focused($focused)
                .onSubmit {
                    if let hit = model.selectedHit {
                        onOpen(hit)
                    }
                }
                .onKeyPress(.upArrow) {
                    model.moveSelection(by: -1)
                    return .handled
                }
                .onKeyPress(.downArrow) {
                    model.moveSelection(by: 1)
                    return .handled
                }
                .accessibilityLabel(L(.palettePlaceholder))
            if model.isSearching {
                ProgressView().controlSize(.small)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
    }

    // MARK: - Results

    @ViewBuilder
    private var results: some View {
        if let message = model.errorMessage {
            note(message)
        } else if !model.hasQuery {
            hint
        } else if model.hits.isEmpty {
            if model.isSearching {
                Color.clear.frame(height: 1)
            } else {
                note(L(.paletteNoResults))
            }
        } else {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(model.hits.enumerated()), id: \.element.id) { index, hit in
                            row(hit, selected: index == model.selection)
                                .id(hit.id)
                        }
                    }
                }
                .onChange(of: model.selection) { _, index in
                    if model.hits.indices.contains(index) {
                        proxy.scrollTo(model.hits[index].id)
                    }
                }
            }
            .frame(maxHeight: 400)
        }
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(Tokens.Typography.font(.body))
            .foregroundStyle(Tokens.Palette.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
    }

    private var hint: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(L(.paletteHintTitle))
                .font(Tokens.Typography.font(.body))
                .foregroundStyle(Tokens.Palette.secondary)
            HStack(spacing: 8) {
                ForEach(Self.filterKeys, id: \.self) { key in
                    Text(key)
                        .font(Tokens.Typography.font(.code))
                        .foregroundStyle(Tokens.Palette.ink)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Tokens.Palette.surface)
                        .clipShape(RoundedRectangle(cornerRadius: 4))
                }
            }
            Text(L(.paletteHintSince))
                .font(Tokens.Typography.font(.callout))
                .foregroundStyle(Tokens.Palette.tertiary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
    }

    private func row(_ hit: SessionHit, selected: Bool) -> some View {
        let title = hit.title ?? L(.untitledSession)
        let time = Self.relative(hit.lastActivity)
        let passage = Self.passage(hit)
        return HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(title)
                        .font(Tokens.Typography.font(.body, weight: .semibold))
                        .foregroundStyle(Tokens.Palette.ink)
                        .lineLimit(1)
                    Text("\(hit.agent.displayName) · \(time)")
                        .font(Tokens.Typography.font(.callout))
                        .foregroundStyle(Tokens.Palette.secondary)
                        .lineLimit(1)
                }
                Text(passage)
                    .font(Tokens.Typography.font(.callout))
                    .foregroundStyle(Tokens.Palette.secondary)
                    .lineLimit(2)
            }
            Spacer(minLength: 8)
            HStack(spacing: 6) {
                if let command = hit.resumeCommand {
                    Button(copiedID == hit.id ? L(.copied) : L(.paletteResume)) {
                        copy(command, for: hit)
                    }
                    .help(L(.resumeSession))
                }
                Button(L(.paletteOpen)) { onOpen(hit) }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(selected ? Tokens.Palette.surface : Color.clear)
        .contentShape(Rectangle())
        .onTapGesture { model.selection = model.hits.firstIndex { $0.id == hit.id } ?? 0 }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(title), \(hit.agent.displayName), \(time), \(hit.snippet)")
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        // The combined row would otherwise press its first button (Resume);
        // activating a row opens the session, as ⏎ does.
        .accessibilityAction { onOpen(hit) }
        .accessibilityAction(named: L(.paletteOpen)) { onOpen(hit) }
        .accessibilityActions {
            if let command = hit.resumeCommand {
                Button(L(.paletteResume)) { copy(command, for: hit) }
            }
        }
    }

    // MARK: - Pieces

    /// The snippet with every highlighted range in bold accent text.
    static func passage(_ hit: SessionHit) -> AttributedString {
        var text = AttributedString(hit.snippet)
        for range in hit.highlights {
            guard let marked = Range(range, in: text) else { continue }
            text[marked].font = Tokens.Typography.font(.callout, weight: .bold)
            text[marked].foregroundColor = Tokens.Palette.accentText
        }
        return text
    }

    private static func relative(_ date: Date) -> String {
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = LocalizationStore.current.locale
        formatter.unitsStyle = .short
        return formatter.localizedString(for: date, relativeTo: Date())
    }

    private func copyResume(_ hit: SessionHit) {
        if let command = hit.resumeCommand {
            copy(command, for: hit)
        }
    }

    private func copy(_ command: String, for hit: SessionHit) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(command, forType: .string)
        copiedID = hit.id
        Task {
            try? await Task.sleep(for: .seconds(1.2))
            if copiedID == hit.id {
                copiedID = nil
            }
        }
    }
}
