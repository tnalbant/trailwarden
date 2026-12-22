// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import AppKit
import Foundation
import TrailwardenCore
import UserNotifications

/// The live guard: re-reads a transcript as soon as an agent writes to it and
/// raises a notification for a new finding.
///
/// Everything stays on the Mac — FSEvents says which file changed, the file is
/// parsed like any other scan, and the notification is local. The panel and
/// the timeline also stay current without a "Scan" click, because every pass
/// writes to the same index.
@MainActor
final class LiveMonitor: ObservableObject {
    static let enabledKey = "trailwarden.live.enabled"
    static let thresholdKey = "trailwarden.live.threshold"
    /// Off unless the reader turns it on; never registered as a default.
    nonisolated static let sessionSummaryKey = "trailwarden.sessionSummary.enabled"

    /// Notification categories: the answer buttons of a finding. A finding with no
    /// project folder gets no "expected in this project" button.
    nonisolated static let findingCategory = "trailwarden.finding"
    nonisolated static let findingNoProjectCategory = "trailwarden.finding.noproject"
    nonisolated static let reviewedAction = "reviewed"
    nonisolated static let expectedAction = "expected"
    nonisolated static let openAction = "open"
    /// Copies the finding in plain words, for asking an AI assistant; the app
    /// stays in the background.
    nonisolated static let copyAction = "copy"

    /// Registers the categories in the language current at launch.
    static func registerCategories() {
        let localizer = LocalizationStore.current
        let reviewed = UNNotificationAction(identifier: reviewedAction, title: localizer.text(.inboxReviewed))
        let expected = UNNotificationAction(
            identifier: expectedAction, title: localizer.text(.inboxExpectedHere))
        let open = UNNotificationAction(
            identifier: openAction, title: localizer.text(.inboxOpen), options: [.foreground])
        let copy = UNNotificationAction(identifier: copyAction, title: localizer.text(.copyExplanation))
        UNUserNotificationCenter.current().setNotificationCategories([
            UNNotificationCategory(
                identifier: findingCategory, actions: [reviewed, expected, open, copy],
                intentIdentifiers: [], options: []),
            UNNotificationCategory(
                identifier: findingNoProjectCategory, actions: [reviewed, open, copy],
                intentIdentifiers: [], options: [])
        ])
    }

    /// What the system says about banners. The app can ask, and it can read the
    /// answer back after the reader changes it in System Settings.
    enum NotificationPermission: Sendable {
        case unknown, allowed, denied
    }

    @Published private(set) var isRunning = false
    @Published private(set) var lastPass: Date?
    @Published private(set) var permission: NotificationPermission = .unknown

    var notificationsAllowed: Bool {
        permission == .allowed
    }

    private var worker: LiveWorker?
    private let databaseURL: URL
    private let onPass: @MainActor () -> Void

