// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaPlayCarry.swift
//  Remedia
//
//  Play on a title's own page carries the page's picture into the film: the page's title, facts
//  and controls fade together, the backdrop already on screen is held until the title plays,
//  and then the film takes over.
//
//  Three steps, and one picture through all of them:
//
//  1. On the page. When a press of Play has begun a start, the picture the page shows comes up over
//     the page, under the page's own scrim, so the page's words and buttons fade and its backdrop
//     stays (`begin`). Nothing of the page is changed: the picture is a view on top of it, and under
//     it the page acts on no arrow and no swipe (`covers`). So a start that fails (`failed`), Menu,
//     and a player that has come and gone all leave the page as it was, with focus where it was.
//  2. The hand-over. The player that comes up over that page is handed the same picture (`hand`),
//     with no request: it is the image the page has on screen.
//  3. In the player. The picture stands right over the video, under the captions, the controls and
//     whatever takes focus, and no loading screen is drawn under it (`hold`). It fades when the title
//     plays, and is cut when the title fails or ends, since what the player says of a failure is
//     under it and takes focus there (`step`).
//
//  Playback waits for none of it. Each fade is `RemediaMotion`'s, so with Reduce Motion on each
//  change is simply made: the backdrop, then the film.
//

import Combine
import UIKit

@MainActor
enum RemediaPlayCarry {

    // MARK: - On the page

    /// The picture that stands over a page while its title starts, if one does.
    private(set) static weak var raised: Picture?

    /// Called right after a page's Play has run. `picture` is what the page shows behind its words
    /// and buttons, or nil when it shows none, or is not at its top.
    ///
    /// The picture comes up only when that press began a start: a page whose Play asks first, closes
    /// the page or does nothing has no start under way, and keeps its words. Nor does it come up
    /// over a page that has another over it, which is not the page Play was pressed on.
    static func begin(over page: UIViewController, showing picture: UIImage?) {
        guard raised == nil, ProviderPlayer.isStarting, let picture, page.presentedViewController == nil,
              let view = page.viewIfLoaded, view.window != nil else { return }
        let up = Picture(picture)
        up.isOverPage = true
        up.frame = view.bounds
        up.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        up.alpha = 0
        view.addSubview(up)
        raised = up
        MenuPressInterceptor.register(up)
        RemediaMotion.animate { up.alpha = 1 }
    }

    /// A start failed: the page is under its picture no longer.
    static func failed() { raised?.lower() }

    /// Whether `page` is under its picture. A page asks before it acts on an arrow or a swipe. tvOS
    /// moves no focus under the picture, and an arrow it declines reaches the page, which would go
    /// to the rows under its title unseen and be there, with focus, when the film is over.
    static func covers(_ page: UIView) -> Bool { raised?.superview === page }

    // MARK: - The hand-over

    /// A player is about to come up over `page`. A page that stands under its picture hands the
    /// player that picture, and the picture stays on the page, where Menu still takes it down, until
    /// the player has covered it. A player that comes up over any other page is handed nothing, and
    /// the picture comes down.
    static func hand(to player: UniversalPlayerViewModel, over page: UIViewController) {
        guard let raised = raised else { return }
        guard raised.superview === page.viewIfLoaded else { return raised.lower() }
        player.remediaCarried = raised.picture
    }

    // MARK: - In the player

    /// What becomes of the picture the player holds, at each state of its title.
    enum Step: Equatable { case hold, fade, cut }

    /// The picture stays through the title's loading, its buffering and the pause a start can pass
    /// through. It fades when the title plays, which is when the player takes its own loading screen
    /// down. A title that failed or ended has it cut.
    static func step(at state: UniversalPlaybackState) -> Step {
        switch state {
        case .playing: .fade
        case .failed, .ended: .cut
        case .idle, .loading, .ready, .buffering, .paused: .hold
        }
    }

    /// Called as the player's view loads, with the view its video is drawn in. A player that was
    /// handed a picture holds it right over that view, until its title plays or is known not to.
    static func hold(over video: UIView, for player: UniversalPlayerViewModel?) {
        guard let player, let picture = player.remediaCarried, let screen = video.superview else { return }
        let held = Picture(picture)
        held.frame = screen.bounds
        held.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        screen.insertSubview(held, aboveSubview: video)
        held.follow(player.$playbackState.receive(on: DispatchQueue.main).eraseToAnyPublisher()) { [weak player] in
            player?.remediaCarried = nil   // a loading screen after this one is the player's own
        }
    }

    // MARK: - The picture

    /// A page's picture as the page draws it: filling the screen, under the scrim of a title's page.
    /// It takes no press and no focus. While it is up, the views under it take no new focus either,
    /// which is tvOS's own rule for a view that is covered.
    final class Picture: UIView, MenuBackHandling {
        let picture: UIImage
        /// Over a page, where it goes when its page leaves the screen. Not so in the player.
        fileprivate var isOverPage = false
        private var states: AnyCancellable?
        private var isLetGo = false

        init(_ picture: UIImage) {
            self.picture = picture
            super.init(frame: .zero)
            backgroundColor = .black
            clipsToBounds = true
            isUserInteractionEnabled = false
            accessibilityElementsHidden = true
            let image = UIImageView(image: picture)
            image.contentMode = .scaleAspectFill
            image.clipsToBounds = true
            addSubview(image)
            for scrim in GradientView.productPageScrim() { addSubview(scrim) }
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError() }

        /// The picture and each layer of the scrim fill it, as they fill a title's page.
        override func layoutSubviews() {
            super.layoutSubviews()
            for part in subviews { part.frame = bounds }
        }

        /// The player covers the page, or the page is gone: the picture goes with it, unseen, so the
        /// page comes back as it was.
        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard isOverPage, window == nil else { return }
            MenuPressInterceptor.resign(self)
            if RemediaPlayCarry.raised === self { RemediaPlayCarry.raised = nil }
            isHidden = true
            DispatchQueue.main.async { [weak self] in self?.removeFromSuperview() }
        }

        /// Off the page, quickly. The page under it was never changed.
        func lower() {
            MenuPressInterceptor.resign(self)
            if RemediaPlayCarry.raised === self { RemediaPlayCarry.raised = nil }
            RemediaMotion.animate(RemediaMotion.quick, { self.alpha = 0 }, done: { self.removeFromSuperview() })
        }

        /// Menu while the title starts: the picture steps out of the way, and the press is left to
        /// the page, where it does what it did.
        func handleMenuBack() -> Bool {
            lower()
            return false
        }

        /// In the player: `released` runs and the picture goes at the first of `states` that says the
        /// title plays, or is known not to (`step`). Once: what `states` says after that is not heard.
        func follow(_ states: AnyPublisher<UniversalPlaybackState, Never>, released: @escaping () -> Void) {
            self.states = states.sink { [weak self] state in
                let step = RemediaPlayCarry.step(at: state)
                guard let self, !self.isLetGo, step != .hold else { return }
                self.isLetGo = true
                released()
                guard step == .fade else { return self.removeFromSuperview() }
                RemediaMotion.animate(RemediaMotion.settle, { self.alpha = 0 }, done: { self.removeFromSuperview() })
            }
        }
    }
}
