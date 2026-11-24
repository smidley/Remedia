// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaCollectionFan.swift
//  Remedia
//
//  A collection's tile stands on a stack of covers: at rest two slim edges show behind the cover,
//  and in focus they fan out a little to show slivers of the next films, the cover and its title
//  still readable. Two cards lie behind the cover of a
//  collection's poster tile, to its right, each a little smaller than the one in front of it.
//
//  At rest they are darker copies of the cover itself, and nobody is asked anything. There is a card
//  for each film after the first: a collection of one film has none and one of two has one, from the
//  start, by the size the list that named the collection gave it (`MediaItem.collectionSize`), and
//  two when the list did not say. As focus comes they follow the cover's own growth, on the focus
//  engine's clock, as the tile's overlays do. Once focus has rested the collection's server is asked
//  once, as whoever is watching, for its first three films, and the cards lean out into the gap
//  before the next tile: the films after the first show in the slivers, and the server's answer is
//  what counts for how many cards there are. When focus leaves, the stack closes with the cover and
//  holds no film's cover any more. With Reduce Motion nothing leans: the stack stays stacked beside
//  the cover.
//
//  The stack keeps to the room its tile has: at rest inside the tile's own frame, in focus short of
//  the next tile's frame, since a view over a tile's frame takes focus from it.
//
//  Four lines marked "Remedia:" in PosterCell hand it the tile's title, its focus and its cover.
//

import TVUIKit
import UIKit

@MainActor
enum RemediaCollectionFan {
    /// How the stack stands: beside the cover at rest, beside the grown cover as focus comes, and
    /// leaning out once focus has rested.
    enum Pose: Equatable { case rest, lifted, fanned }

    /// The cards behind a cover: the two films after the first.
    static let most = 2
    /// How much of each card shows past the one in front of it, at rest. Two of them fill the room
    /// between the resting cover and its tile's frame.
    static let peek: CGFloat = 5
    /// How much smaller each card is than the one in front of it.
    static let step: CGFloat = 0.04
    /// The furthest the fan comes out past the focused cover's side: the upper corner of its last
    /// card. Short of the 20 pt between two tiles' frames, as the cover's light is (`RemediaPosterGlow`).
    static let reach: CGFloat = 16
    /// How much of a leaning card's foot shows past the one in front of it.
    static let foot: CGFloat = 2
    /// The cover's own corner, and the face of a card with no picture.
    static let corner: CGFloat = 20
    static let panel = UIColor(white: 0.13, alpha: 1)
    // ponytail: the numbers above and the brightness below are worked out on paper, and nobody has
    // seen them on a TV. Tune them by eye there; the tests hold only that the stack keeps to its room.

    /// How bright the `edge`th card's picture is: darker the further back it stands, and darker as a
    /// copy of the cover in front of it than as a film's own cover.
    static func brightness(of edge: Int, film: Bool) -> CGFloat {
        film ? 1.04 - 0.12 * CGFloat(edge) : 0.9 - 0.2 * CGFloat(edge)
    }

    /// Where the `edge`th card behind the cover stands in `pose`, 1 being the card right behind it:
    /// the transform of a card laid out on the resting cover, about the cover's middle.
    static func transform(of edge: Int, in pose: Pose, tile: MediaRowMetrics.Tile = MediaRowMetrics.poster) -> CGAffineTransform {
        let art = tile.art, depth = CGFloat(edge)
        let small = 1 - step * depth
        // The cover's own growth in focus, which the tile's overlays follow by the same number.
        let lift = (art.height + tile.growth.height) / art.height
        // Stacked: each card smaller than the one in front, its right side `peek` past that one's.
        let stacked = CGAffineTransform(scaleX: small, y: small)
            .concatenating(CGAffineTransform(translationX: art.width / 2 * (1 - small) + peek * depth, y: 0))
        switch pose {
        case .rest:
            return stacked
        case .lifted:
            return stacked.concatenating(CGAffineTransform(scaleX: lift, y: lift))
        case .fanned:
            // Leaning about its own lower right corner, which stands `foot` past the card in front
            // of it, until its upper right corner is out to its share of `reach`.
            let size = CGSize(width: art.width * lift * small, height: art.height * lift * small)
            let lean = asin((reach / CGFloat(most) - foot) * depth / size.height)
            return CGAffineTransform(scaleX: lift * small, y: lift * small)
                .concatenating(CGAffineTransform(translationX: -size.width / 2, y: -size.height / 2))
                .concatenating(CGAffineTransform(rotationAngle: lean))
                .concatenating(CGAffineTransform(translationX: art.width * lift / 2 + foot * depth, y: size.height / 2))
        }
    }

