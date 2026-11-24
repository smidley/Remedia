// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2026 Bain Gurley

import Foundation

/// The iOS and Mac artwork loaders' cache.
nonisolated enum ArtworkRequest {
    /// A small memory tier (the loaders hold decoded images) and a real disk tier.
    static func makeCache() -> URLCache {
        let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
            .appendingPathComponent("ArtworkURLCache", isDirectory: true)
        return URLCache(memoryCapacity: 8 * 1024 * 1024, diskCapacity: 256 * 1024 * 1024, directory: dir)
    }
}
