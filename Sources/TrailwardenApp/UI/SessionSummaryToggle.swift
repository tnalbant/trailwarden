// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import SwiftUI
import TrailwardenCore

/// The switch for the optional "session finished" note. Off until the reader
/// turns it on; it rides on the live guard, which does the watching.
struct SessionSummaryToggle: View {
    @ObservedObject var live: LiveMonitor
    @AppStorage(LiveMonitor.sessionSummaryKey) private var enabled = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Toggle(isOn: $enabled) {
                Text(L(.sessionSummaryToggle))
                    .font(Tokens.Typography.font(.callout))
            }
            .toggleStyle(.switch)
            .controlSize(.small)
            .onChange(of: enabled) { _, on in
                if on {
                    live.requestNotifications()
                }
            }
            Text(L(.sessionSummaryHint))
                .font(Tokens.Typography.font(.caption))
                .foregroundStyle(Tokens.Palette.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