    /// The covers of the films that follow a collection's first, one for each card its tile shows:
    /// the cover in front stands for the first film. A film with no cover is nil, and keeps its place.
    static func next(after members: [MediaItem]) -> [URL?] {
        members.dropFirst().prefix(most).map { $0.artwork.poster }
    }

    /// A collection's first films in its own order, asked of its own server as whoever is watching:
    /// the one its cover stands for and one for each card, however long its list is. nil when nobody
    /// can say, and when the sign-in that was asked is no longer the app's: two users of one server
    /// have one id, and the films of the user before are not shown to the next.
    static func members(of collection: MediaItemRef, registry: MediaProviderRegistry = .shared) async -> [MediaItem]? {
        guard let server = registry.provider(for: collection.providerID),
              let lookup = server as? any RemediaCollectionLookup,
              let members = await lookup.remediaMembers(of: collection, limit: most + 1),
              RemediaLinks.isSameSignIn(server, registry.provider(for: collection.providerID)) else { return nil }
        return members
    }

    // MARK: - The stack

    /// One card of the stack: a picture, dimmed by how far back the card stands, on a dark face.
    final class Card: UIView {
        /// 1 for the card right behind the cover in front, 2 for the one behind that.
        let depth: Int
        private let cover = UIImageView()
        /// Whether it shows a film of the collection, and not a copy of the cover in front.
        private(set) var showsFilm = false
        var image: UIImage? { cover.image }

        init(depth: Int) {
            self.depth = depth
            super.init(frame: .zero)
            isUserInteractionEnabled = false
            translatesAutoresizingMaskIntoConstraints = false
            // The card's own layer is the dark behind its picture: rounded with no mask.
            layer.cornerRadius = RemediaCollectionFan.corner
            layer.cornerCurve = .continuous
            layer.borderWidth = 1
            layer.borderColor = UIColor.white.withAlphaComponent(0.08).cgColor
            cover.translatesAutoresizingMaskIntoConstraints = false
            cover.contentMode = .scaleAspectFill
            cover.clipsToBounds = true
            cover.layer.cornerRadius = RemediaCollectionFan.corner
            cover.layer.cornerCurve = .continuous
            // A leaning card's long side stays a line, and no stair.
            layer.allowsEdgeAntialiasing = true
            cover.layer.allowsEdgeAntialiasing = true
            addSubview(cover)
            NSLayoutConstraint.activate([
                cover.topAnchor.constraint(equalTo: topAnchor),
                cover.bottomAnchor.constraint(equalTo: bottomAnchor),
                cover.leadingAnchor.constraint(equalTo: leadingAnchor),
                cover.trailingAnchor.constraint(equalTo: trailingAnchor)
            ])
            show(nil, film: false)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("RemediaCollectionFan.Card is not Storyboard-backed") }

        /// Shows `image`: a film's own cover, or a copy of the cover in front. nil is the plain face.
        func show(_ image: UIImage?, film: Bool, dissolving: Bool = false) {
            showsFilm = film && image != nil
            let brightness = RemediaCollectionFan.brightness(of: depth, film: showsFilm)
            let change = {
                self.cover.image = image
                self.cover.alpha = brightness
                // Black behind a picture, so that less of it is darker and nothing shows through.
                self.backgroundColor = image == nil ? RemediaCollectionFan.panel : .black
            }
            if dissolving { RemediaMotion.swap(in: self, change) } else { change() }
        }

        /// Nothing of the collection before: no picture, no motion under way, in full view.
        func clear() {
            layer.removeAllAnimations()
            cover.layer.removeAllAnimations()
            show(nil, film: false)
            alpha = 1
        }
    }

