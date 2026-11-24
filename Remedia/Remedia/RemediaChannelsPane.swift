// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaChannelsPane.swift
//  Remedia
//
//  The Live TV player's Channels pane, with a card only for a channel that is on screen. The
//  inherited pane (`LiveChannelsPaneView`)
//  makes a card for every channel of the lineup as it opens, in a stack view, and each card
//  starts loading its picture and keeps it while the pane is open. Measured on a Mac, before any
//  picture: a tenth of a second and 2,104 views for 300 channels, 1.9 s and 21,004 views for 3,000.
//
//  This is the same box and the same cards in a collection view, so what a pane costs to open is
//  what its eight cards on screen cost, whatever the lineup. The card is that pane's own
//  (`LiveChannelCardView`), made as that pane makes it for the channel a place in the list is
//  handed: it draws itself and loads its picture as it did. A card is let go, and its picture's
//  load with it, when its place is handed another channel, and not sooner: tvOS keeps a place that
//  has just left the screen and brings it back as it is, without asking for it again.
//
//  Focus is the list's own. In `LiveChannelsPaneView` every card is always there, so the remote
//  can move to the next one however far along the list it is. Here the next card may not be made
//  yet, and tvOS moves to a place in a collection view that is not on screen only when the place
//  itself takes focus. So a place in the list holds focus for its card: it hands the card each focus
//  change, so the card looks in focus exactly as it does by itself, and Select does what Select on
//  the card does, as the button goes down.
//
//  In other files, each marked `// Remedia:`. In `LiveChannelsPaneView.swift`: the card is no
//  longer private to its file, and it takes the look of focus also when the view that holds focus
//  is one it sits in. In `LiveTVAetherPlayerViewController.presentChannelListPanel`: the player
//  makes this pane. The inherited pane stays in its file, and nothing makes it.
//

import UIKit

final class RemediaChannelsPaneView: UIView, UICollectionViewDataSource {

    /// The numbers of `LiveChannelsPaneView`, and its card's size.
    private enum Metrics {
        static let height: CGFloat = 250
        static let radius: CGFloat = 48
        static let gap: CGFloat = 24
        static let sideInset: CGFloat = 30
        static let card = CGSize(width: 260, height: 206)
        /// From one card's left edge to the next one's.
        static let step = card.width + gap
    }

    private let channels: [UnifiedChannel]
    /// Where the channel that is playing stands in `channels`.
    private let playing: Int?
    private let program: @MainActor (UnifiedChannel) -> UnifiedProgram?
    private let onSelect: (UnifiedChannel) -> Void
    private let list: UICollectionView
    private var didScrollToCurrent = false

