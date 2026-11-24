// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaTypeCover.swift
//  Remedia
//
//  A film or a show with no poster wears a cover set in type: its title in large
//  letters, its year under them when it has one, on a muted colour of its backdrop, or on a
//  neutral ground when there is no backdrop to take a colour from. It stands where the poster
//  tile's failure card stood (a faint glyph over a small title), for a poster the server never
//  named and for one whose request failed alike.
//
//  The cover is a stand-in and never artwork. The tile still says it has no artwork (`hasArtwork`
//  in `PosterCell`), so nothing flies from it into the carousel and it casts no light on the
//  shelf (`RemediaPosterGlow`). If the poster comes after all, the cover dissolves away over it,
//  in the same rectangle (`RemediaMotion.swap`); until then it stays as it is while the poster is
//  asked for again, with no loading card in between.
//
//  The colour costs one small picture at most: what the image cache holds of the backdrop in
//  memory, else a copy `sample` pixels wide, asked of the server once the cover is on screen. A
//  server that sizes nothing is asked for no whole backdrop. The cover is views, not a drawing,
//  so the 8-bit rule of a tile's stand-in pictures (`RemediaCastPhotos.format`) is not in play.
//

import UIKit

@MainActor
enum RemediaTypeCover {
    /// What a cover says, and the picture its colour is taken from.
    struct Words: Equatable {
        let title: String
        let year: String?
        let backdrop: URL?
    }