    init(databaseURL: URL, onPass: @escaping @MainActor () -> Void) {
        self.databaseURL = databaseURL
        self.onPass = onPass
        UserDefaults.standard.register(defaults: [Self.enabledKey: true, Self.thresholdKey: "critical"])
        Self.registerCategories()
        readNotificationSettings()
        // A grant made in System Settings has to show up without a restart.
        NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main)
        { [weak self] _ in
            Task { @MainActor in self?.readNotificationSettings() }
        }
    }

    static var isEnabled: Bool {
        UserDefaults.standard.bool(forKey: enabledKey)
    }

    static var threshold: Severity {
        Severity(rawValue: UserDefaults.standard.string(forKey: thresholdKey) ?? "") ?? .critical
    }

    /// Starts when the setting is on, stops when it is off; safe to call often.
    func sync() {
        if Self.isEnabled {
            start()
        } else {
            stop()
        }
    }

    /// The setting is on and this index may take live transcripts.
    static var willRun: Bool {
        isEnabled && EventStore.liveScanAllowed()
    }

    func start() {
        // Onboarding, the Settings switch and the menu bar all end up here.
        guard worker == nil, EventStore.liveScanAllowed() else { return }
        let worker = LiveWorker(databaseURL: databaseURL, threshold: Self.threshold) { [weak self] in
            Task { @MainActor in
                self?.lastPass = Date()
                self?.onPass()
            }
        }
        self.worker = worker
        isRunning = true
        requestNotifications()
        let url = databaseURL
        Task.detached(priority: .utility) {
            let started = worker.start()
            await MainActor.run { [weak self] in
                // Switched off, or on again with another threshold, during the scan:
                // the monitor no longer speaks for this worker.
                guard self?.worker === worker else { return }
                if !started {
                    self?.worker = nil
                    self?.isRunning = false
                }
                self?.lastPass = Date()
                self?.onPass()
            }
            // Behind the watcher: after an update it goes through the whole history.
            if IndexUpkeep.run(at: url) {
                await MainActor.run { [weak self] in self?.onPass() }
            }
        }
    }

    func stop() {
        worker?.stop()
        worker = nil
        isRunning = false
    }

    /// A new threshold applies from the next start.
    func restart() {
        stop()
        sync()
    }

    /// Asks once. When the answer is already on record the system does not show a
    /// prompt again, so the settings are read back instead of leaving the reader
    /// with a switch and no explanation.
    func requestNotifications() {
        UNUserNotificationCenter.current().requestAuthorization(options: [
            .alert,
            .sound,
            .badge
        ]) { [weak self] _, _ in
            Task { @MainActor in self?.readNotificationSettings() }
        }
    }

    /// The current answer, without asking for anything.
    func readNotificationSettings() {
        UNUserNotificationCenter.current().getNotificationSettings { [weak self] settings in
            let state: NotificationPermission = switch settings.authorizationStatus {
            case .authorized, .provisional, .ephemeral: .allowed
            case .denied: .denied
            default: .unknown
            }
            Task { @MainActor in self?.permission = state }
        }
    }
}

/// The part that runs off the main actor: one store connection, the rules it
/// grades with and the guard's memory of what it already reported, all
/// touched under `lock` only.
///
/// Locking: `lock` guards `store`, `guardState`, `bookmarks` and every use of the
/// database; helpers never take it, only entry points (`start`, `pass`, the
/// timer handler) do, and none calls another entry point while holding it.
private final class LiveWorker: @unchecked Sendable {
    private let databaseURL: URL
    private let threshold: Severity
    private let didPass: @Sendable () -> Void
    private var guardState: LiveGuard
    private var store: EventStore?
    /// Rebuilt when the app stores an allowance or changes a rule, so a live
    /// pass never re-grades a transcript with yesterday's rules.
    private let rules = CurrentRules()
    private let lock = NSLock()
    private let protection = ProtectionJudge()
    private let bookmarks = TranscriptBookmarks()
    /// These are guarded by `timerLock`, a leaf lock: nothing else is taken or
    /// run while it is held.
    private var watcher: TranscriptWatcher?
    /// Files that changed during the catch-up scan; nil once it is done.
    private var waiting: Set<URL>? = []
    private var summaryTimer: DispatchSourceTimer?
    private var notifier: SessionEndedNotifier?
    private var stopRequested = false
    private let timerLock = NSLock()
    /// Held by the one worker that is catching up. Taken after `lock`.
    private static let catchUp = NSLock()

    init(databaseURL: URL, threshold: Severity, didPass: @escaping @Sendable () -> Void) {
        self.databaseURL = databaseURL
        self.threshold = threshold
        self.didPass = didPass
        guardState = LiveGuard(threshold: threshold)
    }

