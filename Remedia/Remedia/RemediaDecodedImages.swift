// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaDecodedImages.swift
//  Remedia
//
//  The image cache's decoded pictures, kept by tier. The cache used to keep every tier in one
//  NSCache of 100 pictures and 400 MB, so a dozen 4K backdrops (about 33 MB each) pushed a screen
//  of posters out, and their rows came back as placeholders. Posters, backdrops and channel logos
//  each have a cache of their own here; backdrops are trimmed while a video plays, and all three
//  are emptied on a memory warning. `ImageCacheManager` holds one, behind lines marked `// Remedia:`.
//

import UIKit

/// NSCache handles concurrent reads, writes and eviction. Only player visibility is main-actor state.
nonisolated final class RemediaDecodedImages: @unchecked Sendable {
    private let thumbnails = RemediaDecodedImages.makeCache(count: 256, megabytes: 224)
    // The bytes cap the backdrops (four 4K ones fill 144 MB); the count only keeps small pictures at
    // the full tier, such as Top Shelf's card pictures, from pushing the hero's next page out.
    private static let browsingBackdropCount = 16
    private static let browsingBackdropMegabytes = 144
    private let backdrops = RemediaDecodedImages.makeCache(
        count: browsingBackdropCount, megabytes: browsingBackdropMegabytes
    )
    private let logos = RemediaDecodedImages.makeCache(count: 512, megabytes: 16)
    @MainActor private var visiblePlayers: Set<ObjectIdentifier> = []

    private static func makeCache(count: Int, megabytes: Int) -> NSCache<NSString, UIImage> {
        let cache = NSCache<NSString, UIImage>()
        cache.countLimit = count
        cache.totalCostLimit = megabytes << 20
        return cache
    }

    subscript(quality: ImageQuality) -> NSCache<NSString, UIImage> {
        switch quality {
        case .thumb: thumbnails
        case .full: backdrops
        case .logo: logos
        }
    }

    func removeAll() {
        for quality in ImageQuality.allCases { self[quality].removeAllObjects() }
    }

    func remove(key: NSString) {
        for quality in ImageQuality.allCases { self[quality].removeObject(forKey: key) }
    }

    @MainActor
    func setPlayer(_ player: UIViewController, visible: Bool) {
        let wasPlaying = !visiblePlayers.isEmpty
        let id = ObjectIdentifier(player)
        if visible {
            visiblePlayers.insert(id)
        } else {
            visiblePlayers.remove(id)
        }
        let isPlaying = !visiblePlayers.isEmpty
        guard isPlaying != wasPlaying else { return }
        backdrops.countLimit = isPlaying ? 2 : Self.browsingBackdropCount
        backdrops.totalCostLimit = (isPlaying ? 48 : Self.browsingBackdropMegabytes) << 20
        if isPlaying { backdrops.removeAllObjects() }
    }
}