    /// The cover `item` wears should it have no poster: a film's or a show's. No other kind has
    /// one (an episode's tile is its show's poster under the episode's name, and a collection, a
    /// person and music keep the failure card), nor has a title with no name.
    static func words(for item: MediaItem) -> Words? {
        guard item.kind == .movie || item.kind == .show else { return nil }
        let title = item.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return nil }
        return Words(title: title, year: item.year.flatMap { $0 > 0 ? String($0) : nil }, backdrop: item.artwork.backdrop)
    }

    // MARK: - The ground

    /// The ground of a cover with no backdrop to take a colour from.
    static let neutral = UIColor(white: 0.17, alpha: 1)
    /// The ground is muted: its backdrop's hue, never vivid.
    static let saturationCap: CGFloat = 0.5
    /// Light enough to stand off the dark page, and dark enough for white letters: on the lightest
    /// ground the title's stand 7.8 to 1 and the year's 4.8 to 1.
    static let brightness: ClosedRange<CGFloat> = 0.2...0.32
    /// The year's letters: white, a step back from the title's.
    static let yearInk = UIColor(white: 1, alpha: 0.7)
    /// The longer side, in pixels, of the copy of a backdrop that is asked for its colour.
    static let sample = 64

    /// The ground of a cover whose backdrop averages to these.
    static func ground(red: CGFloat, green: CGFloat, blue: CGFloat) -> UIColor {
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(red: red, green: green, blue: blue, alpha: 1).getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        return UIColor(hue: h, saturation: min(s, saturationCap),
                       brightness: min(max(b, brightness.lowerBound), brightness.upperBound), alpha: 1)
    }

    /// The ground `picture` gives: its average colour, muted. Nil when it cannot be read.
    static func ground(of picture: UIImage) -> UIColor? {
        RemediaPosterGlow.average(of: picture).map { ground(red: $0.red, green: $0.green, blue: $0.blue) }
    }

    // MARK: - The letters

    /// The letters stand this far in from the cover's sides: where the tile's progress line starts.
    static let side = MediaProgressInfoBar.leadingInset

    /// The title's type, in points: the larger where every word of the title fits a line, and
    /// smaller, down to the lesser, for a word that does not.
    static let titleSizes: ClosedRange<CGFloat> = 24...32

    /// The title's font at `size`: the label's own, and the one a word is measured in.
    static func titleFont(_ size: CGFloat) -> UIFont { .systemFont(ofSize: size, weight: .bold) }

    /// The size `title` is set at on a line `line` points wide: the largest, in whole points, at
    /// which every one of its words fits the line. At the full size a label breaks a longer word
    /// wherever its line ends ("Counterclockw" over "ise"), which nobody reads from a couch. A word
    /// that would need less than the smallest size keeps the smallest, and is broken as it was.
    static func titleSize(of title: String, onALineOf line: CGFloat) -> CGFloat {
        // ponytail: a word is what spaces part. A long title in a script that writes none (Japanese,
        // Chinese, Thai) is one word here, and so is a compound joined by a hyphen: each is set
        // smaller though a label could break it at the full size. Cut a title where a label may
        // break it (`.byWords`) if that comes to matter.
        let words = title.split(whereSeparator: \.isWhitespace).map { String($0) as NSString }
        for size in stride(from: titleSizes.upperBound, through: titleSizes.lowerBound, by: -1) {
            let attributes: [NSAttributedString.Key: Any] = [.font: titleFont(size)]
            if words.allSatisfy({ $0.size(withAttributes: attributes).width.rounded(.up) <= line }) { return size }
        }
        return titleSizes.lowerBound
    }

    /// Lays `cover` over `panel`, the tile's glass card, with the card's corner and rim. The tile's
    /// spinner, its progress line and its badges are added after it, so they are drawn over it.
    static func place(_ cover: View, over panel: UIView) {
        guard let overlay = panel.superview else { return }
        cover.translatesAutoresizingMaskIntoConstraints = false
        cover.layer.cornerRadius = panel.layer.cornerRadius
        cover.layer.cornerCurve = panel.layer.cornerCurve
        cover.layer.borderWidth = panel.layer.borderWidth
        cover.layer.borderColor = panel.layer.borderColor
        overlay.insertSubview(cover, aboveSubview: panel)
        NSLayoutConstraint.activate([
            cover.topAnchor.constraint(equalTo: panel.topAnchor),
            cover.bottomAnchor.constraint(equalTo: panel.bottomAnchor),
            cover.leadingAnchor.constraint(equalTo: panel.leadingAnchor),
            cover.trailingAnchor.constraint(equalTo: panel.trailingAnchor)
        ])
    }

    /// The transitions under way in `layer`: the very objects the layer holds, so one can be told from another.
    private static func transitions(in layer: CALayer) -> [CATransition] {
        (layer.animationKeys() ?? []).compactMap { layer.animation(forKey: $0) as? CATransition }
    }

    /// The cover itself. It is down until `show` puts it up.
    final class View: UIView {
        /// The request for the backdrop's small copy, while it is out.
        private var asking: Task<Void, Never>?
        /// The ground last read from a picture, with the backdrop it is the colour of: a picture is
        /// averaged once for a backdrop, however often the tile is given its title or comes on screen.
        private var kept: (backdrop: URL, ground: UIColor)?
        /// The dissolve `giveWay` began in the view the cover lies in, for `hide` to stop: that very
        /// one, and no dissolve another change began there.
        private var dissolve: CATransition?

        /// What the tile's title says on a cover, set for each title the tile is given. Another
        /// title's cover is taken down at once.
        var words: Words? {
            didSet { if words != oldValue { hide() } }
        }

        override init(frame: CGRect) {
            super.init(frame: frame)
            isHidden = true
            isUserInteractionEnabled = false
            accessibilityElementsHidden = true   // the tile's own label says the title
            clipsToBounds = true
            backgroundColor = RemediaTypeCover.neutral
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("RemediaTypeCover.View is not Storyboard-backed") }

        /// The letters, made and laid out the first time a cover is put up: most tiles never wear one.
        private lazy var letters: (title: UILabel, year: UILabel) = {
            let title = UILabel(), year = UILabel()
            title.font = RemediaTypeCover.titleFont(RemediaTypeCover.titleSizes.upperBound)
            title.textColor = .white
            title.numberOfLines = 4
            title.lineBreakMode = .byTruncatingTail
            year.font = .systemFont(ofSize: 24, weight: .medium)
            year.textColor = RemediaTypeCover.yearInk
            let lines = UIStackView(arrangedSubviews: [title, year])
            lines.axis = .vertical
            lines.spacing = 8
            lines.translatesAutoresizingMaskIntoConstraints = false
            addSubview(lines)
            let side = RemediaTypeCover.side
            NSLayoutConstraint.activate([
                lines.leadingAnchor.constraint(equalTo: leadingAnchor, constant: side),
                // 999, as a card's: nothing is logged should the tile be laid out at no size first.
                lines.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -side).withPriority(999),
                lines.centerYAnchor.constraint(equalTo: centerYAnchor),
                // Clear of the badges in the tile's upper corners, and of the line and the mark at its foot.
                lines.topAnchor.constraint(greaterThanOrEqualTo: topAnchor, constant: 48).withPriority(999),
                lines.bottomAnchor.constraint(lessThanOrEqualTo: bottomAnchor, constant: -56).withPriority(999)
            ])
            return (title, year)
        }()

        /// Puts the cover up, when the tile's title has one. True while it is up.
        @discardableResult
        func show() -> Bool {
            guard let words else { return false }
            guard isHidden else { return true }   // up already: it stays as it is
            let letters = self.letters
            letters.title.text = words.title
            letters.year.text = words.year
            letters.year.isHidden = words.year == nil
            backgroundColor = RemediaTypeCover.neutral
            isHidden = false
            fitTitle()
            takeColour()
            return true
        }

        /// A cover put up before its tile was laid out learns its width here: the title's type is set
        /// before the letters are laid out, so they are laid out in it.
        override func layoutSubviews() {
            fitTitle()
            super.layoutSubviews()
        }

        /// Sets the title in the type its longest word leaves it, on the line the cover has now.
        private func fitTitle() {
            let line = bounds.width - 2 * RemediaTypeCover.side
            guard !isHidden, line > 0, let title = words?.title else { return }
            let name = letters.title
            let size = RemediaTypeCover.titleSize(of: title, onALineOf: line)
            if name.font.pointSize != size { name.font = RemediaTypeCover.titleFont(size) }
        }

        /// Takes the cover down at once: the tile was given another title, or was handed on.
        func hide() {
            asking?.cancel()
            asking = nil
            layer.removeAllAnimations()   // a colour on its way in
            // And the dissolve this cover began, if it is still under way in the view the cover lies
            // in: its picture of the cover would fade over the tile's next title. That one alone:
            // the tile's other views lie in the same view, and a dissolve of theirs is not ours to stop.
            // It counts for a tile given another title in place: one handed on has no dissolve left
            // once it is prepared for reuse, whatever is done here (seen in this cover's tests).
            if let dissolve, let around = superview?.layer,
               let key = around.animationKeys()?.first(where: { around.animation(forKey: $0) === dissolve }) {
                around.removeAnimation(forKey: key)
            }
            dissolve = nil
            isHidden = true
        }

        /// The poster has come, under the cover: the cover dissolves away over it. With Reduce
        /// Motion on, or off screen, it is simply gone.
        func giveWay() {
            guard !isHidden else { return }
            asking?.cancel()
            asking = nil
            let around: UIView = superview ?? self
            let before = RemediaTypeCover.transitions(in: around.layer)
            RemediaMotion.swap(in: around) { self.isHidden = true }
            // The dissolve that began just now, if one did: a transition that was not under way before.
            dissolve = RemediaTypeCover.transitions(in: around.layer).first { began in !before.contains { $0 === began } }
        }

        /// The title the cover says while it is up. A cover that is down has no letters to ask.
        var titleShown: String? { isHidden ? nil : letters.title.text }
        /// The year under it.
        var yearShown: String? { isHidden || letters.year.isHidden ? nil : letters.year.text }

        /// A cover put up before its tile was on screen asks for its colour once it is.
        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window != nil, !isHidden { takeColour() }
        }

        /// The ground's colour: the one kept for this backdrop, else at once from what the image
        /// cache holds of the backdrop in memory (the small copy of an earlier visit, or the copy a
        /// card has shown), else from the small copy, asked for once the cover is on screen. Until
        /// it has one the ground is neutral. A picture is averaged on the main thread, and one a
        /// card left in memory is 900 pixels wide: so the colour read from it is kept with the
        /// backdrop's address, and read again only for another backdrop.
        private func takeColour() {
            guard let backdrop = words?.backdrop else { return }
            if let kept, kept.backdrop == backdrop {
                backgroundColor = kept.ground
                return
            }
            let cache = ImageCacheManager.shared
            let small = ArtworkSizing.fitted(backdrop, maxPixel: RemediaTypeCover.sample)
            if let held = cache.cachedImage(for: small) ?? cache.cachedImage(for: backdrop) {
                let ground = RemediaTypeCover.ground(of: held) ?? RemediaTypeCover.neutral
                kept = (backdrop: backdrop, ground: ground)
                backgroundColor = ground
                return
            }
            // A server that sizes nothing would send the whole backdrop: too much for a colour.
            guard small != backdrop, window != nil, asking == nil else { return }
            asking = Task { [weak self] in
                let picture = await cache.image(for: small)
                // Cancelled when the cover came down: this colour is not the next title's.
                guard let self, !Task.isCancelled else { return }
                self.asking = nil
                guard let picture, let ground = RemediaTypeCover.ground(of: picture) else { return }
                self.kept = (backdrop: backdrop, ground: ground)
                RemediaMotion.animate(RemediaMotion.quick) { self.backgroundColor = ground }
            }
        }
    }
}