    init(channels: [UnifiedChannel],
         currentChannelId: String?,
         programProvider: @escaping @MainActor (UnifiedChannel) -> UnifiedProgram?,
         onSelect: @escaping (UnifiedChannel) -> Void) {
        self.channels = channels
        playing = channels.firstIndex { $0.id == currentChannelId }
        program = programProvider
        self.onSelect = onSelect

        let layout = UICollectionViewFlowLayout()
        layout.scrollDirection = .horizontal
        layout.itemSize = Metrics.card
        layout.minimumLineSpacing = Metrics.gap
        // One row, in the middle of the box.
        let edge = (Metrics.height - Metrics.card.height) / 2
        layout.sectionInset = UIEdgeInsets(top: edge, left: 0, bottom: edge, right: 0)
        list = UICollectionView(frame: .zero, collectionViewLayout: layout)
        super.init(frame: .zero)

        let glass = makePaneGlass(cornerRadius: Metrics.radius)
        list.backgroundColor = .clear
        // Cards scroll under the box's own rounded edge.
        list.clipsToBounds = true
        list.layer.cornerRadius = Metrics.radius
        list.layer.cornerCurve = .continuous
        list.showsHorizontalScrollIndicator = false
        list.contentInset = UIEdgeInsets(top: 0, left: Metrics.sideInset, bottom: 0, right: Metrics.sideInset)
        list.register(Place.self, forCellWithReuseIdentifier: Place.id)
        list.dataSource = self

        [glass, list].forEach { $0.translatesAutoresizingMaskIntoConstraints = false }
        addSubview(glass)
        addSubview(list)
        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: Metrics.height),
            glass.topAnchor.constraint(equalTo: topAnchor),
            glass.bottomAnchor.constraint(equalTo: bottomAnchor),
            glass.leadingAnchor.constraint(equalTo: leadingAnchor),
            glass.trailingAnchor.constraint(equalTo: trailingAnchor),
            list.topAnchor.constraint(equalTo: topAnchor),
            list.bottomAnchor.constraint(equalTo: bottomAnchor),
            list.leadingAnchor.constraint(equalTo: leadingAnchor),
            list.trailingAnchor.constraint(equalTo: trailingAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// Opens on the playing channel, placed before the pane's first frame.
    override func layoutSubviews() {
        super.layoutSubviews()
        guard !didScrollToCurrent, list.bounds.width > 0 else { return }
        didScrollToCurrent = true
        list.layoutIfNeeded()   // the list knows its length before it is moved along it
        showPlaying()
    }

    /// Puts the playing channel where `LiveChannelsPaneView` opens on it, a gap in from the box's
    /// own inset, and makes the cards that are then on screen.
    private func showPlaying() {
        guard let playing else { return }
        let length = CGFloat(channels.count) * Metrics.step - Metrics.gap
        let end = max(-Metrics.sideInset, length + Metrics.sideInset - list.bounds.width)
        list.contentOffset.x = min(max(-Metrics.sideInset, CGFloat(playing) * Metrics.step - Metrics.sideInset - Metrics.gap), end)
        list.layoutIfNeeded()
    }

    /// The place on screen of the channel at `item`.
    private func place(at item: Int) -> Place? {
        list.cellForItem(at: IndexPath(item: item, section: 0)) as? Place
    }

    /// Focus that comes into the pane goes to the playing channel, as in `LiveChannelsPaneView`.
    /// There every card is always there to take it. Here the playing channel's card is gone once the
    /// list has been moved far from it, so the list is put back on it first, at once.
    override var preferredFocusEnvironments: [UIFocusEnvironment] {
        if let playing, place(at: playing) == nil { showPlaying() }
        let place = playing.flatMap(place(at:)) ?? list.visibleCells.min { $0.frame.minX < $1.frame.minX }
        return place.map { [$0] } ?? []
    }

    // MARK: The list

    func collectionView(_ list: UICollectionView, numberOfItemsInSection section: Int) -> Int { channels.count }

    func collectionView(_ list: UICollectionView, cellForItemAt path: IndexPath) -> UICollectionViewCell {
        let place = list.dequeueReusableCell(withReuseIdentifier: Place.id, for: path) as! Place
        let channel = channels[path.item]
        let card = LiveChannelCardView(channel: channel, program: program(channel), isCurrent: path.item == playing)
        card.onPress = { [onSelect] in onSelect(channel) }
        place.show(card)
        return place
    }

    /// A place in the list. It holds the card of whichever channel is there now, and holds focus
    /// for it.
    private final class Place: UICollectionViewCell {
        static let id = "channel"
        private(set) var card: LiveChannelCardView?

        func show(_ card: LiveChannelCardView?) {
            self.card?.removeFromSuperview()
            self.card = card
            guard let card else { return }
            card.translatesAutoresizingMaskIntoConstraints = false
            contentView.addSubview(card)
            NSLayoutConstraint.activate([card.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
                                         card.topAnchor.constraint(equalTo: contentView.topAnchor)])
        }

        override func prepareForReuse() {
            super.prepareForReuse()
            show(nil)
        }

        /// The card looks in focus as it does when it holds focus itself.
        override func didUpdateFocus(in context: UIFocusUpdateContext, with coordinator: UIFocusAnimationCoordinator) {
            super.didUpdateFocus(in: context, with: coordinator)
            card?.didUpdateFocus(in: context, with: coordinator)
        }

        /// Select tunes as the button goes down, as on the card itself.
        override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
            if let card, presses.contains(where: { $0.type == .select }) {
                card.onPress?()
                return
            }
            super.pressesBegan(presses, with: event)
        }
    }
}
