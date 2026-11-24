// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2025-2026 Bain Gurley

//
//  PlayerPresenter.swift
//  Remedia
//
//  Single source of truth for building the playback presentation host.
//  Aether is the only VOD engine; every VOD session presents through
//  PlayerContainerViewController.
//

import SwiftUI
import UIKit

@MainActor
enum PlayerPresenter {

    /// Build the UIViewController to present for the given playback session.
    static func makeViewController(
        viewModel: UniversalPlayerViewModel,
        onDismiss: (() -> Void)? = nil
    ) -> UIViewController {
        let inputCoordinator = PlaybackInputCoordinator()
        let playerView = UniversalPlayerView(
            viewModel: viewModel,
            inputCoordinator: inputCoordinator
        )
        let vc = PlayerContainerViewController(
            rootView: playerView,
            viewModel: viewModel,
            inputCoordinator: inputCoordinator
        )
        vc.onDismiss = onDismiss
        return vc
    }

    /// Present a playback session, walking to whatever is actually on screen
    /// above `presenter`. Every VOD play path goes through here.
    @discardableResult
    static func present(
        viewModel: UniversalPlayerViewModel,
        from presenter: UIViewController,
        animated: Bool = true,
        onDismiss: (() -> Void)? = nil
    ) -> Bool {
        let vc = makeViewController(viewModel: viewModel, onDismiss: onDismiss)
        // Remedia: a page that stands under its own picture while its title starts hands the player that picture.
        RemediaPlayCarry.hand(to: viewModel, over: presenter.topmostPresented)
        presenter.topmostPresented.present(vc, animated: animated)
        return true
    }
}
