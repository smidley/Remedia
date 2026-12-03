// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2025-2026 Bain Gurley

//
//  ProviderPlayer.swift
//  Remedia
//
//  The tvOS play entry point: every surface's Play routes its item here.
//

import UIKit

enum ProviderPlayer {
    /// True while a play is preparing. A second press in that window is
    /// ignored, so one press presents one player.
    @MainActor private(set) static var isStarting = false

    /// Claims the start, or returns false when one is already preparing.
    @MainActor static func claimStart() -> Bool {
        guard !isStarting else { return false }
        isStarting = true
        return true
    }

    @MainActor static func finishStart() { isStarting = false }

    /// Where playback starts: the server's resume point unless the user
    /// chose the beginning. Zero means no resume point.
    static func startOffset(detailOffset: TimeInterval, fromBeginning: Bool) -> TimeInterval? {
        ProviderPlayback.startOffset(detailOffset: detailOffset, fromBeginning: fromBeginning)
    }

    /// Play `item` from its own provider. A show or a season resolves to the
    /// episode Play means first. `playQueue`
    /// is the playlist `item` starts.
    @MainActor
    static func play(_ item: MediaItem, fromBeginning: Bool, sourceID: String? = nil,
                     playQueue: PlayQueue<PlaylistEntry>? = nil, explicitStartOffset: TimeInterval? = nil,
                     from presenter: UIViewController, onDismiss: (() -> Void)?,
                     onFailedToStart: (() -> Void)? = nil) {
        guard let provider = MediaProviderRegistry.shared.provider(for: item.ref.providerID) else {
            presentError(MediaProviderError.notFound, from: presenter)
            onFailedToStart?()
            return
        }
        guard claimStart() else { onFailedToStart?(); return }
        PerfPlayStart.begin()   // Remedia: the PlayToFirstFrame interval, closed at the first frame or a failed start
        Task { @MainActor in
            defer { finishStart() }
            var target = item
            var explicitStartOffset = explicitStartOffset
            if item.kind == .show || item.kind == .season {
                target = await EpisodePicker.resolvePlayTarget(for: item, provider: provider) ?? item
                explicitStartOffset = nil  // an offset names a time in one title, not in a show
            }
            // The loading screen's art, fetched while the stream is resolved.
            // Remedia: and not waited for. The player opens with what has come by then, and the rest joins it.
            let loadingImages = RemediaLoadingArt(for: target.heroBackdropRequest())
            // Remedia: a film of a collection starts with that collection's films as its list, so Up Next offers the next one.
            let remediaQueue = RemediaCollectionQueue.finding(startingAt: target, given: playQueue, provider: provider)
            // Remedia: a film in named cuts plays the cut that was asked for from that cut's own point, and with none
            // asked for, the cut that was left part way (`RemediaCuts.start`). Any other title is as it was asked.
            let cut = await RemediaCuts.start(of: target, asked: sourceID, fromBeginning: fromBeginning, provider: provider)
            explicitStartOffset = explicitStartOffset ?? cut.offset
            do {
                let playback = try await ProviderPlayback.prepare(
                    item: target, provider: provider, version: cut.sourceID.map(VersionChoice.source) ?? .best,   // Remedia
                    fromBeginning: cut.fromBeginning, explicitStartOffset: explicitStartOffset, awaitingExtras: false)   // Remedia
                let (art, thumb) = loadingImages.inHand   // Remedia: what has come by now, not awaited
                let viewModel = UniversalPlayerViewModel(
                    providerPlayback: playback,
                    startOffset: explicitStartOffset ?? startOffset(detailOffset: playback.detail.item.userState.viewOffset,
                                                                   fromBeginning: cut.fromBeginning),   // Remedia
                    playQueue: await RemediaCollectionQueue.settled(remediaQueue),   // Remedia: found beside the stream, and waited for a moment at most
                    loadingArtImage: art,
                    loadingThumbImage: thumb,
                    preferredMediaID: cut.sourceID)   // Remedia
                loadingImages.join(viewModel)   // Remedia
                PlayerPresenter.present(viewModel: viewModel, from: presenter, onDismiss: onDismiss)
            } catch {
                presentError(error, from: presenter)
                onFailedToStart?()
            }
        }
    }

    /// What the error popup says for a failed start.
    static func errorMessage(for error: Error) -> String {
        switch error as? MediaProviderError {
        case .transcodeRequired: String(localized: "This server can't stream this title to Apple TV.")
        case .unreachable: String(localized: "Couldn't reach the server.")
        case .unauthorized: String(localized: "The server didn't accept your sign-in.")
        default: String(localized: "Something went wrong starting playback.")
        }
    }

    @MainActor
    static func presentError(_ error: Error, from presenter: UIViewController) {
        PerfPlayStart.end("failed")   // Remedia: closes the PlayToFirstFrame interval of a start that failed
        RemediaPlayCarry.failed()   // Remedia: a start that failed takes the picture off the page Play was pressed on, whose words and buttons are as they were
        let popup = ConfirmationPopupViewController(
            title: String(localized: "Couldn't Play"), message: errorMessage(for: error),
            confirmTitle: String(localized: "OK"), cancelTitle: nil, onConfirm: {})
        presenter.topmostPresented.present(popup, animated: true)
    }
}
