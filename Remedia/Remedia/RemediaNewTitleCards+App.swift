// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaNewTitleCards+App.swift
//  Remedia
//
//  The Apple TV's own cards for a title added while the app is open (`RemediaNewTitleCards`): the
//  libraries the sidebar shows, a card asked for when a look may be taken, and shown by the
//  app's presenter in a window of its own (`RemediaNewTitleCardPresenter`).
//

import UIKit

extension RemediaNewTitleCards {
    static let shared: RemediaNewTitleCards = {
        let cards = RemediaNewTitleCards()
        cards.libraries = { RemediaNetworkCatalog.libraries(ServerDataStore.shared.visibleLibraries, of: $0) }
        cards.inFront = { UIApplication.shared.applicationState != .background }
        cards.mayShow = { RemediaNewTitlesLook.shared.mayLook() }
        cards.present = { RemediaNewTitleCardPresenter.shared.show($0) }
        cards.clear = { RemediaNewTitleCardPresenter.shared.clear() }
        return cards
    }()
}
