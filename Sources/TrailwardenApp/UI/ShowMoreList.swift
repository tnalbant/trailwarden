// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import SwiftUI
import TrailwardenCore

/// A list that grows with the data: the first `limit` rows, then a link-style
/// button that opens the rest. A single leftover row is never hidden behind a
/// button, so it collapses only when there are more than `limit + 1` items.
struct ShowMoreList<Item: Identifiable, Row: View>: View {
    @AppStorage(LocalizationStore.defaultsKey) private var language = AppLanguage.system.rawValue
    let items: [Item]
    var limit = 5
    var rowSpacing: CGFloat = 8
    /// How the rows are laid out; a vertical stack unless the rows are chips.
    var layout: AnyLayout?
    @ViewBuilder let row: (Item) -> Row
    @State private var expanded = false

    private var collapsible: Bool {
        items.count > limit + 1
    }

    private var visible: [Item] {
        collapsible && !expanded ? Array(items.prefix(limit)) : items
    }

    private var activeLayout: AnyLayout {
        layout ?? AnyLayout(VStackLayout(alignment: .leading, spacing: rowSpacing))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            activeLayout {
                ForEach(visible) { item in
                    row(item)
                }
            }
            if collapsible {
                let label = expanded ? L(.showLess) : Lf(.showAllCount, [items.count])
                Button {
                    expanded.toggle()
                } label: {
                    Text(label)
                        .font(Tokens.Typography.font(.callout, weight: .medium))
                        .foregroundStyle(Tokens.Palette.accentText)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(label)
                .accessibilityAddTraits(.isButton)
            }
        }
    }
}
