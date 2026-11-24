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
}
