// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import Foundation

/// `map` on all processor cores, for work that is pure and heavy enough.
enum ParallelMap {
    /// The results in the order of `items`. Fewer items than one `chunk` run
    /// where they are. `progress` gets the number of items done so far: one call
    /// at a time, always rising, from any thread.
    static func map<Item: Sendable, Output: Sendable>(
        _ items: [Item],
        chunk size: Int,
        progress: (@Sendable (Int) -> Void)? = nil,
        _ transform: @Sendable (Item) -> Output) -> [Output]
    {
        guard items.count > size else {
            let result = items.map(transform)
            progress?(items.count)
            return result
        }
        let chunks = (items.count + size - 1) / size
        let results = Results<Output>(count: chunks)
        DispatchQueue.concurrentPerform(iterations: chunks) { index in
            let range = index * size ..< min(items.count, (index + 1) * size)
            // Foundation leaves autoreleased objects behind; without a pool of its
            // own each thread would keep them until the last chunk.
            let part = autoreleasepool { items[range].map(transform) }
            results.store(part, at: index, progress: progress)
        }
        return results.joined()
    }

    private final class Results<Output: Sendable>: @unchecked Sendable {
        private let lock = NSLock()
        private var chunks: [[Output]]
        private var done = 0

        init(count: Int) {
            chunks = Array(repeating: [], count: count)
        }

        func store(_ part: [Output], at index: Int, progress: (@Sendable (Int) -> Void)?) {
            lock.withLock {
                chunks[index] = part
                done += part.count
                progress?(done)
            }
        }

        func joined() -> [Output] {
            lock.withLock { Array(chunks.joined()) }
        }
    }
}
