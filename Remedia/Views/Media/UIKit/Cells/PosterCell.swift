// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2025-2026 Bain Gurley

// Poster hub cell wrapping `TVPosterView` for native focus motion.
// Caption stays nil: a set caption reserves bottom space even while hidden and crops 2:3 posters.
// Overlays sit in a sibling `overlayContainer` that copies the poster's mask and focus scale,
// because subviews added to `posterView.imageView` do not render.

import UIKit
import TVUIKit

@MainActor
final class PosterCell: UICollectionViewCell {
    static let reuseID = "PosterCell"

    private let posterView = TVPosterView()
    // Remedia: the cover's light on the shelf while it has focus, under the poster.
    private let remediaGlow = RemediaPosterGlow.View()
    private var remediaFocused = false
    // Remedia: a film or a show with no poster wears a cover set in type, where the failure card stood.
    private let remediaCover = RemediaTypeCover.View()

    /// Hosts the overlays; its transform follows the poster's focus zoom in `didUpdateFocus`.
    private let overlayContainer = UIView()

    private let watchedBadge = PosterWatchedBadge()
    private let sourceBadge = SourceBadgeView(style: .onArtwork)
    /// The edition ("Director's Cut"), so two editions sharing a poster tell apart.
    private let editionBadge = SourceBadgeView(style: .onArtwork)
    /// Top-leading column: the server badge.
    private let topBadges = UIStackView()
    /// Top-trailing column: unwatched count, then edition badge.
    private let trailingBadges = UIStackView()
    private let failureIcon = UIImageView()
    /// The title on the failure card, so an item with no artwork is still named.
    private let failureTitle = UILabel()
    private let progressInfoBar = MediaProgressInfoBar()

    /// Apple-style watched glyph, bottom-left (the progress bar's slot).
    private let watchedGlyph = WatchedGlyphView()

    /// Glass card shown in place of the bare `TVPosterView` gray while the
    /// artwork loads (and on a genuine load failure, with the faint type icon
    /// on top). Plain view, not a blur — a UIVisualEffectView per cell is a
    /// measured perf cost (see `bottomInfoBlur`).
    private let placeholderPanel = UIView()
    private let loadingSpinner = UIActivityIndicatorView(style: .large)
    /// Delays the spinner so a fast cache hit doesn't flash it on scroll.
    private var spinnerDelayTask: Task<Void, Never>?
    /// Bottom-quarter blur under the info bar, in-progress items only. Created lazily:
    /// a UIVisualEffectView per cell was a measured part of the launch snapshot apply.
    private var bottomInfoBlur: BottomInfoBlurView?

    @discardableResult
    private func ensureBottomInfoBlur() -> BottomInfoBlurView {
        if let existing = bottomInfoBlur { return existing }
        let blur = BottomInfoBlurView()
        blur.translatesAutoresizingMaskIntoConstraints = false
        // Under the info bar in z-order.
        overlayContainer.insertSubview(blur, belowSubview: progressInfoBar)
        NSLayoutConstraint.activate([
            blur.leadingAnchor.constraint(equalTo: overlayContainer.leadingAnchor),
            blur.trailingAnchor.constraint(equalTo: overlayContainer.trailingAnchor),
            blur.bottomAnchor.constraint(equalTo: overlayContainer.bottomAnchor),
            blur.heightAnchor.constraint(equalTo: overlayContainer.heightAnchor, multiplier: 0.25)
        ])
        bottomInfoBlur = blur
        return blur
    }

    private var failureTitleText: String?
    /// The title showing on the failure card (tests).
    // Remedia: or on the cover set in type that stands in the card's place.
    var failureTitleShown: String? { remediaCover.titleShown ?? (failureTitle.isHidden ? nil : failureTitle.text) }

    private var imageLoadTask: Task<Void, Never>?
    private var currentURL: URL?
    /// True once real artwork is showing. `posterView.image` is never nil
    /// (see `blankArtwork`), so it cannot answer this.
    private var hasArtwork = false {
        didSet { remediaFocusChanged(remediaFocused) }   // Remedia: the cover's light follows the cover itself
    }