    /// Watches, and catches the index up with a full scan. What the agents did
    /// before the start is history and never notifies; what they do during the
    /// scan, minutes long the first time, is news.
    func start() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        // False when no agent is installed yet: the timer looks again.
        let watcher = TranscriptWatcher.standard { [weak self] urls in
            self?.changed(urls)
        }
        watcher.start()
        timerLock.lock()
        let cameTooLate = stopRequested
        self.watcher = cameTooLate ? nil : watcher
        timerLock.unlock()
        guard !cameTooLate else {
            watcher.stop()
            return false
        }
        // A guard switched off and on again: its first scan may still be running,
        // and the same files are not read twice.
        Self.catchUp.lock()
        defer { Self.catchUp.unlock() }
        guard !isStopped else { return false }
        do {
            let store = try EventStore(url: databaseURL)
            let engine = try rules.engine(for: store)
            _ = try TranscriptScanner(
                store: store,
                rules: engine,
                archive: TranscriptArchive.ifEnabled(databaseURL: databaseURL, store: store),
                protection: protection,
                bookmarks: bookmarks)
                .scan(roots: ScanRoot.standard(), databases: ScanRoot.standardDatabases())
            // Settings files are checked once per full scan, never on the per-pass path.
            do {
                try AgentSettingsScan.refresh(store: store)
                _ = try ProtectionReader.refresh(
                    store: store, sessionCwds: store.projects().map(\.cwd), now: Date())
            } catch {
                NSLog("Trailwarden live guard could not check agent settings: %@", String(describing: error))
            }
            try report(guardState.newFindings(in: store).filter { $0.ts >= guardState.startedAt })
            self.store = store
            let ended = SessionEndedNotifier(
                store: store,
                isEnabled: { UserDefaults.standard.bool(forKey: LiveMonitor.sessionSummaryKey) },
                prices: { PriceTable.load().table },
                post: { Self.notify(ended: $0) })
            timerLock.lock()
            notifier = ended
            let alreadyStopped = stopRequested
            timerLock.unlock()
            if alreadyStopped {
                ended.stop()
            }
        } catch {
            NSLog("Trailwarden live guard could not start: %@", String(describing: error))
            watcher.stop()
            return false
        }
        timerLock.lock()
        let missed = waiting ?? []
        waiting = nil
        timerLock.unlock()
        if !missed.isEmpty, !isStopped {
            pass(Array(missed))
        }
        startSummaryTimer()
        return true
    }

    /// On the watcher's queue. Never waits for the catch-up scan: `stop()`, on
    /// the main thread, waits for this queue.
    private func changed(_ urls: [URL]) {
        timerLock.lock()
        let isCatchingUp = waiting != nil
        waiting?.formUnion(urls)
        timerLock.unlock()
        guard !isCatchingUp else { return }
        lock.lock()
        defer { lock.unlock() }
        pass(urls)
    }

    func stop() {
        // Without taking `lock`, which a pass may hold: after this a handler that
        // is already running posts nothing.
        timerLock.lock()
        stopRequested = true
        let watcher = watcher
        self.watcher = nil
        let timer = summaryTimer
        let ended = notifier
        summaryTimer = nil
        timerLock.unlock()
        watcher?.stop()
        ended?.stop()
        timer?.cancel()
    }

    /// A session goes quiet without writing anything, so the check cannot wait
    /// for a pass: once a minute it looks again. Called from `start()` with
    /// `lock` held, so it must not take it.
    ///
    /// The timer is made only when the worker is still running, and resumed
    /// before `timerLock` is released: libdispatch traps when a source that
    /// was never activated is released, so a `stop()` that lands during
    /// `start()` must never leave a made-but-inactive timer behind.
    private func startSummaryTimer() {
        timerLock.lock()
        defer { timerLock.unlock() }
        guard !stopRequested else { return }
        let timer = DispatchSource.makeTimerSource(queue: .global(qos: .utility))
        timer.schedule(deadline: .now() + 60, repeating: 60, leeway: .seconds(5))
        timer.setEventHandler { [weak self] in self?.summaryTick() }
        summaryTimer = timer
        timer.resume()
    }

    private func summaryTick() {
        timerLock.lock()
        let watcher = watcher
        timerLock.unlock()
        // Before `lock`: a pass on the watcher's queue may be waiting for it.
        let isNewAgent = watcher?.addNewFolders().isEmpty == false
        lock.lock()
        defer { lock.unlock() }
        if isNewAgent {
            pass(nil)
        }
        currentNotifier()?.check()
    }

    /// Set by `stop()`, which does not wait for a scan or a pass under way.
    private var isStopped: Bool {
        timerLock.lock()
        defer { timerLock.unlock() }
        return stopRequested
    }

    private func currentNotifier() -> SessionEndedNotifier? {
        timerLock.lock()
        defer { timerLock.unlock() }
        return notifier
    }

    private static func notify(ended summary: SessionEndedSummary) {
        let text = summary.text(LocalizationStore.current)
        let content = UNMutableNotificationContent()
        content.title = text.title
        content.body = text.body
        content.threadIdentifier = summary.sessionID
        content.userInfo = ["session": summary.sessionID]
        UNUserNotificationCenter.current().add(
            UNNotificationRequest(
                identifier: "ended-\(summary.sessionID)-\(Int(summary.lastEventTs?.timeIntervalSince1970 ?? 0))",
                content: content,
                trigger: nil))
    }

    /// With `lock` held. Reads the files that changed, or everything when nil.
    private func pass(_ urls: [URL]?) {
        guard let store, !isStopped else { return }
        let engine: RuleEngine
        do {
            engine = try rules.engine(for: store)
        } catch {
            NSLog("Trailwarden live guard could not load the rules: %@", String(describing: error))
            return
        }
        try? guardState.settle(in: store)
        let scanner = TranscriptScanner(
            store: store,
            rules: engine,
            archive: TranscriptArchive.ifEnabled(databaseURL: databaseURL, store: store),
            protection: protection,
            bookmarks: bookmarks)
        let roots = ScanRoot.standard()
        let databases = ScanRoot.standardDatabases()
        let stored = if let urls {
            scanner.scan(changed: urls, roots: roots, databases: databases).eventsStored
        } else {
            (try? scanner.scan(roots: roots, databases: databases).eventsStored) ?? 0
        }
        let fresh = (try? guardState.newFindings(in: store)) ?? []
        report(fresh)
        if stored > 0 || !fresh.isEmpty {
            didPass()
        }
        currentNotifier()?.check()
    }

    /// Nothing once the guard is switched off, even when a scan was still running.
    private func report(_ fresh: [Event]) {
        guard !isStopped else { return }
        for event in fresh.suffix(3) {
            Self.notify(event)
        }
        if fresh.count > 3 {
            Self.notifySummary(extra: fresh.count - 3)
        }
    }

    private static func notify(_ event: Event) {
        let alert = LiveAlert(event: event, localizer: LocalizationStore.current)
        let content = UNMutableNotificationContent()
        content.title = alert.title
        content.subtitle = alert.subtitle
        content.body = alert.body
        content.sound = event.activeRisk.contains { $0.severity == .critical } ? .default : nil
        content.threadIdentifier = event.sessionId
        var info: [String: Any] = ["event": event.id, "session": event.sessionId]
        if !alert.findingKeys.isEmpty {
            info["keys"] = alert.findingKeys
        }
        if let cwd = event.cwd, !cwd.isEmpty {
            info["cwd"] = cwd
        }
        info["explain"] = FindingExplanation.text(event: event, localizer: LocalizationStore.current)
        content.userInfo = info
        content.categoryIdentifier = info["cwd"] == nil
            ? LiveMonitor.findingNoProjectCategory : LiveMonitor.findingCategory
        let request = UNNotificationRequest(identifier: event.id, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }

    private static func notifySummary(extra: Int) {
        let content = UNMutableNotificationContent()
        content.title = "Trailwarden"
        content.body = LocalizationStore.current.format(.liveMoreFindings, extra)
        content.userInfo = ["inbox": true]
        UNUserNotificationCenter.current().add(
            UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
    }
}
