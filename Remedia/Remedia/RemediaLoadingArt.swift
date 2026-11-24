// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaLoadingArt.swift
//  Remedia
//
//  The pictures of a title's loading screen: fetched beside its stream, and never waited for.
//
//  Before, Play fetched the loading screen's backdrop while the stream was resolved, and then
//  waited for it before it presented the player. The backdrop is asked for at full size, which is
//  the file as the server has it, so on a server slow to send a picture nothing was on screen for
//  that long after Play: from Continue Watching and Top Shelf most of all, where no page has
//  loaded the picture before. The player now opens with whatever has come by the time its
//  stream is ready (a picture the image cache holds has), and a backdrop that comes later
//  joins the loading screen while it is still up.
//

import SwiftUI
import UIKit

@MainActor
final class RemediaLoadingArt {
    private let fetch: Task<(UIImage?, UIImage?), Never>
    /// The backdrop and the thumbnail if they have come by now, without waiting: what a player opens with.
    private(set) var inHand: (UIImage?, UIImage?) = (nil, nil)

    /// Starts the fetch, as `HeroBackdropResolver` makes it: one download and one decode for each picture.
    init(for request: HeroBackdropRequest) {
        let fetch = Task { await HeroBackdropResolver.shared.playerLoadingImages(for: request) }
        self.fetch = fetch
        Task { inHand = await fetch.value }
    }

    /// Hands `player` its backdrop when it comes, if the player opened without one. The loading
    /// screen fades it in, in `RemediaMotion`'s time; with Reduce Motion on it is simply there.
    /// Not decided by `inHand`: the player is made a moment after `inHand` was read for it, and
    /// a backdrop that came in that moment is in hand here and not in the player.
    func join(_ player: UniversalPlayerViewModel) {
        Task { [fetch, weak player] in
            let art = await fetch.value.0
            withAnimation(UIAccessibility.isReduceMotionEnabled ? nil : .easeOut(duration: RemediaMotion.settle)) {
                player?.remediaLoadingArt(arrived: art)
            }
        }
    }
}
