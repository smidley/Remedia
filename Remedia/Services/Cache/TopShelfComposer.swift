// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2025-2026 Bain Gurley

//
//  TopShelfComposer.swift
//  Remedia
//
//  Builds Apple TV+-style Top Shelf images in-app: downloads each item's
//  backdrop + logo, composites them, and writes the result to the App Group
//  container. The extension only reads the files.
//  Never throws; any per-item failure falls back to the plain backdrop.
//

import UIKit

enum TopShelfComposer {

    /// Returns items with `logoImageURL` / `compositeFileName` populated where a
    /// composite was produced. Prunes composite files to the current set.
    @MainActor
    static func composite(items: [TopShelfItem]) async -> [TopShelfItem] {
        // One run at a time, in call order: a prune never sees another run's files.
        let previous = inFlight
        let task = Task { @MainActor in
            _ = await previous?.value
            return await run(items: items)
        }
        inFlight = task
        return await task.value
    }

    @MainActor private static var inFlight: Task<[TopShelfItem], Never>?

    // Remedia: Vision and JPEG encoding run on a serial queue of their own, where they used to run in a detached
    // task, so they do not occupy the cooperative pool while Home is loading.
    nonisolated private static let artworkQueue = DispatchQueue(label: "remedia.top-shelf-composer", qos: .utility)

    private nonisolated static func encodedComposite(backdrop: UIImage, logo: UIImage) async -> Data? {
        await withCheckedContinuation { continuation in
            artworkQueue.async {
                let image = TopShelfImageCompositor.compose(backdrop: backdrop, logo: logo)
                continuation.resume(returning: image.jpegData(compressionQuality: 0.9))
            }
        }
    }

    @MainActor
    private static func run(items: [TopShelfItem]) async -> [TopShelfItem] {
        var result: [TopShelfItem] = []
        var keptFiles: Set<String> = []

        for item in items {
            // A server's items arrive with their logo.
            let logoURLString = item.logoImageURL
            var compositeFileName: String? = nil

            // Compose only when we have both a backdrop and a logo, and only
            //    when this item's file is not already there. Off the main thread:
            //    the compositor analyses the backdrop.
            let backdropURLString = item.wideImageURL.isEmpty ? item.imageURL : item.wideImageURL
            // Remedia: only the Full Screen style shows these pictures, so the Cards style makes none, and the prune below clears those made before.
            if !logoURLString.isEmpty, TopShelfCache.shared.fullScreen {
                let fileName = TopShelfImageCompositor.fileName(
                    ratingKey: item.ratingKey, backdropURL: backdropURLString, logoURL: logoURLString)
                if let url = TopShelfCache.shared.compositeFileURL(fileName: fileName),
                   FileManager.default.fileExists(atPath: url.path) {
                    compositeFileName = fileName
                } else if let backdropURL = URL(string: backdropURLString),
                          let logoURL = URL(string: logoURLString),
                          let backdrop = await ImageCacheManager.shared.image(for: backdropURL, quality: .full),
                          let logo = await ImageCacheManager.shared.image(for: logoURL, quality: .full),
                          let data = await encodedComposite(backdrop: backdrop, logo: logo),  // Remedia: on the artwork queue.
                          TopShelfCache.shared.writeComposite(data, fileName: fileName) {
                    compositeFileName = fileName
                }
                if let compositeFileName { keptFiles.insert(compositeFileName) }
            }

            result.append(TopShelfItem(
                ratingKey: item.ratingKey,
                title: item.title,
                subtitle: item.subtitle,
                imageURL: item.imageURL,
                wideImageURL: item.wideImageURL,
                logoImageURL: logoURLString,
                compositeFileName: compositeFileName,
                progress: item.progress,
                type: item.type,
                lastWatched: item.lastWatched,
                serverIdentifier: item.serverIdentifier
            ))
        }

        // Prune any composite files not in the current set.
        TopShelfCache.shared.pruneComposites(keeping: keptFiles)
        return result
    }
}