    /// Stand-in for missing artwork. TVPosterView drops its focus-growth inset with a nil image,
    /// and keeps the geometry it derived from the stand-in when a cover of the same aspect replaces
    /// it, so a small square stand-in left square covers focusing as a sliver. Tile-sized.
    static let blankArtwork = blank(for: MediaRowMetrics.poster)
    private static let blankMusicArtwork = blank(for: MediaRowMetrics.music)

    static func blank(for tile: MediaRowMetrics.Tile) -> UIImage {
        // Remedia: at 8 bits a channel (RemediaCastPhotos.format says why), where the format was the
        // screen's own: every poster shows this stand-in in its TVPosterView until its artwork comes.
        UIGraphicsImageRenderer(size: tile.art, format: RemediaCastPhotos.format(scale: 1)).image { _ in }
    }

    private var tileBlankArtwork: UIImage { tile.art == MediaRowMetrics.music.art ? Self.blankMusicArtwork : Self.blankArtwork }

    /// The system image corner on tvOS 26.
    private let cornerRadius: CGFloat = 20
    /// The tile the cell shows; the host view is TVUIKit's focused size (`hostSize`).
    private var tile = MediaRowMetrics.poster

    /// Swappable so music tiles render the 1:1 square lockup instead of the
    /// 2:3 poster one. Set per item in `configure(...)`.
    private var posterWidthConstraint: NSLayoutConstraint!
    private var posterHeightConstraint: NSLayoutConstraint!
    // Remedia: keeps the art above an optional Related caption.
    private lazy var posterCenterYConstraint = posterView.centerYAnchor.constraint(equalTo: contentView.centerYAnchor)

    override init(frame: CGRect) {
        super.init(frame: frame)
        setUp()
    }

    required init?(coder: NSCoder) { fatalError() }

