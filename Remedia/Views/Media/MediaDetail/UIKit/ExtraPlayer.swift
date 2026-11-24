// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2025-2026 Bain Gurley

//  Plays a trailer or extra from any detail surface (the carousel's expanded detail, the
//  episode page, the season page).

import UIKit
import os.log

private let extraPlayerLog = Logger(subsystem: "com.smidley.remedia", category: "ExtraPlayer")

@MainActor
enum ExtraPlayer {

    /// Plays a trailer or extra: an internet trailer in the YouTube app, any other a library
    /// item of its own provider.
    static func play(_ trailer: BelowFoldTrailer, from presenter: UIViewController) {
        if let videoID = trailer.youTubeVideoID {
            confirmYouTube(videoID, from: presenter)
            return
        }
        guard let provider = MediaProviderRegistry.shared.provider(for: trailer.providerID) else {
            extraPlayerLog.error("extra play: no server")
            return
        }
        playProviderExtra(MediaItemRef(providerID: trailer.providerID, itemID: trailer.playbackKey ?? trailer.id),
                          provider: provider, from: presenter)
    }

    /// An internet trailer plays in the YouTube app, after a confirm.
    private static func confirmYouTube(_ videoID: String, from presenter: UIViewController) {
        presenter.present(ConfirmationPopupViewController(
            title: String(localized: "Open in YouTube"),
            message: String(localized: "This trailer plays in the YouTube app."),
            confirmTitle: String(localized: "Open in YouTube"),
            onConfirm: {
                guard let url = YouTubeTrailer.appURL(videoID: videoID) else { return }
                UIApplication.shared.open(url) { opened in
                    guard !opened else { return }
                    presenter.present(ConfirmationPopupViewController(
                        title: String(localized: "YouTube Isn't Installed"),
                        message: String(localized: "Install YouTube from the App Store to watch this trailer."),
                        confirmTitle: String(localized: "OK"), cancelTitle: nil, onConfirm: {}), animated: true)
                }
            }), animated: true)
    }

    private static func playProviderExtra(_ ref: MediaItemRef, provider: any MediaProvider, from presenter: UIViewController) {
        Task { [weak presenter] in
            do {
                let detail = try await provider.fullDetail(for: ref)
                guard let presenter else { return }
                ProviderPlayer.play(detail.item, fromBeginning: false, from: presenter, onDismiss: nil)
            } catch {
                extraPlayerLog.error("extra play: \(error.localizedDescription, privacy: .public)")
            }
        }
    }
}
