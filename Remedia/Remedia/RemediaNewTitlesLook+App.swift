// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaNewTitlesLook+App.swift
//  Remedia
//
//  The Apple TV's own look for a title added while the app is open (`RemediaNewTitlesLook`): a
//  moment for one is the app in front, nobody asked who is watching and no player on screen; the
//  rows are read again by `ServerDataStore`, and what the server holds is told to the cards.
//

import UIKit

extension RemediaNewTitlesLook {
    static let shared: RemediaNewTitlesLook = {
        let look = RemediaNewTitlesLook()
        look.tell = { RemediaNewTitleCards.shared.heard($0, from: $1) }
        look.forgot = { RemediaNewTitleCards.shared.forget() }
        look.rowsFailed = { ServerDataStore.shared.remediaFailure != nil }
        look.readAgain = { ServerDataStore.shared.reload() }
        look.mayLook = {
            RemediaNewTitlesLook.mayLook(inFront: UIApplication.shared.applicationState == .active,
                                         asking: RemediaProfileGate.shared.isUp,
                                         playing: RemediaNewTitlesLook.playerIsUp(over: RemediaNewTitlesLook.appsPage()))
        }
        return look
    }()

    /// Whether a film, an episode, a channel or multiview is on screen: the page on top of
    /// `root`'s is a player, or stands over one. The players are the ones a held Play/Pause
    /// leaves alone, so a new player is named once, there.
    static func playerIsUp(over root: UIViewController?) -> Bool {
        var top = root
        while let over = top?.presentedViewController { top = over }
        var reached: UIResponder? = top
        while let here = reached {
            if RemediaProfileHold.players.contains(where: { here.isKind(of: $0) }) { return true }
            reached = here.next
        }
        return false
    }

    /// The root page of the app's own window. Who's Watching and the launch film are windows
    /// above it.
    static func appsPage() -> UIViewController? {
        UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
            .first { $0.windowLevel == .normal }?.rootViewController
    }
}