    private func setUp() {
        contentView.clipsToBounds = false
        clipsToBounds = false

        // Stable identifier for focus diagnostics / UI automation.
        accessibilityIdentifier = "hub.poster.cell.9f27c1"

        // No resting drop shadow, matching the Apple TV app.

        posterView.translatesAutoresizingMaskIntoConstraints = false
        posterView.image = Self.blankArtwork
        contentView.addSubview(posterView)
        RemediaPosterGlow.place(remediaGlow, under: posterView, in: contentView)   // Remedia: the cover's light, under the poster

        // Overlay container clipped to the same rounded rect as the poster.
        overlayContainer.translatesAutoresizingMaskIntoConstraints = false
        overlayContainer.isUserInteractionEnabled = false
        overlayContainer.clipsToBounds = true
        overlayContainer.layer.cornerRadius = cornerRadius
        overlayContainer.layer.cornerCurve = .continuous
        contentView.addSubview(overlayContainer)

        // Placeholder (backmost): covers TVPosterView's bare gray while artwork loads.
        placeholderPanel.translatesAutoresizingMaskIntoConstraints = false
        placeholderPanel.isUserInteractionEnabled = false
        placeholderPanel.backgroundColor = UIColor(white: 0.12, alpha: 1.0)
        placeholderPanel.layer.cornerRadius = cornerRadius
        placeholderPanel.layer.cornerCurve = .continuous
        placeholderPanel.layer.borderWidth = 1
        placeholderPanel.layer.borderColor = UIColor.white.withAlphaComponent(0.08).cgColor
        placeholderPanel.isHidden = true
        overlayContainer.addSubview(placeholderPanel)
        // Remedia: the cover set in type lies right over the glass card, so all the tile adds after it is drawn over it.
        RemediaTypeCover.place(remediaCover, over: placeholderPanel)

        loadingSpinner.translatesAutoresizingMaskIntoConstraints = false
        loadingSpinner.color = UIColor.white.withAlphaComponent(0.7)
        loadingSpinner.hidesWhenStopped = true
        overlayContainer.addSubview(loadingSpinner)

        // (The blur band is created lazily — see ensureBottomInfoBlur.)
        progressInfoBar.translatesAutoresizingMaskIntoConstraints = false
        progressInfoBar.isHidden = true; bottomInfoBlur?.isHidden = true
        overlayContainer.addSubview(progressInfoBar)

        // Unwatched count then edition badge: top-trailing, 10pt inset. Hidden badges collapse.
        watchedBadge.isHidden = true
        trailingBadges.translatesAutoresizingMaskIntoConstraints = false
        trailingBadges.axis = .vertical
        trailingBadges.alignment = .trailing
        trailingBadges.spacing = 6
        trailingBadges.addArrangedSubview(watchedBadge)
        trailingBadges.addArrangedSubview(editionBadge)
        overlayContainer.addSubview(trailingBadges)

        // Server badge: top-leading, 10pt inset.
        topBadges.translatesAutoresizingMaskIntoConstraints = false
        topBadges.axis = .vertical
        topBadges.alignment = .leading
        topBadges.spacing = 6
        topBadges.addArrangedSubview(sourceBadge)
        overlayContainer.addSubview(topBadges)

        // Failure icon: centred. Hidden by default; visible only when the
        // image load fails or the source URL is missing.
        failureIcon.translatesAutoresizingMaskIntoConstraints = false
        failureIcon.contentMode = .scaleAspectFit
        failureIcon.tintColor = UIColor.white.withAlphaComponent(0.3)
        failureIcon.isHidden = true
        overlayContainer.addSubview(failureIcon)

        failureTitle.translatesAutoresizingMaskIntoConstraints = false
        failureTitle.font = .systemFont(ofSize: 24, weight: .medium)
        failureTitle.textColor = UIColor.white.withAlphaComponent(0.6)
        failureTitle.textAlignment = .center
        failureTitle.numberOfLines = 4
        failureTitle.isHidden = true
        overlayContainer.addSubview(failureTitle)

        // Watched glyph: bottom-left, same slot as the progress bar / play icon.
        watchedGlyph.isHidden = true
        overlayContainer.addSubview(watchedGlyph)

        posterWidthConstraint = posterView.widthAnchor.constraint(equalToConstant: tile.hostSize.width)
        posterHeightConstraint = posterView.heightAnchor.constraint(equalToConstant: tile.hostSize.height)
        NSLayoutConstraint.activate([
            posterCenterYConstraint,   // Remedia: kept, so a caption band can lift the art
            posterView.centerXAnchor.constraint(equalTo: contentView.centerXAnchor),
            posterWidthConstraint,
            posterHeightConstraint,

            // Pin to TVPosterView's IMAGE surface, not its outer frame: the
            // frame reserves room for focus growth, so the resting picture is
            // smaller and an overlay on the outer frame hangs off it.
            overlayContainer.topAnchor.constraint(equalTo: posterView.imageView.topAnchor),
            overlayContainer.bottomAnchor.constraint(equalTo: posterView.imageView.bottomAnchor),
            overlayContainer.leadingAnchor.constraint(equalTo: posterView.imageView.leadingAnchor),
            overlayContainer.trailingAnchor.constraint(equalTo: posterView.imageView.trailingAnchor),

            // Same slot as ContinueWatchingCell's status row.
            progressInfoBar.leadingAnchor.constraint(equalTo: overlayContainer.leadingAnchor,
                                                     constant: MediaProgressInfoBar.leadingInset),
            progressInfoBar.trailingAnchor.constraint(equalTo: overlayContainer.trailingAnchor,
                                                      constant: -MediaProgressInfoBar.leadingInset),
            progressInfoBar.centerYAnchor.constraint(equalTo: overlayContainer.bottomAnchor,
                                                     constant: -MediaProgressInfoBar.centerFromBottom),

            trailingBadges.topAnchor.constraint(equalTo: overlayContainer.topAnchor, constant: 10),
            trailingBadges.trailingAnchor.constraint(equalTo: overlayContainer.trailingAnchor, constant: -10),
            trailingBadges.leadingAnchor.constraint(greaterThanOrEqualTo: overlayContainer.leadingAnchor, constant: 10),
            topBadges.topAnchor.constraint(equalTo: overlayContainer.topAnchor, constant: 10),
            topBadges.leadingAnchor.constraint(equalTo: overlayContainer.leadingAnchor, constant: 10),
            topBadges.trailingAnchor.constraint(lessThanOrEqualTo: overlayContainer.trailingAnchor, constant: -10),

            failureIcon.centerXAnchor.constraint(equalTo: overlayContainer.centerXAnchor),
            failureIcon.centerYAnchor.constraint(equalTo: overlayContainer.centerYAnchor),
            failureIcon.widthAnchor.constraint(equalToConstant: 32),
            failureIcon.heightAnchor.constraint(equalToConstant: 32),
            failureTitle.topAnchor.constraint(equalTo: failureIcon.bottomAnchor, constant: 12),
            failureTitle.leadingAnchor.constraint(equalTo: overlayContainer.leadingAnchor, constant: 16),
            failureTitle.trailingAnchor.constraint(equalTo: overlayContainer.trailingAnchor, constant: -16),

            // Glass placeholder fills the image surface; spinner centered on it.
            placeholderPanel.topAnchor.constraint(equalTo: overlayContainer.topAnchor),
            placeholderPanel.bottomAnchor.constraint(equalTo: overlayContainer.bottomAnchor),
            placeholderPanel.leadingAnchor.constraint(equalTo: overlayContainer.leadingAnchor),
            placeholderPanel.trailingAnchor.constraint(equalTo: overlayContainer.trailingAnchor),
            loadingSpinner.centerXAnchor.constraint(equalTo: overlayContainer.centerXAnchor),
            loadingSpinner.centerYAnchor.constraint(equalTo: overlayContainer.centerYAnchor),

            // Watched glyph shares the progress bar's bottom-left anchor.
            watchedGlyph.leadingAnchor.constraint(equalTo: overlayContainer.leadingAnchor,
                                                  constant: MediaProgressInfoBar.leadingInset),
            watchedGlyph.centerYAnchor.constraint(equalTo: overlayContainer.bottomAnchor,
                                                  constant: -MediaProgressInfoBar.centerFromBottom)
        ])
    }

