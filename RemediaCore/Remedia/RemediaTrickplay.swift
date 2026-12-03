// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaTrickplay.swift
//  Remedia
//
//  A Jellyfin title's trickplay sheets, as Remedia fetches them: the pictures the server cut
//  ahead of time, which the player shows over the bar while scrubbing.
//
//  Two things differ from the inherited `JellyfinTrickplayPreviews`, which is left as it is.
//
//  A sheet is downloaded once. That actor waits on the download, and while it waits every
//  other picture wanted from that sheet starts a download of its own. Measured on 2026-11-13
//  against a Jellyfin 12.4.0 whose sheets took two seconds: one three-second hold of the remote
//  downloaded the same 1.2 MB sheet 32 times, and each copy is decoded whole (about 23 MB).
//
//  And the pictures are the playing version's own. A title with two versions lists its pictures
//  by version. The inherited code took the only list there was for whichever version played, then
//  asked for that version's sheet, which the server does not have: 67 requests answered 404 in
//  one six-second scrub, each before the engine's own frame.
//

import CoreGraphics
import Foundation
import ImageIO

extension JFTrickplayItem {
    /// The pictures of the version that plays: its own list, never another version's. With no
    /// version named, the title's only list.
    func remediaWidths(forSource sourceID: String?) -> [String: JFTrickplayInfo]? {
        guard let sourceID else { return widths(forSource: nil) }
        return trickplay?[sourceID]
    }
}

/// Crops pictures out of a title's sheets and keeps the few most recent in memory. Dropping the
/// object releases them.
actor RemediaTrickplaySheets: ScrubPreviewSource {
    /// How the server cut this title: what the log says of it.
    nonisolated let info: JFTrickplayInfo
    private let fetchSheet: @Sendable (Int) async -> Data?
    private var sheets: [(index: Int, image: CGImage)] = []
    private var underway: [Int: Task<CGImage?, Never>] = [:]
    /// Sheets the server did not give. They are not asked for again while the title plays: the
    /// engine's frames stand in, and a server that has lost its files is not asked ten times a second.
    private var missing: Set<Int> = []
    /// A 320-wide sheet of a hundred pictures is about 23 MB once decoded.
    nonisolated private static let kept = 3

    init(info: JFTrickplayInfo, fetchSheet: @escaping @Sendable (Int) async -> Data?) {
        self.info = info
        self.fetchSheet = fetchSheet
    }

    func image(at seconds: Double) async -> CGImage? {
        let spot = info.locate(seconds)
        return await sheet(spot.sheet)?.cropping(to: spot.crop)
    }

    /// Whether a sheet is no larger than the server said a sheet is, read from its header before it
    /// is decoded: a sheet is decoded whole, and a larger one is not a sheet of this title.
    nonisolated static func fits(_ source: CGImageSource, within largest: (width: Int, height: Int)) -> Bool {
        guard let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int else { return false }
        return width <= largest.width && height <= largest.height
    }

    private func sheet(_ index: Int) async -> CGImage? {
        if let hit = sheets.firstIndex(where: { $0.index == index }) {
            let found = sheets.remove(at: hit)
            sheets.append(found)
            return found.image
        }
        if missing.contains(index) { return nil }
        // Whoever else wants this sheet waits for the one download.
        if let download = underway[index] { return await download.value }
        let fetchSheet = fetchSheet
        let largest = (width: info.width * info.tileWidth, height: info.height * info.tileHeight)
        // Its own task, so a scrub that ends does not end the download: the sheet is kept for the next.
        let download = Task.detached(priority: .userInitiated) { () -> CGImage? in
            guard let data = await fetchSheet(index),
                  let source = CGImageSourceCreateWithData(data as CFData, nil),
                  Self.fits(source, within: largest) else { return nil }
            // Decoded once here, so each crop doesn't decode the whole sheet again.
            return CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
        }
        underway[index] = download
        let image = await download.value
        underway[index] = nil
        guard let image else {
            missing.insert(index)
            return nil
        }
        sheets.append((index, image))
        if sheets.count > Self.kept { sheets.removeFirst() }
        return image
    }
}
