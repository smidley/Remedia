// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaEpisodeCardCell.swift
//  Remedia
//
//  An episode on the show page's timeline: the still, whole, with a tick in its upper right
//  corner once it is watched and a play mark on the one to watch next; the episode's number and
//  name under it, so nothing covers a title that is part of the picture; and the episode's
//  stretch of the season line over it.
//  It takes the place of `EpisodeCollectionCell` in the page's rail and reports focus
//  and presses through the same closures. The card is one focus stop: Select plays the episode,
//  and a held Select opens its menu, where More Info is.
//

import TVUIKit
import UIKit

final class RemediaEpisodeCardCell: UICollectionViewCell {
    static let reuseID = "RemediaEpisodeCardCell"

    private let line = RemediaSeasonLineView()
    /// The app's episode thumbnail card: TVUIKit's own focus motion, and it reports focus.
    private let card = EpisodeThumbCardView()
    private let still = UIImageView()
    private let numberLabel = UILabel()
    private let titleLabel = UILabel()
    /// The marks stand on the bare picture, so their discs are dark enough for a white symbol
    /// to read 4.5 to 1 on a white still.
    private let tick = RemediaEpisodeCardCell.mark("checkmark.circle", size: 34, symbol: 26, shade: 0.55)
    private let play = RemediaEpisodeCardCell.mark("play.circle", size: 64, symbol: 52, shade: 0.55)
    private var imageToken: UInt64 = 0
    /// The load of the still this card shows, stopped when the card is given another episode or
    /// handed on: a rail scrolled fast left a load running for every card it had passed.
    private var imageTask: Task<Void, Never>?