    // MARK: - Focus zoom sync

    /// The overlay doesn't follow the poster's focus growth, so mirror the tile's
    /// here; the host's own growth is trimmed to the tile's by `focusScale`.
    override func didUpdateFocus(in context: UIFocusUpdateContext,
                                 with coordinator: UIFocusAnimationCoordinator) {
        super.didUpdateFocus(in: context, with: coordinator)
        let nowFocused = context.nextFocusedView === self
                      || context.nextFocusedView?.isDescendant(of: self) == true
        remediaFocusChanged(nowFocused)   // Remedia: the cover's light comes once focus rests, and goes at once
        let artSize = posterView.imageView.bounds.size
        let longSide = max(artSize.width, artSize.height)
        let scale = longSide > 0 ? 1 + tile.growth.height / longSide : 1.1
        // Remedia: a collection's stack of covers follows its cover's growth, and fans out once focus has rested.
        RemediaCollectionFan.focusChanged(nowFocused, in: contentView, with: coordinator)
        coordinator.addCoordinatedAnimations({
            self.posterView.transform = nowFocused ? self.tile.focusScale : .identity
            self.progressInfoBar.setFocused(nowFocused)
            self.overlayContainer.transform = nowFocused
                ? CGAffineTransform(scaleX: scale, y: scale)
                : .identity
        }, completion: { [weak self] in
            guard let self, !nowFocused else { return }
            // TVPosterView's own unfocus sometimes leaves the poster enlarged; enforce the end state.
            self.resetStaleFocusAppearance()
        })
    }

    // Remedia: the light off the cover: only with the cover itself showing. Called again
    // each time the cover changes, so a cover that lands in focus casts its light, and none is left
    // over a loading or failure card.
    func remediaFocusChanged(_ focused: Bool) {
        remediaFocused = focused
        // Remedia: the cards behind a collection's cover are darker copies of it, while it has one.
        RemediaCollectionFan.lead(hasArtwork ? posterView.image : nil, in: contentView)
        guard focused, hasArtwork, let cover = posterView.image else { return remediaGlow.hide() }
        remediaGlow.show(RemediaPosterGlow.colour(of: cover))
    }

    /// Whether the cover's light is on, or on its way in (tests).
    var remediaGlowShows: Bool { remediaGlow.isShowing }

