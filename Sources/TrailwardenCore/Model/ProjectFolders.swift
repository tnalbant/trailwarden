// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import Foundation

/// Which project a session's work belongs to.
///
/// Claude Code writes the folder the shell stands in on every line, so an agent
/// that ran `cd Sources` used to make "Sources" a project of its own. The project
/// is the folder the session was started in; a folder below it, a temporary one
/// or one of its worktrees is the same project. A session started in the home
/// folder says nothing with that, so there the folder it went to counts.
public struct ProjectFolders: Sendable {
    private let started: [String: String]
    /// Every folder a session was started in, the broad ones left out.
    private let known: Set<String>
    private let broad: Set<String>
    /// Scratch space: nobody's project.
    private let passing: [String]

    public init(sessionFolders: [String: String] = [:], home: String = NSHomeDirectory()) {
        passing = ["/tmp/", "/private/tmp/", "/var/folders/", "/private/var/folders/", home + "/Library/"]
        var broad: Set = ["/", "/Users", "/Applications", "/Volumes", "/tmp", "/private/tmp", home]
        for name in ["Desktop", "Documents", "Downloads"] {
            broad.insert(home + "/" + name)
        }
        self.broad = broad
        started = sessionFolders.compactMapValues(Self.clean)
        known = Set(started.values).subtracting(broad)
    }

    public init(store: EventStore, home: String = NSHomeDirectory()) throws {
        try self.init(
            sessionFolders: Dictionary(
                store.sessions().compactMap { session in session.cwd.map { (session.id, $0) } },
                uniquingKeysWith: { first, _ in first }),
            home: home)
    }

    /// The project folder, or `nil` when neither the session nor the event names one.
    public func project(session: String, cwd: String?) -> String? {
        let folder = cwd.flatMap(Self.clean)
        guard let start = started[session] else { return folder.map { nearestKnown($0) ?? $0 } }
        guard let folder, folder != start else { return start }
        if broad.contains(start) {
            return broad.contains(folder) || isPassing(folder) ? start : nearestKnown(folder) ?? folder
        }
        if folder.hasPrefix(start + "/") || broad.contains(folder) || isPassing(folder) {
            return start
        }
        return nearestKnown(folder) ?? folder
    }

    /// What a list calls these folders: the last part of the path, "~" for the
    /// home folder, and the folder above as well where two would read the same.
    public static func labels(for folders: [String], home: String = NSHomeDirectory()) -> [String: String] {
        func label(_ folder: String, parts count: Int) -> String {
            guard folder != home else { return "~" }
            let path = folder.hasPrefix(home + "/") ? "~" + folder.dropFirst(home.count) : folder
            let parts = path.split(separator: "/")
            return parts.isEmpty ? path : parts.suffix(count).joined(separator: "/")
        }
        let short = Dictionary(grouping: Set(folders)) { label($0, parts: 1) }
        var result: [String: String] = [:]
        for (name, same) in short {
            for folder in same {
                result[folder] = same.count == 1 ? name : label(folder, parts: 2)
            }
        }
        return result
    }

    /// The folder itself or the closest one above it that a session was started in.
    private func nearestKnown(_ folder: String) -> String? {
        var path = folder
        while path.count > 1 {
            if known.contains(path) {
                return path
            }
            path = (path as NSString).deletingLastPathComponent
        }
        return nil
    }

    private func isPassing(_ folder: String) -> Bool {
        passing.contains { folder.hasPrefix($0) }
    }

    private static func clean(_ path: String) -> String? {
        var path = path
        if let worktree = path.range(of: "/.claude/worktrees/") {
            path = String(path[..<worktree.lowerBound])
        }
        while path.count > 1, path.hasSuffix("/") {
            path.removeLast()
        }
        return path.isEmpty ? nil : path
    }
}
