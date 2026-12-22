// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import Foundation

/// Reads small settings files without letting macOS hold the caller.
///
/// The first time an app opens a file in Desktop, Documents or Downloads, macOS
/// asks the person, and `open` does not return before they answer. A project
/// kept there must not stop the scan and the live guard for that long, so a file
/// that does not open in time is left for a later pass.
final class PatientReader: @unchecked Sendable {
    enum Answer: Equatable {
        case content(Data)
        /// Not there, or not allowed.
        case unreadable
        /// Nobody knows yet: macOS is still asking, or the disk is not answering.
        case waiting
    }

    static let shared = PatientReader()

    private final class Request: @unchecked Sendable {
        var answer: Answer?
        var isLate = false
        let done = DispatchSemaphore(value: 0)
    }

    private let patience: TimeInterval
    private let home: String
    private let load: @Sendable (URL) -> Data?
    private let lock = NSLock()
    /// Folders with a read that has not come back. Another file under the same
    /// permission would only wait as well.
    private var late: [String: Int] = [:]

    init(
        patience: TimeInterval = 2,
        home: URL = FileManager.default.homeDirectoryForCurrentUser,
        load: @escaping @Sendable (URL) -> Data? = { try? Data(contentsOf: $0, options: .mappedIfSafe) })
    {
        self.patience = patience
        self.home = home.path
        self.load = load
    }

    func read(_ file: URL) -> Answer {
        let folder = permissionFolder(of: file)
        if lock.withLock({ late[folder] != nil }) {
            return .waiting
        }
        let request = Request()
        Thread.detachNewThread { [self] in
            let data = load(file)
            lock.withLock {
                request.answer = data.map(Answer.content) ?? .unreadable
                if request.isLate {
                    late[folder, default: 1] -= 1
                    if late[folder] == 0 {
                        late[folder] = nil
                    }
                }
            }
            request.done.signal()
        }
        _ = request.done.wait(timeout: .now() + patience)
        return lock.withLock {
            if let answer = request.answer {
                return answer
            }
            request.isLate = true
            late[folder, default: 0] += 1
            return .waiting
        }
    }

    /// What one answer covers: a folder of the home folder, a volume, else the
    /// file's own folder.
    private func permissionFolder(of file: URL) -> String {
        let parts = file.standardizedFileURL.pathComponents
        if file.path.hasPrefix(home + "/") {
            return parts.prefix(URL(fileURLWithPath: home).pathComponents.count + 1).joined(separator: "/")
        }
        if parts.count > 3, parts[1] == "Volumes" {
            return parts.prefix(3).joined(separator: "/")
        }
        return file.deletingLastPathComponent().path
    }
}