    /// Clears a focused look TVPosterView left behind: its unfocus animation sometimes never runs
    /// (focus left into a presented carousel), stranding the scale and parallax. No-op while focused,
    /// since the completion can fire after focus has returned.
    func resetStaleFocusAppearance() {
        guard !isFocused else { return }
        func clear(_ v: UIView) {
            if !v.transform.isIdentity { v.transform = .identity }
            if !CATransform3DIsIdentity(v.layer.transform) { v.layer.transform = CATransform3DIdentity }
            v.motionEffects.forEach { v.removeMotionEffect($0) }
            v.subviews.forEach(clear)
        }
        clear(posterView)
        overlayContainer.transform = .identity
    }

    // MARK: - Configure

    /// MediaItem path. All artwork URLs are already resolved — no serverURL/token needed.
    /// The cover a tile of `item` shows. Episodes prefer the grandparent (show) poster so hub rows render
    /// show art instead of letterboxed episode stills.
    // Remedia: shared with the lists that fetch a tile's cover ahead (RemediaTilePrefetch).
    static func cover(of item: MediaItem) -> URL? { item.grandparentArtwork?.poster ?? item.artwork.poster }

    func configure(item: MediaItem, relatedReason: RemediaRelatedReason? = nil, relatedCaptionHeight: CGFloat = 0) {
        // Remedia: the shelf reserves one caption band for every tile, including ones without a reason.
        // VoiceOver says the title, and the reason after it.
        setRelatedReason(relatedReason, height: relatedCaptionHeight)
        posterView.accessibilityLabel = relatedReason.map { item.title + ", " + $0.text } ?? item.title
        sourceBadge.text = nil
        RemediaHoldArc.offer(item, on: self)   // Remedia: a held Select traces a corner of the cover, where a hold opens this title's menu
        setSquare(item.isMusic == true)
        let url = Self.cover(of: item)   // Remedia: one place says which cover, which a list fetches ahead too (RemediaTilePrefetch)
        failureTitleText = item.title
        remediaCover.words = RemediaTypeCover.words(for: item)   // Remedia: what its cover says, should it have no poster
        setEdition(item.editionTitle)
        // Remedia: a collection's tile stands on a stack of covers. Before its cover is asked for:
        // the cover's landing is what tells the stack of it.
        RemediaCollectionFan.show(item, focused: remediaFocused, behind: posterView, in: contentView)
        loadImage(from: url, failureKind: item.kind)
        configureProgressBar(item: item)
        configureWatchedBadge(item: item)
        RemediaPlusMark.show(for: item, in: trailingBadges)   // Remedia: a plus on a title the library does not have, a clock once it is asked for
    }

    /// Names the item's server; call after `configure` (which never adds one).
    func setSourceBadge(_ text: String?) { sourceBadge.text = text }

    // Remedia: only Related uses this caption; configure and reuse both clear it.
    private func setRelatedReason(_ reason: RemediaRelatedReason?, height: CGFloat = 0) {
        RemediaRelatedCaption.place(in: contentView, reason: reason)
        posterCenterYConstraint.constant = -height / 2
    }

    /// The badge's text while it shows (tests).
    var sourceBadgeText: String? { sourceBadge.isHidden ? nil : sourceBadge.text }

    private func setEdition(_ edition: String?) {
        editionBadge.text = MediaItem.shortEdition(edition)
    }

    /// The edition badge's text while it shows (tests).
    var editionBadgeText: String? { editionBadge.isHidden ? nil : editionBadge.text }

    /// Music tiles are 1:1 square; everything else keeps the 2:3 poster ratio.
    private func setSquare(_ square: Bool) {
        tile = square ? MediaRowMetrics.music : MediaRowMetrics.poster
        let host = tile.hostSize
        if posterHeightConstraint.constant != host.height {
            posterWidthConstraint.constant = host.width
            posterHeightConstraint.constant = host.height
        }
        if !hasArtwork { posterView.image = tileBlankArtwork }
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        remediaFocusChanged(false)   // Remedia: a cell handed on has no focus and no light
        resetContent()
        contentView.setReorderWiggle(false)
    }

    /// Blank glass card for a library-grid slot whose page has not loaded.
    /// A slot flips to a real item through `reconfigureItems` on the same
    /// cell, and back to this on a sort reset, so clear the previous
    /// occupant here rather than assume `prepareForReuse` ran.
    func configurePlaceholder() {
        resetContent()
        placeholderPanel.isHidden = false
    }

