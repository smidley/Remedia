// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaLibassBuild.swift
//  Remedia
//
//  An ASS/SSA track's libass is built off the main thread. A build makes a library, a renderer
//  and a font list and adds the file's fonts, and
//  `ASSOverlayView` made one on the main thread whenever its track was set.
//

import Foundation
import os

extension LibassRenderer {
    /// Told, on the thread that built it, the header each renderer was built for. For tests.
    nonisolated static let whenBuilt = OSAllocatedUnfairLock<(@Sendable (String) -> Void)?>(initialState: nil)

    /// A renderer for `header` and `fonts`, built on a global queue: blocking C work, so a dispatch
    /// queue and never the Swift pool. Its handles are made there and used only on the renderer's
    /// own queue afterwards, never on two threads at once, which is all libass asks.
    nonisolated static func built(header: String, fonts: [Font]) async -> LibassRenderer? {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let renderer = LibassRenderer(header: header, fonts: fonts)
                whenBuilt.withLock { $0 }?(header)
                continuation.resume(returning: renderer)
            }
        }
    }

    /// The most fonts a track hands libass, and the most bytes in all and for one font. libass keeps
    /// a copy of each, and takes its length as a 32-bit count. A file's fonts are a few, rarely past
    /// fifty, and a large CJK face is about 20 MB.
    nonisolated static let fontCount = 256
    nonisolated static let fontBytes = 256 << 20
    nonisolated static let oneFontBytes = 64 << 20

    /// The fonts in the file's order, without a font past `oneFontBytes` and without whatever would
    /// pass `fontCount` or `fontBytes`. A smaller font after one that did not fit still comes.
    nonisolated static func capped(_ fonts: [Font]) -> [Font] {
        var kept: [Font] = []
        var bytes = 0
        for font in fonts where kept.count < fontCount {
            let size = font.data.count
            guard size <= oneFontBytes, bytes + size <= fontBytes else { continue }
            kept.append(font)
            bytes += size
        }
        return kept
    }
}
