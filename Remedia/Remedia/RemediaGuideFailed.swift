// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaGuideFailed.swift
//  Remedia
//
//  What the Guide shows when it has no channel to list because the load of the channels failed.
//  The Guide shows a spinner whenever its list is empty, loading or not, so after
//  a first load that failed the spinner never ended: nothing said the load had failed, and nothing
//  on the page asked again.
//
//  It is the app's own card for a page that could not be loaded (`HomeStateView`), as Music shows
//  it: "Unable to Load", a line, and Try Again. Every word is in the catalog already. Try Again
//  asks every source for its channels and then for the guide, though what the store holds is fresh
//  (`refreshIfStale(maxAge: 0)`). The check an arrival on Live TV runs asks nothing while the
//  channels and the guide it has are new enough, which another source's can be. A press while a
//  check is already out joins that check, and asks nothing more. While the load is out the spinner
//  is back, and the card again if it fails.
//
//  Whose Guide says so. The Guide of every source together, when it has no channel and any source
//  failed. The Guide of one source (Combine Sources off in Settings), only when that source is one
//  that failed (`remediaFailed` in the store): a source that answered with no channel of its own
//  keeps the Guide's own spinner, since nothing Try Again asks would change it.
//
//  A source that had channels keeps them when a later load fails (`remediaStillHere` in the store),
//  so a source's card is for one whose channels were never loaded.
//
//  Focus. The shell hands focus to a page for about a second as it mounts it, and after that only
//  when the page tells it (`RootShellViewController.driveFocusIntoContent`). A load that fails
//  takes longer than that as a rule, so the card told the shell nothing and came on screen with
//  focus parked on the shell's edge: Select did nothing until an arrow was pressed. The card tells
//  the shell when it is on the page (`handFocus`), and when it leaves a page that stays, as it does
//  while a load is out: its button held focus, and what the load brings is handed focus in turn.
//  That is the card once more, or the Guide, which tells the shell when its channels arrive.
//
//  Three marked lines in `GuideLayoutView`: two round its spinner, and one that tells the shell
//  when the channels arrive.
//

import SwiftUI

struct RemediaGuideFailed: UIViewRepresentable {
    /// Nil unless the last load of the channels ended in a failure: of `source`, when the Guide is
    /// one source's own. While a load is out the Guide shows its spinner, and a load that is asked
    /// for clears the failure before it.
    init?(_ store: LiveTVDataStore, source: String?) {
        guard store.channelsError != nil, !store.isLoadingChannels else { return nil }
        if let source, !store.remediaFailed.contains(source) { return nil }
    }

    func makeUIView(context: Context) -> Card { Card() }
    func updateUIView(_ card: Card, context: Context) {}

    /// Tells the shell that the Guide's page has something to take focus now: the card, or the
    /// Guide once its channels have arrived. A turn from now: this is called while SwiftUI is still
    /// putting that on the page, and the shell answers with a focus update at once.
    static func handFocus() {
        DispatchQueue.main.async { NotificationCenter.default.post(name: .contentBecameFocusable, object: nil) }
    }

    /// The card, in a view that tells the shell when it comes on the page and when it goes.
    final class Card: UIView {
        /// The page the shell mounted, which holds this card: the view controller right under the shell.
        private weak var page: UIViewController?

        override init(frame: CGRect) {
            super.init(frame: frame)
            let state = HomeStateView(frame: bounds)
            state.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            state.backgroundColor = .clear   // the Guide's own ground shows, as it does behind the spinner
            state.configure(kind: .error(message: String(localized: "Check the connection to your server and try again.")))
            state.onAction = { Task { await LiveTVDataStore.shared.refreshIfStale(maxAge: 0) } }
            addSubview(state)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError() }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window != nil {
                page = sequence(first: self as UIResponder, next: \.next).lazy.compactMap { $0 as? UIViewController }.first
                while let parent = page?.parent, !(parent is RootShellViewController) { page = parent }
                RemediaGuideFailed.handFocus()
            } else {
                // Gone, from a page that is still on screen: the shell hands focus to the page as it does to one
                // it has just mounted. A turn from now, for the reason `handFocus` gives.
                DispatchQueue.main.async { [weak page] in
                    guard let page, page.viewIfLoaded?.window != nil else { return }
                    NotificationCenter.default.post(name: .tabContentReplaced, object: page)
                }
            }
        }
    }
}