    private func resetContent() {
        // Remedia: a cell handed on has no caption and no spoken title of the one before.
        setRelatedReason(nil)
        posterView.accessibilityLabel = nil
        remediaCover.words = nil   // Remedia: nor the cover set in type of the one before
        imageLoadTask?.cancel()
        imageLoadTask = nil
        cancelSpinnerDelay()
        loadingSpinner.stopAnimating()
        placeholderPanel.isHidden = true
        currentURL = nil
        clearArtwork()
        RemediaCollectionFan.show(nil, behind: posterView, in: contentView)   // Remedia: a cell handed on, or emptied, has no stack of covers
        progressInfoBar.isHidden = true; bottomInfoBlur?.isHidden = true
        progressInfoBar.reset()
        watchedBadge.isHidden = true
        RemediaPlusMark.show(for: nil, in: trailingBadges)   // Remedia: a cell handed on starts with no mark
        sourceBadge.text = nil
        RemediaHoldArc.offer(nil, on: self)   // Remedia: a cell handed on promises no menu, and keeps no arc of the hold before
        editionBadge.text = nil
        watchedGlyph.isHidden = true
        failureIcon.isHidden = true
        failureIcon.image = nil
        failureTitle.isHidden = true
        failureTitle.text = nil
        // A recycled cell must not inherit a prior occupant's stranded focus
        // (enlarged) appearance — clear any leftover scale transform.
        resetStaleFocusAppearance()
    }

    // MARK: - Image load

    /// MediaItem path: resolves the failure icon via MediaKind then delegates.
    private func loadImage(from url: URL?, failureKind: MediaKind) {
        loadImage(from: url, failureIcon: failureIconImage(for: failureKind))
    }

    private func loadImage(from url: URL?, failureIcon: UIImage?) {
        // Remedia: the same picture asked for again while its load is in flight keeps that load.
        // Before, it was cancelled and another begun, and the cancelled one, coming back with no picture,
        // put the failure card up until the second had landed. A picture that is in memory by now is
        // painted below, in this pass, as it always was.
        if let url, url == currentURL, imageLoadTask != nil,
           ImageCacheManager.shared.cachedImage(for: url) == nil { return }
        imageLoadTask?.cancel()
        guard let url else {
            clearArtwork()
            currentURL = nil
            showPlaceholderFailure(failureIcon)
            return
        }
        if currentURL == url, hasArtwork {
            hidePlaceholder()
            return
        }
        currentURL = url
        // Memory hit paints in this pass, so a tile realized for a carousel
        // exit has artwork to fly to.
        if let cached = ImageCacheManager.shared.cachedImage(for: url) {
            posterView.image = cached
            hasArtwork = true
            hidePlaceholder()
            return
        }
        // Remedia: the picture showing, if any, is another title's from here on: a slot of a list given
        // another title in place, with no `prepareForReuse`. Left set, the same title given again once its
        // picture was in memory, and before this load of it had come back, took the old picture for its
        // own: the load was cancelled above and the poster stayed on the title before's.
        hasArtwork = false
        // Glass panel up immediately (covers the bare gray); the load now
        // retries transient failures internally, so the spinner simply rides
        // the single await until the artwork resolves or genuinely fails.
        showPlaceholderLoading()
        let key = url.absoluteString as AnyHashable
        imageLoadTask = Task { [weak self] in
            let image: UIImage? = await Perf.interval(.imageDecode, key: key) {
                await ImageCacheManager.shared.image(for: url)
            }
            await MainActor.run {
                guard let self, self.currentURL == url else { return }
                // Remedia: a cancelled load has no say in what the cell shows. The cell was handed on,
                // or painted this picture from memory, and "no picture" from a load that was stopped
                // is no failure: it put the failure card up over the load, or the picture, after it.
                guard !Task.isCancelled else { return }
                // Remedia: this load is over, so it is none to keep: given the same picture again, the
                // cell asks for it again, as it did after a load that had failed.
                self.imageLoadTask = nil
                if let image {
                    self.posterView.image = image
                    self.hasArtwork = true
                    self.hidePlaceholder()
                } else {
                    self.clearArtwork()
                    self.showPlaceholderFailure(failureIcon)
                }
            }
        }
    }

