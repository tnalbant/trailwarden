// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import Foundation
import SwiftUI
import TrailwardenCore

/// The sections of the one window. Every menu bar action lands on a tab instead
/// of opening a window of its own, so there is still exactly one place where the
/// story is told.
enum DashboardTab: String, CaseIterable, Identifiable {
    case inbox
    case sessions
    case insights
    case rules
    case settings

    var id: String {
        rawValue
    }

    /// Maps a tab name stored by an earlier version onto today's tabs: Timeline
    /// became Sessions, Report and Usage became Insights. Nothing is stored today;
    /// this is what any saved value goes through.
    init?(storedValue: String) {
        switch storedValue {
        case "timeline": self = .sessions
        case "report", "usage": self = .insights
        default: self.init(rawValue: storedValue)
        }
    }

    var title: String {
        switch self {
        case .inbox: L(.inboxTab)
        case .sessions: L(.sessionsTab)
        case .insights: L(.insightsTab)
        case .rules: L(.windowRules)
        case .settings: L(.windowSettings)
        }
    }

    /// The four sections the View menu offers with ⌘1…⌘4. Settings keeps ⌘,.
    static var menuTabs: [DashboardTab] {
        [.inbox, .sessions, .insights, .rules]
    }
}

/// Which tab the window is on, shared by the window, the menu bar panel and the
/// menu commands. Whoever asks for a section sets it here and opens the window.
@MainActor
final class DashboardRouter: ObservableObject {
    @Published var tab: DashboardTab = .inbox {
        didSet {
            // A severity filter belongs to one visit to the Inbox.
            if tab != .inbox {
                inboxSeverity = nil
            }
        }
    }

    /// When set, the Inbox lists only findings of this severity (the report's
    /// critical and warning tiles open it this way).
    @Published var inboxSeverity: Severity?
    /// Bumped on every request so a window that is already open still reacts when
    /// the same section is asked for twice.
    @Published private(set) var requests = 0
    /// Whether the ⌘K palette is showing; the window draws it over any tab.
    @Published var paletteVisible = false

    func showPalette() {
        paletteVisible = true
    }

    func showInbox(severity: Severity) {
        show(.inbox)
        inboxSeverity = severity
    }

    func show(_ tab: DashboardTab) {
        // Any other way into a tab starts it unfiltered; `showInbox` sets it after.
        inboxSeverity = nil
        self.tab = tab
        requests += 1
    }
}
