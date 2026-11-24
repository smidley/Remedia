// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//  One build in flight for each Continue Watching card.

import UIKit
import os

/// A Continue Watching card is asked for from several places in the same moment: the cell that
/// shows it, and each cell before it, which warms the cards after itself. Each request used to
/// build the card for itself, and on the main thread up to its first wait, where a card kept on
/// disk was read and decoded. Here a card has one build in flight, off the caller's thread, and
/// everyone who asks meanwhile waits for that one.
nonisolated enum RemediaCardBuilds {
    private static let inFlight = OSAllocatedUnfairLock(initialState: [String: Task<UIImage?, Never>]())

    /// What `build` makes for `key`. A build is not stopped when one of those waiting for it is
    /// cancelled: the others still want the card, and Home warms these cards ahead of need.
    static func one(for key: String, build: @escaping @Sendable () async -> UIImage?) async -> UIImage? {
        let task = inFlight.withLock { builds in
            if let task = builds[key] { return task }
            let task = Task.detached(priority: .userInitiated) { () -> UIImage? in
                // An ended build makes way: the card is in the cache by now, and one that failed is tried again.
                defer { inFlight.withLock { $0[key] = nil } }
                return await build()
            }
            builds[key] = task
            return task
        }
        return await task.value
    }
}