    private func clearArtwork() {
        posterView.image = tileBlankArtwork
        hasArtwork = false
    }

    /// Glass panel + (delayed) spinner while the artwork loads/retries.
    private func showPlaceholderLoading() {
        // Remedia: a cover set in type stays as it is while its title's poster is asked for again.
        guard remediaCover.isHidden else { return }
        placeholderPanel.isHidden = false
        failureIcon.isHidden = true
        failureTitle.isHidden = true
        // Delay the spinner so a fast cache hit doesn't flash it on scroll.
        cancelSpinnerDelay()
        spinnerDelayTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 150_000_000)
            guard let self, !Task.isCancelled else { return }
            if !self.placeholderPanel.isHidden, !self.hasArtwork {
                self.loadingSpinner.startAnimating()
            }
        }
    }

    /// Glass panel + faint type icon after a genuine (post-retry) failure.
    private func showPlaceholderFailure(_ icon: UIImage?) {
        cancelSpinnerDelay()
        loadingSpinner.stopAnimating()
        placeholderPanel.isHidden = false
        failureIcon.image = icon
        failureIcon.isHidden = false
        failureTitle.text = failureTitleText
        failureTitle.isHidden = (failureTitleText ?? "").isEmpty
        // Remedia: a film or a show wears its cover set in type where the card's glyph and title were.
        if remediaCover.show() { failureIcon.isHidden = true; failureTitle.isHidden = true }
    }

    /// Artwork resolved — tear the placeholder down.
    private func hidePlaceholder() {
        cancelSpinnerDelay()
        loadingSpinner.stopAnimating()
        placeholderPanel.isHidden = true
        failureIcon.isHidden = true
        failureTitle.isHidden = true
        remediaCover.giveWay()   // Remedia: the poster dissolves in over a cover set in type
    }

    private func cancelSpinnerDelay() {
        spinnerDelayTask?.cancel()
        spinnerDelayTask = nil
    }

    /// MediaItem failure icon — maps MediaKind to a system image name.
    private func failureIconImage(for kind: MediaKind) -> UIImage? {
        let name: String
        switch kind {
        case .movie:   name = "film"
        case .show:    name = "tv"
        case .season:  name = "number.square"
        case .episode: name = "play.rectangle"
        case .person:  name = "person"
        default:       name = "photo"
        }
        return UIImage(systemName: name)?
            .withConfiguration(UIImage.SymbolConfiguration(pointSize: 32, weight: .light))
    }

    // MARK: - Progress bar

    private func configureProgressBar(item: MediaItem) {
        // MediaItem has no audio kind equivalent; only person/collection/playlist are
        // "no progress" -- treat anything without a runtime as suppressed.
        guard item.kind != .person, item.kind != .collection, item.kind != .playlist else {
            progressInfoBar.isHidden = true; bottomInfoBlur?.isHidden = true
            progressInfoBar.reset()
            return
        }
        let offset = item.userState.viewOffset
        let fraction: Double
        if let rt = item.runtime, rt > 0 {
            fraction = offset / rt
        } else {
            fraction = 0
        }
        if fraction > 0 && fraction < 1 {
            progressInfoBar.isHidden = false; ensureBottomInfoBlur().isHidden = false
            progressInfoBar.configure(item: item)
        } else {
            progressInfoBar.isHidden = true; bottomInfoBlur?.isHidden = true
            progressInfoBar.reset()
        }
    }

    // MARK: - Watched badge

    private func configureWatchedBadge(item: MediaItem) {
        // Watched is a video concept only. Music (artist/album/track map to
        // .unknown), people, and collections never get a watched indicator.
        switch item.kind {
        case .movie, .show, .season, .episode: break
        default:
            hideWatchedIndicators()
            return
        }
        // Shows: unwatched count pill (top-right), or fully-watched glyph.
        if item.kind == .show, let cp = item.childProgress, cp.total > 0 {
            let unwatched = cp.total - cp.played
            if unwatched > 0 {
                showUnwatchedCount(unwatched)
                return
            }
            showWatchedGlyph()   // all episodes played
            return
        }
        // Movies/episodes: the glyph shows only when watched AND not in progress.
        // An item with an active resume point shows the progress bar instead:
        // one or the other, never both.
        if isFullyWatched(item) {
            showWatchedGlyph()
            return
        }
        hideWatchedIndicators()
    }

    /// Uses the same `0 < fraction < 1` in-progress test as `configureProgressBar(item:)`, so
    /// the watched glyph and the progress bar are mutually exclusive.
    private func isFullyWatched(_ item: MediaItem) -> Bool {
        guard item.userState.isPlayed else { return false }
        if let rt = item.runtime, rt > 0 {
            let fraction = item.userState.viewOffset / rt
            if fraction > 0, fraction < 1 { return false }   // in progress → bar wins
        }
        return true
    }

    // MARK: - Watched indicators

    /// Fully watched → Apple-style rewatch glyph, bottom-left (same slot as the
    /// play icon + progress bar). The top-right pill is for *unwatched* shows
    /// only, so it's hidden here. No legibility band — the glyph relies on its
    /// own soft shadow.
    private func showWatchedGlyph() {
        watchedGlyph.isHidden = false
        watchedBadge.isHidden = true
    }

    /// Unwatched TV show → blue count pill, top-right.
    private func showUnwatchedCount(_ count: Int) {
        watchedBadge.setStyle(.unwatchedCount(count))
        watchedBadge.isHidden = false
        watchedGlyph.isHidden = true
    }

    private func hideWatchedIndicators() {
        watchedBadge.isHidden = true
        watchedGlyph.isHidden = true
    }
}