    /// The stack behind one tile's cover. It is laid out on the resting cover, and its cards stand
    /// where `transform(of:in:)` says.
    final class View: UIView {
        /// A collection's films, as whoever is watching may see them. nil: nobody could say.
        var ask: @MainActor (MediaItemRef) async -> [MediaItem]? = { await RemediaCollectionFan.members(of: $0) }
        /// A cover by its address: the app's image cache unless a test says otherwise.
        var picture: @MainActor (URL) async -> UIImage? = { await ImageCacheManager.shared.image(for: $0) }

        /// The card right behind the cover first.
        let cards = (1...RemediaCollectionFan.most).map { Card(depth: $0) }
        /// The collection whose tile this is. nil for a tile of anything else, which has no stack.
        private(set) var collection: MediaItemRef?
        private(set) var pose = Pose.rest
        /// The covers of the films after the collection's first. nil until its server has said.
        // ponytail: kept for as long as the tile shows the collection, and no longer: a tile handed
        // on and given the collection again asks again. Keep the answers by page if that shows.
        private(set) var following: [URL?]?
        /// How many titles the collection holds, as the list that named it said. nil: it did not say.
        private var size: Int?
        private var tileHasFocus = false
        /// The cover in front, which a card with no film's cover is a copy of.
        private var front: UIImage?
        /// Waits for focus to rest, then asks and opens the fan. Ended when focus leaves.
        private var resting: Task<Void, Never>?

        /// How many cards stand behind the cover: one for each film after the first. By the server's
        /// answer once focus has rested; until then by the size the collection's list gave it, so a
        /// collection of one or two films wears its number of edges from the start; both when neither said.
        // ponytail: the list's size is the server's count of everything inside the box set
        // (`RecursiveItemCount`), which for a collection that holds a series may be its episodes (not
        // measured). The answer after a rest puts that right; count the box set's own titles if it shows.
        private var behind: Int {
            if let following { return following.count }
            guard let size else { return cards.count }
            return min(max(size - 1, 0), cards.count)
        }

        /// How many cards show.
        var shown: Int { cards.filter { $0.alpha > 0 }.count }

        override init(frame: CGRect) {
            super.init(frame: frame)
            isUserInteractionEnabled = false
            accessibilityElementsHidden = true
            isHidden = true
            // The card furthest back goes in first: each lies under the one in front of it.
            for card in cards.reversed() {
                addSubview(card)
                NSLayoutConstraint.activate([
                    card.topAnchor.constraint(equalTo: topAnchor),
                    card.bottomAnchor.constraint(equalTo: bottomAnchor),
                    card.leadingAnchor.constraint(equalTo: leadingAnchor),
                    card.trailingAnchor.constraint(equalTo: trailingAnchor)
                ])
            }
            place()
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("RemediaCollectionFan.View is not Storyboard-backed") }

        /// The tile shows `item` now, and has focus or not. Another collection, or none, keeps nothing
        /// of the one before; the same collection given again keeps what it knows. Its cards are as
        /// many as its list's size says, at once: nobody is asked for that.
        func show(_ item: MediaItem?, focused: Bool = false) {
            let collection = item?.kind == .collection ? item?.ref : nil
            isHidden = collection == nil
            size = collection == nil ? nil : item?.collectionSize
            guard collection != self.collection else {
                // The same collection, whose list may say another size by now.
                thin()
                return
            }
            self.collection = collection
            resting?.cancel()
            resting = nil
            following = nil
            front = nil
            tileHasFocus = false
            pose = .rest
            UIView.performWithoutAnimation {
                for card in cards { card.clear() }
                place()
                thin()
            }
            // A slot that is given its collection while it has focus hears of no focus move.
            focusChanged(focused)
        }

        /// Focus came to the tile, or left it. The stack follows the cover's own growth on the focus
        /// engine's clock (`coordinator`; without one the change is simply made), and leans out only
        /// once focus has rested, so a sweep along a row opens no fan and asks nobody.
        func focusChanged(_ focused: Bool, with coordinator: UIFocusAnimationCoordinator? = nil) {
            guard collection != nil, focused != tileHasFocus else { return }
            tileHasFocus = focused
            resting?.cancel()
            resting = nil
            pose = focused ? .lifted : .rest
            if let coordinator {
                coordinator.addCoordinatedAnimations({ self.place() }, completion: nil)
            } else {
                place()
            }
            guard focused else {
                // At rest the cards are copies of the cover again: no film's cover is held by a tile
                // nobody is on.
                for card in cards where card.showsFilm { card.show(front, film: false, dissolving: true) }
                return
            }
            resting = Task { [weak self] in
                try? await Task.sleep(for: .seconds(RemediaMotion.quick))
                guard let self, !Task.isCancelled else { return }
                await self.rested()
            }
        }