    /// As `EpisodeCollectionCell`'s: focus on the card, Select, a held Select with the card's
    /// window frame, and which part has focus. `onShowDetails` never fires: the card has no
    /// description to select.
    var onFocused: ((Bool) -> Void)?
    var onPlay: (() -> Void)?
    var onShowDetails: (() -> Void)?
    var onLongPress: ((CGRect) -> Void)?
    var onFocusKind: ((EpisodeFocusKind) -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        line.frame = CGRect(x: 0, y: 0, width: bounds.width, height: RemediaSeasonTimeline.lineHeight)
        line.autoresizingMask = .flexibleWidth
        contentView.addSubview(line)

        // The card's frame overhangs the cell by its focus growth on both sides, as `EpisodeCell`'s
        // thumbnail card does, so the resting artwork is the cell's width and lands on the grid.
        let tile = RemediaSeasonTimeline.card
        card.frame = CGRect(x: (tile.art.width - tile.frame.width) / 2, y: RemediaSeasonTimeline.lineHeight,
                            width: tile.frame.width, height: tile.frame.height)
        card.contentSize = tile.frame
        card.contentView.backgroundColor = UIColor(white: 0.15, alpha: 1)
        card.isAccessibilityElement = true
        contentView.addSubview(card)

        still.contentMode = .scaleAspectFill
        still.clipsToBounds = true
        let content = card.contentView
        for view in [still, tick, play] as [UIView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(view)
        }

        // Under the card's frame, which is as far as the card grows in focus: its own growth
        // never covers them, and a neighbour's stays inside the gap between two cards.
        numberLabel.font = .systemFont(ofSize: 25, weight: .semibold)
        numberLabel.textColor = .white
        titleLabel.font = .systemFont(ofSize: 21, weight: .medium)
        titleLabel.textColor = .white
        titleLabel.alpha = Self.titleAtRest
        for label in [numberLabel, titleLabel] {
            label.lineBreakMode = .byTruncatingTail
            label.isAccessibilityElement = false   // The card reads both.
            label.translatesAutoresizingMaskIntoConstraints = false
            contentView.addSubview(label)
        }
        NSLayoutConstraint.activate([
            still.topAnchor.constraint(equalTo: content.topAnchor),
            still.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            still.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            still.bottomAnchor.constraint(equalTo: content.bottomAnchor),

            numberLabel.topAnchor.constraint(equalTo: card.bottomAnchor),
            numberLabel.heightAnchor.constraint(equalToConstant: 30),
            numberLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            numberLabel.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            titleLabel.topAnchor.constraint(equalTo: numberLabel.bottomAnchor),
            titleLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            titleLabel.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),

            tick.topAnchor.constraint(equalTo: content.topAnchor, constant: 10),
            tick.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -10),
            play.centerXAnchor.constraint(equalTo: content.centerXAnchor),
            play.centerYAnchor.constraint(equalTo: content.centerYAnchor),
        ])

        // Select waits out the hold that opens the menu, as on `EpisodeCell`'s thumbnail card.
        let hold = TileLongPress.makeRecognizer(target: self, action: #selector(handleHold(_:)))
        addGestureRecognizer(hold)
        card.addGestureRecognizer(TileLongPress.makeSelectTap(target: self, action: #selector(handleSelect), yieldingTo: hold))
        card.onFocusChange = { [weak self] focused, _, _ in
            self?.lightUp(focused)
            self?.onFocusKind?(focused ? .thumb : .none)
            if focused { self?.onFocused?(true) }
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("RemediaEpisodeCardCell is not Storyboard-backed") }

    /// How bright a title is while its card is not in focus.
    private static let titleAtRest: CGFloat = 0.75

    /// The card in focus brightens its title and ticks its point on the season line.
    private func lightUp(_ focused: Bool) {
        line.mark(focused)
        RemediaMotion.animate(RemediaMotion.quick) { [titleLabel] in
            titleLabel.alpha = focused ? 1 : Self.titleAtRest
        }
    }

    /// A white symbol on a dark disc, so it reads on any still. A show's card in its library's
    /// list has the same tick (`RemediaShowCardCell`).
    static func mark(_ symbol: String, size: CGFloat, symbol pointSize: CGFloat, shade: CGFloat = 0.35) -> UIImageView {
        let view = UIImageView(image: UIImage(
            systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: pointSize, weight: .regular)))
        view.tintColor = .white
        view.contentMode = .center
        view.backgroundColor = UIColor.black.withAlphaComponent(shade)
        view.layer.cornerRadius = size / 2
        NSLayoutConstraint.activate([view.widthAnchor.constraint(equalToConstant: size),
                                     view.heightAnchor.constraint(equalToConstant: size)])
        return view
    }

    /// The episode the card shows.
    private(set) var episodeID: String?
    /// Whether the card holds the episode's spoilers back (`RemediaSpoilerSafe`): the season's artwork and the
    /// episode's number, and nothing of its title.
    private(set) var isConcealed = false

    /// The rail brought this card on screen in a jump: its stretch of the line draws itself in.
    func drawLineIn() { line.show(line.point, drawingIn: true) }

    /// `drawingIn` is for a rail that has only just been filled: the line starts empty and fills.
    /// `concealed` holds the episode's spoilers back: its still gives way to the season's artwork, its name to
    /// its number said in full, which is also all VoiceOver reads of it. The point is shown as it is, so an
    /// episode in progress keeps its line and its play mark. The same episode given the other way round dissolves.
    func configure(episode: MediaItem, point: RemediaSeasonProgress.Point, drawingIn: Bool = false, concealed: Bool = false) {
        let dissolving = episodeID == episode.ref.itemID && isConcealed != concealed
        isConcealed = concealed
        episodeID = episode.ref.itemID
        line.show(point, drawingIn: drawingIn)
        if concealed {
            numberLabel.text = episode.episodeNumber.map { String(localized: "Episode \($0)") } ?? String(localized: "Episode")
            titleLabel.text = nil
        } else {
            numberLabel.text = episode.episodeNumber.map { String(localized: "E\($0)") }
            titleLabel.text = episode.title.isEmpty ? String(localized: "Episode") : episode.title
        }
        tick.isHidden = !point.isWatched
        play.isHidden = !point.isNext
        card.accessibilityLabel = [numberLabel.text, titleLabel.text].compactMap { $0 }.joined(separator: ", ")
        card.accessibilityValue = point.isWatched ? String(localized: "Watched") : (point.isNext ? String(localized: "Up Next") : nil)

        imageTask?.cancel()
        imageToken &+= 1
        let token = imageToken
        let url = concealed ? RemediaSpoilerSafe.art(of: episode) : (episode.artwork.thumbnail ?? episode.artwork.poster)
        // A memory hit paints in this pass, with no pop after the rail's fade.
        let cached = url.flatMap { ImageCacheManager.shared.cachedImage(for: $0) }
        show(cached, dissolving: dissolving)
        guard let url, cached == nil else { return }
        imageTask = Task { [weak self] in
            let image = await ImageCacheManager.shared.image(for: url)
            await MainActor.run {
                guard let self, self.imageToken == token else { return }
                self.show(image, dissolving: dissolving)
            }
        }
    }

    /// A 16:9 still fills the card; a still of another shape is fitted, so it shows whole.
    /// `dissolving` is for the same episode shown the other way round: the picture changes by a dissolve.
    private func show(_ image: UIImage?, dissolving: Bool = false) {
        let apply = { [still] in
            still.contentMode = RemediaSeasonTimeline.fills(image?.size ?? .zero) ? .scaleAspectFill : .scaleAspectFit
            still.image = image
        }
        guard dissolving else { return apply() }
        // The picture it had stays until the new one is in hand.
        if image != nil { RemediaMotion.swap(in: still, apply) }
    }

    /// Focus asked of the cell lands on its card.
    override var preferredFocusEnvironments: [UIFocusEnvironment] { [card] }

    @objc private func handleSelect() { onPlay?() }

    @objc private func handleHold(_ recognizer: UILongPressGestureRecognizer) {
        guard recognizer.state == .began else { return }
        onLongPress?(card.convert(card.bounds, to: nil))
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        imageTask?.cancel()
        episodeID = nil
        isConcealed = false
        line.recycle()
        titleLabel.layer.removeAllAnimations()
        titleLabel.alpha = Self.titleAtRest
        onFocused = nil
        onPlay = nil
        onShowDetails = nil
        onLongPress = nil
        onFocusKind = nil
    }
}