// MARK: - Unwatched-count badge

/// Top-trailing blue pill with an in-progress show's unwatched-episode count.
@MainActor
final class PosterWatchedBadge: UIView {
    enum Style {
        case unwatchedCount(Int)
    }

    private let pillLabel = UILabel()
    private let pillBackground = UIView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        backgroundColor = .clear

        // Blue capsule with N text.
        pillBackground.translatesAutoresizingMaskIntoConstraints = false
        pillBackground.backgroundColor = .systemBlue
        pillBackground.layer.cornerRadius = 10
        pillBackground.layer.cornerCurve = .continuous
        pillBackground.layer.shadowColor = UIColor.black.cgColor
        pillBackground.layer.shadowOpacity = 0.3
        pillBackground.layer.shadowRadius = 4
        pillBackground.layer.shadowOffset = CGSize(width: 0, height: 2)
        addSubview(pillBackground)

        pillLabel.translatesAutoresizingMaskIntoConstraints = false
        pillLabel.font = .systemFont(ofSize: 12, weight: .bold)
        pillLabel.textColor = .white
        pillBackground.addSubview(pillLabel)

        NSLayoutConstraint.activate([
            pillLabel.topAnchor.constraint(equalTo: pillBackground.topAnchor, constant: 4),
            pillLabel.bottomAnchor.constraint(equalTo: pillBackground.bottomAnchor, constant: -4),
            pillLabel.leadingAnchor.constraint(equalTo: pillBackground.leadingAnchor, constant: 8),
            pillLabel.trailingAnchor.constraint(equalTo: pillBackground.trailingAnchor, constant: -8),

            pillBackground.topAnchor.constraint(equalTo: topAnchor),
            pillBackground.bottomAnchor.constraint(equalTo: bottomAnchor),
            pillBackground.leadingAnchor.constraint(equalTo: leadingAnchor),
            pillBackground.trailingAnchor.constraint(equalTo: trailingAnchor)
        ])
    }

    required init?(coder: NSCoder) { fatalError() }

    // Remedia: the pill's shadow drawn from a path, so it is not rendered offscreen each frame.
    override func layoutSubviews() {
        super.layoutSubviews()
        pillBackground.layer.shadowPath = UIBezierPath(roundedRect: bounds, cornerRadius: pillBackground.layer.cornerRadius).cgPath
    }

    func setStyle(_ style: Style) {
        switch style {
        case .unwatchedCount(let count):
            pillLabel.text = "\(count)"
        }
    }
}

extension PosterCell: PreviewSourceTile {
    var previewArtworkView: UIView { overlayContainer }
    var previewCornerRadius: CGFloat { cornerRadius }
    var previewArtworkLoaded: Bool { hasArtwork }
}
