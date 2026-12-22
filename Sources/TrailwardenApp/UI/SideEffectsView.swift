// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import SwiftUI
import TrailwardenCore

/// What the selected event's session did outside its project folder. A row
/// opens the event that did it. Nothing is drawn when there is nothing to say.
struct SideEffectsView: View {
    let sessionID: String
    let databaseURL: URL
    var onOpen: ((Event) -> Void)?
    @State private var effects: [SideEffect]?

    private static let shown = 8

    var body: some View {
        // A stack, not a `Group`: SwiftUI never starts the `.task` of an empty
        // `Group`, and this is empty until the task has run.
        VStack(alignment: .leading, spacing: 5) {
            if let effects, !effects.isEmpty {
                VStack(alignment: .leading, spacing: 5) {
                    SectionLabel(text: L(.sideEffectsTitle))
                    ForEach(Array(effects.prefix(Self.shown).enumerated()), id: \.offset) { _, effect in
                        Button {
                            open(effect)
                        } label: {
                            HStack(alignment: .firstTextBaseline, spacing: 6) {
                                Text(effect.display)
                                    .font(Tokens.Typography.font(.codeSmall))
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                Spacer(minLength: 4)
                                Text(effect.kind.label(LocalizationStore.current))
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
            effects = nil
            let url = databaseURL
            let session = sessionID
            let found = await Task.detached(priority: .userInitiated) { () -> [SideEffect] in
                guard let store = try? EventStore(url: url) else { return [] }
                return (try? SideEffects.forSession(session, in: store)) ?? []
            }.value
            // Another session was selected meanwhile; its own task answers.
            if !Task.isCancelled {
                effects = found
            }
        }
    }

    private func open(_ effect: SideEffect) {
        let url = databaseURL
        let id = effect.eventID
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
