// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import Foundation
import TrailwardenCore

/// The state behind the ⌘K palette: what was typed, the sessions that match and
/// which row is highlighted.
///
/// Typing waits 200 ms, then the query runs off the main thread (the 0.3
/// pattern: detached work, results published here) so a long index never stalls
/// the field. An empty or blank input searches nothing and shows the syntax hint.
@MainActor
final class SearchModel: ObservableObject {
    static let debounce = Duration.milliseconds(200)
    static let resultLimit = 30

    @Published var input = "" {
        didSet {
            guard input != oldValue else { return }
            schedule()
        }
    }

    @Published private(set) var hits: [SessionHit] = []
    @Published private(set) var isSearching = false
    @Published private(set) var errorMessage: String?
    @Published var selection = 0

    private let databaseURL: URL
    private var task: Task<Void, Never>?
    private var generation = 0

    init(databaseURL: URL) {
        self.databaseURL = databaseURL
    }

    /// True once a search has something to say about the current input.
    var hasQuery: Bool {
        !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var selectedHit: SessionHit? {
        hits.indices.contains(selection) ? hits[selection] : nil
    }

    func moveSelection(by delta: Int) {
        guard !hits.isEmpty else { return }
        selection = min(max(selection + delta, 0), hits.count - 1)
    }

    private func schedule() {
        task?.cancel()
        generation += 1
        let current = generation
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            hits = []
            selection = 0
            isSearching = false
            errorMessage = nil
            return
        }
        isSearching = true
        let url = databaseURL
        let limit = Self.resultLimit
        task = Task { [weak self] in
            try? await Task.sleep(for: Self.debounce)
            guard !Task.isCancelled else { return }
            let outcome = await Task.detached(priority: .userInitiated) {
                Result {
                    let store = try EventStore(url: url)
                    let query = SearchQuery.parse(text, now: Date(), calendar: .current)
                    return try SessionSearch.search(query, in: store, limit: limit)
                }
            }.value
            guard let self, !Task.isCancelled, generation == current else { return }
            switch outcome {
            case let .success(found):
                hits = found
                errorMessage = nil
            case let .failure(error):
                hits = []
                errorMessage = TechnicalDetails.errorText(error)
            }
            selection = 0
            isSearching = false
        }
    }
}