        /// The cover in front has landed, changed or gone: a card that shows no film is a copy of it.
        func lead(_ cover: UIImage?) {
            guard collection != nil, cover !== front else { return }
            front = cover
            for card in cards where !card.showsFilm { card.show(cover, film: false) }
        }

        /// Focus has rested on the tile. Its server is asked before anything leans, so a collection of
        /// one film opens no fan. Focus leaving, another collection and a tile handed on all end the
        /// task this runs in, so an answer that lands after any of them is dropped.
        private func rested() async {
            guard let collection else { return }
            if following == nil {
                let films = await ask(collection)
                guard !Task.isCancelled else { return }
                if let films {
                    following = RemediaCollectionFan.next(after: films)
                    // A collection of one film has no card behind its cover, and one of two has one.
                    RemediaMotion.animate(RemediaMotion.quick) { self.thin() }
                }
            }
            // With Reduce Motion nothing leans: the stack stays as it is, beside the cover. Nor does
            // anything lean behind a collection of one film. A server that could not say leaves the
            // cards its list's size gave it, which lean as the copies of the cover they are.
            if !RemediaMotion.isReduced(), behind > 0 {
                pose = .fanned
                RemediaMotion.animate(RemediaMotion.settle) { self.place() }
            }
            for (card, cover) in zip(cards, following ?? []) {
                guard !Task.isCancelled else { return }
                // A film with no cover, or one whose cover does not load, stays a copy of the cover in front.
                guard !card.showsFilm, let cover, let image = await picture(cover) else { continue }
                guard !Task.isCancelled else { return }
                card.show(image, film: true, dissolving: true)
            }
        }

        private func place() {
            for card in cards { card.transform = RemediaCollectionFan.transform(of: card.depth, in: pose) }
        }

        /// As many cards as films follow the first, the card right behind the cover first.
        private func thin() {
            for (index, card) in cards.enumerated() { card.alpha = index < behind ? 1 : 0 }
        }
    }
}

// MARK: - On a poster tile

extension RemediaCollectionFan {
    /// The stack of a tile whose content view is `content`, if it has one.
    static func view(in content: UIView) -> View? {
        content.subviews.lazy.compactMap { $0 as? View }.first
    }

    /// The tile shows `item` now: a collection gets its stack behind `poster`'s cover, made the first
    /// time a tile needs one, and anything else, or nil, has none. Called before the tile asks for its
    /// cover, whose landing `lead` tells of.
    static func show(_ item: MediaItem?, focused: Bool = false, behind poster: TVPosterView, in content: UIView) {
        let standing = view(in: content)
        guard item?.kind == .collection || standing != nil else { return }
        (standing ?? made(behind: poster, in: content)).show(item, focused: focused)
    }

    /// Focus came to the tile or left it, as its `didUpdateFocus` hears.
    static func focusChanged(_ focused: Bool, in content: UIView, with coordinator: UIFocusAnimationCoordinator) {
        view(in: content)?.focusChanged(focused, with: coordinator)
    }

    /// The tile's cover as it shows now, nil while it shows none.
    static func lead(_ cover: UIImage?, in content: UIView) {
        view(in: content)?.lead(cover)
    }

    /// A stack laid out on the cover as it rests, under it and over the cover's light.
    private static func made(behind poster: TVPosterView, in content: UIView) -> View {
        let fan = View()
        fan.translatesAutoresizingMaskIntoConstraints = false
        content.insertSubview(fan, belowSubview: poster)
        let art = poster.imageView
        NSLayoutConstraint.activate([
            fan.topAnchor.constraint(equalTo: art.topAnchor),
            fan.bottomAnchor.constraint(equalTo: art.bottomAnchor),
            fan.leadingAnchor.constraint(equalTo: art.leadingAnchor),
            fan.trailingAnchor.constraint(equalTo: art.trailingAnchor)
        ])
        return fan
    }
}
