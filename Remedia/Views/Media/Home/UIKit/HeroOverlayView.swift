// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2025-2026 Bain Gurley

// Home hero overlay: `MediaItemHeroOverlayView` (the slide, HeroButtonRowView and paging dots) and
// its timer. Paging is the Apple TV app's: new metadata fades in over 0.55 s after a 0.4 s delay
// during the 1 s slide. Auto-advances every 8 s while focused or at the top. The backdrop is a
// sibling `HeroBackdropView`, driven by `onIndexChanged`.

import UIKit

@MainActor
final class HeroOverlayView: UIView {

    var onFocusEntered: (() -> Void)?
    /// False while something covers Home (a player, a preview): the timer
    /// then waits for the next interval instead of paging unseen.
    var autoAdvanceGate: (() -> Bool)?

    private let overlay = MediaItemHeroOverlayView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        // Stable identifier for focus diagnostics / UI automation.
        accessibilityIdentifier = "home.hero.overlay.9f27c1"
        overlay.translatesAutoresizingMaskIntoConstraints = false
        addSubview(overlay)
        NSLayoutConstraint.activate([
            overlay.topAnchor.constraint(equalTo: topAnchor),
            overlay.bottomAnchor.constraint(equalTo: bottomAnchor),
            overlay.leadingAnchor.constraint(equalTo: leadingAnchor),
            overlay.trailingAnchor.constraint(equalTo: trailingAnchor)
        ])
        overlay.onPaged = { [weak self] in self?.updateAutoAdvanceTimer() }
    }

    required init?(coder: NSCoder) { fatalError() }

    // MARK: - Configure

    func configure(
        mediaItems: [MediaItem],
        initialIndex: Int,
        onIndexChanged: @escaping (Int, MediaItem, HeroPageDirection) -> Void,
        onPlay: @escaping (MediaItem) -> Void,
        onInfo: @escaping (MediaItem) -> Void,
        badge: ((MediaItem) -> String?)? = nil
    ) {
        overlay.badge = badge
        overlay.configure(items: mediaItems, initialIndex: initialIndex,
                          onIndexChanged: onIndexChanged, onPlay: onPlay, onInfo: onInfo)
        updateAutoAdvanceTimer()
    }

    // MARK: - Scroll

    /// Apple's showcase transition: as the page scrolls from the hero (`p` 1)
    /// to the shelves (`p` 0), the text and dots rise faster than the content.
    func applyShowcase(_ p: CGFloat) {
        overlay.applyShowcase(p)
        let wasAtTop = showcasePercentage == 1
        showcasePercentage = p
        if wasAtTop != (p == 1) { updateAutoAdvanceTimer() }
    }

    /// Apple lifts 120 from a stack resting ~30 pt lower than ours; 80 puts the
    /// buttons where Apple's sit on the first shelf (y ~120).
    static let showcaseTextLift: CGFloat = 80

    // MARK: - Auto-advance

    private var focusInHero = false
    private var showcasePercentage: CGFloat = 1
    private var autoAdvanceTimer: Timer?

    // Remedia: a title rested on plays its clips in the top picture (`RemediaHeroPreview`). It
    // is told when focus comes and goes, keeps the eight seconds from running while a clip's picture
    // shows, and moves the page on when the title's clips are over.
    var remediaFocusChanged: ((Bool) -> Void)?
    var remediaHasFocus: Bool { focusInHero }
    var remediaPreviewHolds = false { didSet { if remediaPreviewHolds != oldValue { updateAutoAdvanceTimer() } } }
    func remediaPreviewEnded() { autoAdvance() }
    /// Remedia: its row of buttons, whose sound button the preview hands a state and a press (`RemediaHeroSound`).
    var remediaButtons: HeroButtonRowView { overlay.remediaButtons }

    /// Longer than Apple's image-only 5 s: Apple's hero usually plays a trailer
    /// first, and ours is image-only, so 5 s read as rushed.
    static let autoAdvanceInterval: TimeInterval = 8

    /// Restarted on every page change and every focus move inside the hero.
    /// Runs while focus is in the hero or the page sits at the top; focus on a
    /// shelf stops it. The active page dot fills with it.
    private func updateAutoAdvanceTimer() {
        autoAdvanceTimer?.invalidate()
        autoAdvanceTimer = nil
        // Remedia: not while a clip's picture shows.
        let running = overlay.pageCount > 1 && (focusInHero || showcasePercentage == 1) && !remediaPreviewHolds
        let duration = running ? Self.autoAdvanceInterval : nil
        overlay.setDotProgress(duration: duration)
        guard running else { return }
        autoAdvanceTimer = Timer.scheduledTimer(withTimeInterval: Self.autoAdvanceInterval, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.autoAdvance() }
        }
    }

    private func autoAdvance() {
        guard window != nil, autoAdvanceGate?() ?? true else {
            updateAutoAdvanceTimer()
            return
        }
        overlay.advance()
    }

    // MARK: - Focus

    override var canBecomeFocused: Bool { false }

    override var preferredFocusEnvironments: [UIFocusEnvironment] { [overlay] }

    override func didUpdateFocus(in context: UIFocusUpdateContext,
                                 with coordinator: UIFocusAnimationCoordinator) {
        super.didUpdateFocus(in: context, with: coordinator)
        let nextInside = context.nextFocusedView?.isDescendant(of: self) == true
        let prevInside = context.previouslyFocusedView?.isDescendant(of: self) == true
        if nextInside, !prevInside {
            onFocusEntered?()
        }
        if nextInside || nextInside != focusInHero {
            focusInHero = nextInside
            remediaFocusChanged?(nextInside)   // Remedia: the title's clips play only with focus here
            updateAutoAdvanceTimer()
        }
    }
}

// MARK: - MediaItemHeroOverlayView

/// The hero's slide, HeroButtonRowView and paging dots. Play calls `onPlay` with the slide's item.
@MainActor
final class MediaItemHeroOverlayView: UIView {

    // MARK: - State

    private var items: [MediaItem] = []
    private(set) var currentIndex: Int = 0
    private var displayedIndex: Int = 0
    private var displayedSwapWorkItem: DispatchWorkItem?
    private var configurationGeneration = 0

    // MARK: - Callbacks

    var onIndexChanged: ((Int, MediaItem, HeroPageDirection) -> Void)?
    var onPlay: ((MediaItem) -> Void)?
    var onInfo: ((MediaItem) -> Void)?
    var badge: ((MediaItem) -> String?)?
    /// Every page change, so the parent restarts its auto-advance timer.
    var onPaged: (() -> Void)?

    var pageCount: Int { items.count }

    func setDotProgress(duration: TimeInterval?) { pagingDots.setProgress(duration: duration) }

    // MARK: - Subviews

    private let slideView = MediaItemSlideView()
    private let buttonRow = HeroButtonRowView()
    var remediaButtons: HeroButtonRowView { buttonRow }   // Remedia: read by `HeroOverlayView.remediaButtons`, for the sound button
    private let pagingDotsBackground = UIView()
    private let pagingDots = HeroPagingDotsView()
    private let remediaSynopsis = RemediaHeroSynopsis()   // Remedia: the facts line and synopsis wait while titles are paged through

    // MARK: - Init

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        // Stable identifier for focus diagnostics / UI automation.
        accessibilityIdentifier = "detail.hero.overlay.9f27c1"
        setUpSubviews()
        wireButtons()
    }

    required init?(coder: NSCoder) { fatalError() }

    private func setUpSubviews() {
        slideView.translatesAutoresizingMaskIntoConstraints = false
        buttonRow.translatesAutoresizingMaskIntoConstraints = false
        pagingDotsBackground.translatesAutoresizingMaskIntoConstraints = false
        pagingDots.translatesAutoresizingMaskIntoConstraints = false

        addSubview(slideView)
        addSubview(buttonRow)
        addSubview(pagingDotsBackground)
        pagingDotsBackground.addSubview(pagingDots)

        pagingDotsBackground.backgroundColor = UIColor.black.withAlphaComponent(0.35)
        pagingDotsBackground.layer.cornerRadius = 12
        pagingDotsBackground.layer.cornerCurve = .continuous
        pagingDotsBackground.isHidden = true

        NSLayoutConstraint.activate([
            slideView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: MediaRowMetrics.rowLeading),
            slideView.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -120),

            buttonRow.leadingAnchor.constraint(equalTo: leadingAnchor, constant: MediaRowMetrics.rowLeading),
            buttonRow.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -94),
            buttonRow.topAnchor.constraint(equalTo: slideView.bottomAnchor, constant: 28),
            buttonRow.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -120),

            pagingDotsBackground.centerXAnchor.constraint(equalTo: centerXAnchor),
            pagingDotsBackground.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -10),

            pagingDots.topAnchor.constraint(equalTo: pagingDotsBackground.topAnchor, constant: 8),
            pagingDots.bottomAnchor.constraint(equalTo: pagingDotsBackground.bottomAnchor, constant: -8),
            pagingDots.leadingAnchor.constraint(equalTo: pagingDotsBackground.leadingAnchor, constant: 14),
            pagingDots.trailingAnchor.constraint(equalTo: pagingDotsBackground.trailingAnchor, constant: -14)
        ])
    }

    // MARK: - Configure

    func configure(
        items: [MediaItem],
        initialIndex: Int,
        onIndexChanged: @escaping (Int, MediaItem, HeroPageDirection) -> Void,
        onPlay: @escaping (MediaItem) -> Void,
        onInfo: @escaping (MediaItem) -> Void
    ) {
        configurationGeneration += 1
        displayedSwapWorkItem?.cancel()
        displayedSwapWorkItem = nil
        self.items = items
        self.onIndexChanged = onIndexChanged
        self.onPlay = onPlay
        self.onInfo = onInfo
        self.currentIndex = max(0, min(initialIndex, max(0, items.count - 1)))
        self.displayedIndex = currentIndex
        buttonRow.setPagingVisible(true, animated: false)
        // First render holds the slide hidden until the logo resolves, so
        // the cold-load hero doesn't show text-then-logo.
        slideView.alpha = 0
        remediaSynopsis.show(slideView.remediaDetails)   // Remedia: handed its titles anew, the slide comes whole, as before
        let generation = configurationGeneration
        renderSlide { [weak self] in
            guard let self, self.configurationGeneration == generation else { return }
            UIView.animate(withDuration: 0.4, delay: 0, options: [.curveEaseOut]) {
                self.slideView.alpha = 1
            }
        }
        renderPagingDots()
        prefetchNextBackdrop()
        buttonRow.canAdvance = items.count > 1
        buttonRow.canRetreat = currentIndex > 0
    }

    // MARK: - Focus

    override var canBecomeFocused: Bool { false }

    override var preferredFocusEnvironments: [UIFocusEnvironment] {
        return [buttonRow]
    }

    override func didUpdateFocus(in context: UIFocusUpdateContext,
                                 with coordinator: UIFocusAnimationCoordinator) {
        super.didUpdateFocus(in: context, with: coordinator)
        // Land-on-Play gate: secondary buttons are focus candidates only
        // while focus lives inside the hero (see
        // HeroButtonRowView.setSecondaryButtonsFocusable).
        let nextInside = context.nextFocusedView?.isDescendant(of: self) == true
        buttonRow.setSecondaryButtonsFocusable(nextInside)
    }

    // MARK: - Scroll

    /// The showcase lift `HeroOverlayView.applyShowcase` asks for.
    func applyShowcase(_ p: CGFloat) {
        let lift = CGAffineTransform(translationX: 0, y: -(1 - p) * HeroOverlayView.showcaseTextLift)
        slideView.transform = lift
        slideView.remediaLogo.lift(lift)   // Remedia
        buttonRow.transform = lift
        pagingDotsBackground.transform = lift
    }

    // MARK: - Rendering

    private var displayedItem: MediaItem? {
        guard !items.isEmpty else { return nil }
        return items[max(0, min(displayedIndex, items.count - 1))]
    }

    private var currentItem: MediaItem? {
        guard !items.isEmpty else { return nil }
        return items[max(0, min(currentIndex, items.count - 1))]
    }

    private func renderSlide(onReady: (() -> Void)? = nil) {
        guard let item = displayedItem else {
            slideView.configure(item: nil)
            onReady?()
            return
        }
        slideView.configure(item: item, badge: badge?(item), onReady: onReady)
    }

    private func renderPagingDots() {
        pagingDotsBackground.isHidden = items.count <= 1
        // Track the PRESS index (currentIndex), not the lagged metadata
        // (displayedIndex) — dots advance with the backdrop image on the click.
        pagingDots.update(count: items.count, activeIndex: currentIndex)
    }

    // MARK: - Paging

    private func setCurrentIndex(_ newIndex: Int, direction: HeroPageDirection = .forward) {
        guard newIndex != currentIndex else { return }
        currentIndex = newIndex
        if let item = currentItem { onIndexChanged?(newIndex, item, direction) }
        buttonRow.canAdvance = items.count > 1
        buttonRow.canRetreat = currentIndex > 0
        // Advance the dots NOW, on the press, with the backdrop image.
        renderPagingDots()
        prefetchNextBackdrop()
        onPaged?()

        slideView.remediaLogo.retire()   // Remedia: the shade goes before the old title is snapshotted and slid out
        HeroPageMotion.slideOut(slideView, in: self, direction: direction)
        let remediaPage = remediaSynopsis.hold(slideView.remediaDetails)   // Remedia: the title comes first
        buttonRow.setPagingVisible(false)

        displayedSwapWorkItem?.cancel()
        let generation = configurationGeneration
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.configurationGeneration == generation,
                  self.currentIndex == newIndex else { return }
            self.displayedSwapWorkItem = nil
            self.displayedIndex = newIndex
            self.buttonRow.setPagingVisible(true)
            // Hold the slide hidden and fade in only once the logo is
            // resolved (loaded or absent), so metadata never pops in ahead of its logo.
            self.slideView.alpha = 0
            self.renderSlide { [weak self] in
                guard let self, self.configurationGeneration == generation,
                      self.currentIndex == newIndex else { return }
                // Remedia: the title fades in, at once with Reduce Motion; its facts and synopsis follow when paging rests.
                RemediaMotion.animate(HeroPageMotion.metadataFade, { self.slideView.alpha = 1 }, done: {
                    self.remediaSynopsis.reveal(self.slideView.remediaDetails, for: remediaPage)
                })
            }
        }
        displayedSwapWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + HeroPageMotion.metadataDelay, execute: work)
    }

    func advance() {
        guard items.count > 1 else { return }
        setCurrentIndex((currentIndex + 1) % items.count)
    }

    /// Remedia: the backdrops being fetched ahead, by address, each with the task that fetches it.
    private(set) var remediaPrefetches: [URL: Task<Void, Never>] = [:]

    private func prefetchNextBackdrop() {
        // Remedia: a prefetch for a page the hero has left is let go; the page shown and the next one keep theirs.
        let keep = [currentIndex, currentIndex + 1].compactMap(backdrop(at:))
        for (url, task) in remediaPrefetches where !keep.contains(url) {
            task.cancel()
            remediaPrefetches[url] = nil
        }
        guard items.count > 1, let url = backdrop(at: currentIndex + 1), remediaPrefetches[url] == nil else { return }
        remediaPrefetches[url] = Task(priority: .utility) { await ImageCacheManager.shared.prefetch(urls: [url], quality: .full) }
    }

    /// The backdrop a page's top picture loads, for any index (wrapped).
    private func backdrop(at index: Int) -> URL? {
        guard !items.isEmpty else { return nil }
        let request = items[index % items.count].heroBackdropRequest()
        return request.backdropURL ?? request.thumbnailURL
    }

    // MARK: - Buttons

    private func wireButtons() {
        buttonRow.onPlay = { [weak self] in
            guard let self, let item = self.currentItem else { return }
            self.onPlay?(item)
        }
        buttonRow.onInfo = { [weak self] in
            guard let self, let item = self.currentItem else { return }
            self.onInfo?(item)
        }
        buttonRow.onNext = { [weak self] in self?.advance() }
        buttonRow.onPrevious = { [weak self] in
            guard let self, self.currentIndex > 0 else { return }
            self.setCurrentIndex(self.currentIndex - 1, direction: .backward)
        }
    }
}

// MARK: - Page motion

/// The Apple TV app's hero page change (VideosUI, tvOS 26.5).
@MainActor
enum HeroPageMotion {
    /// Fade in over 0.55 s, starting 0.4 s into the 1 s slide once the logo is ready.
    static let metadataFade: TimeInterval = 0.55
    static let metadataDelay: TimeInterval = 0.4
    /// The outgoing metadata and buttons fade out this fast on a backward page.
    static let outgoingFade: TimeInterval = 0.12

    /// Forward paging slides the metadata out; backward paging fades it in place
    /// so the old title never travels across the incoming artwork.
    static func slideOut(_ view: UIView, in container: UIView, direction: HeroPageDirection) {
        defer { view.alpha = 0 }
        guard !RemediaMotion.isReduced() else { return }   // Remedia: with Reduce Motion the old title simply goes
        guard view.alpha > 0, let snapshot = view.snapshotView(afterScreenUpdates: false) else { return }
        snapshot.frame = view.frame
        snapshot.isUserInteractionEnabled = false
        container.insertSubview(snapshot, aboveSubview: view)
        if direction == .backward {
            UIView.animate(withDuration: outgoingFade, delay: 0, options: [.curveEaseOut]) {
                snapshot.alpha = 0
            } completion: { _ in snapshot.removeFromSuperview() }
            return
        }
        let animator = HeroBackdropView.pageAnimator()
        animator.addAnimations {
            snapshot.transform = CGAffineTransform(translationX: -container.bounds.width, y: 0)
        }
        animator.addCompletion { _ in snapshot.removeFromSuperview() }
        animator.startAnimation()
    }
}

// MARK: - MediaItemSlideView

/// Logo + fallback title + metadata row + tagline, from a MediaItem (artwork.logo, title, kind,
/// year, overview).
@MainActor
private final class MediaItemSlideView: UIView {

    private let logoImageView = UIImageView()
    private let fallbackTitleLabel = UILabel()
    private let metadataLabel = UILabel()
    private let ratingBadge = HeroRatingBadgeView()
    private let sourceBadge = SourceBadgeView(style: .inline)
    private let metadataRow = UIStackView()
    private let taglineLabel = UILabel()
    private let stack = UIStackView()

    private var currentLogoURL: URL?
    private var logoLoadTask: Task<Void, Never>?
    /// Remedia: sizes the logo by its visible lettering and shades the backdrop behind pale lettering (`RemediaHeroLogo`).
    let remediaLogo = RemediaHeroLogo()
    private var remediaBackdrop: URL?
    /// Remedia: the facts line and the synopsis, which wait while titles are paged through (`RemediaHeroSynopsis`).
    var remediaDetails: [UIView] { [metadataRow, taglineLabel] }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        translatesAutoresizingMaskIntoConstraints = false
        setUp()
    }

    required init?(coder: NSCoder) { fatalError() }

    private func setUp() {
        logoImageView.contentMode = .scaleAspectFit
        logoImageView.translatesAutoresizingMaskIntoConstraints = false
        logoImageView.setContentHuggingPriority(.required, for: .horizontal)

        let baseFont = UIFont.systemFont(ofSize: 72, weight: .heavy)
        if let serifDescriptor = baseFont.fontDescriptor.withDesign(.serif) {
            fallbackTitleLabel.font = UIFont(descriptor: serifDescriptor, size: 72)
        } else {
            fallbackTitleLabel.font = baseFont
        }
        fallbackTitleLabel.textColor = .white
        fallbackTitleLabel.numberOfLines = 2
        fallbackTitleLabel.shadowColor = UIColor.black.withAlphaComponent(0.5)
        fallbackTitleLabel.shadowOffset = CGSize(width: 0, height: 3)
        fallbackTitleLabel.isHidden = true

        // Apple's genres row: Caption1 (25) medium at full white, 6 pt to the badge.
        metadataLabel.font = .systemFont(ofSize: 25, weight: .medium)
        metadataLabel.textColor = .white
        metadataLabel.numberOfLines = 1

        metadataRow.axis = .horizontal
        metadataRow.spacing = 6
        metadataRow.alignment = .center
        metadataRow.addArrangedSubview(sourceBadge)
        metadataRow.addArrangedSubview(metadataLabel)
        metadataRow.addArrangedSubview(ratingBadge)
        ratingBadge.isHidden = true

        taglineLabel.font = .systemFont(ofSize: 22, weight: .regular)
        taglineLabel.textColor = UIColor.white.withAlphaComponent(0.85)
        taglineLabel.numberOfLines = 2

        stack.axis = .vertical
        stack.alignment = .leading
        stack.spacing = 18
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.addArrangedSubview(logoImageView)
        stack.addArrangedSubview(fallbackTitleLabel)
        stack.addArrangedSubview(metadataRow)
        stack.addArrangedSubview(taglineLabel)

        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor),
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),

            // Remedia: the frame a logo is sized into (`RemediaLogoLayout.hero`): wider than before, for wide wordmarks.
            logoImageView.heightAnchor.constraint(lessThanOrEqualToConstant: RemediaLogoLayout.hero.maxHeight),
            logoImageView.widthAnchor.constraint(lessThanOrEqualToConstant: RemediaLogoLayout.hero.maxWidth),

            taglineLabel.widthAnchor.constraint(lessThanOrEqualToConstant: 720)
        ])
        remediaLogo.install(behind: logoImageView, in: self)   // Remedia
    }

    // Remedia: the shade behind the logo follows where the logo lies.
    override func layoutSubviews() {
        super.layoutSubviews()
        remediaLogo.layout()
    }

    func configure(item: MediaItem?, badge: String? = nil, onReady: (() -> Void)? = nil) {
        sourceBadge.text = badge
        guard let item else {
            logoImageView.image = nil
            remediaLogo.show(nil, backdrop: nil)   // Remedia
            logoImageView.isHidden = true
            fallbackTitleLabel.text = nil
            fallbackTitleLabel.isHidden = true
            metadataLabel.text = nil
            ratingBadge.isHidden = true
            taglineLabel.text = nil
            onReady?()
            return
        }

        // Metadata row
        metadataLabel.text = metaLine(for: item)
        if let rating = item.contentRating, !rating.isEmpty {
            ratingBadge.text = rating
            ratingBadge.isHidden = false
        } else {
            ratingBadge.text = nil
            ratingBadge.isHidden = true
        }

        // Tagline: overview first sentence.
        taglineLabel.text = tagline(for: item)

        // An episode's slide is its show's: the show's logo and name.
        let title = item.kind == .episode ? (item.seriesTitle ?? item.title) : item.title
        let logo = item.grandparentArtwork?.logo ?? item.artwork.logo
        let request = item.heroBackdropRequest()   // Remedia: the backdrop the hero shows behind this logo
        remediaBackdrop = request.backdropURL ?? request.thumbnailURL

        // Logo / fallback title. TMDB-mapped items carry no logo URL in
        // their artwork (the list endpoints don't include images) — resolve
        // one from the TMDB images API via the shared cache, then load.
        if logo == nil, let tmdbID = item.tmdbID {
            // Prepare the fallback (hidden behind the caller's alpha hold)
            // but don't signal ready until the resolve completes — the hero
            // fades the whole slide in only once the logo outcome is known.
            loadLogo(from: nil, fallbackTitle: title)
            let itemID = item.ref.itemID
            currentResolveItemID = itemID
            let type: TMDBMediaType = item.kind == .movie ? .movie : .tv
            logoResolveTask?.cancel()
            logoResolveTask = Task { [weak self] in
                let url = await TMDBLogoCache.shared.logoURL(tmdbId: tmdbID, type: type)
                guard !Task.isCancelled, let self else { return }
                await MainActor.run {
                    guard self.currentResolveItemID == itemID else { return }
                    if let url {
                        self.loadLogo(from: url, fallbackTitle: title, onReady: onReady)
                    } else {
                        onReady?()  // no logo exists — fallback title is final
                    }
                }
            }
        } else {
            logoResolveTask?.cancel()
            currentResolveItemID = nil
            loadLogo(from: logo, fallbackTitle: title, onReady: onReady)
        }
    }

    private var logoResolveTask: Task<Void, Never>?
    private var currentResolveItemID: String?

    // MARK: - Logo loader

    private func loadLogo(from url: URL?, fallbackTitle: String, onReady: (() -> Void)? = nil) {
        logoLoadTask?.cancel()

        if url == currentLogoURL && logoImageView.image != nil {
            fallbackTitleLabel.text = fallbackTitle
            fallbackTitleLabel.isHidden = true
            logoImageView.isHidden = false
            remediaLogo.reuse(backdrop: remediaBackdrop)   // Remedia: its shade went with the page before
            onReady?()
            return
        }
        currentLogoURL = url

        guard let url else {
            logoImageView.image = nil
            remediaLogo.show(nil, backdrop: nil)   // Remedia
            logoImageView.isHidden = true
            fallbackTitleLabel.text = fallbackTitle
            fallbackTitleLabel.isHidden = false
            onReady?()
            return
        }

        logoImageView.image = nil
        remediaLogo.show(nil, backdrop: nil)   // Remedia
        logoImageView.isHidden = true
        fallbackTitleLabel.text = fallbackTitle
        fallbackTitleLabel.isHidden = false

        logoLoadTask = Task { [weak self] in
            let image = await ImageCacheManager.shared.image(for: url)
            // Remedia: measured and cut before it shows, so the logo never changes size on screen.
            var fit: RemediaHeroLogo.Fit?
            if let image { fit = await RemediaHeroLogo.fit(image, key: url) }
            guard !Task.isCancelled, let self else { return }
            await MainActor.run {
                guard self.currentLogoURL == url else { return }
                defer { onReady?() }
                if let image {
                    self.logoImageView.image = fit?.image ?? image
                    self.remediaLogo.show(fit, backdrop: self.remediaBackdrop)   // Remedia
                    self.logoImageView.isHidden = false
                    self.fallbackTitleLabel.isHidden = true
                    self.logoImageView.alpha = 0
                    UIView.animate(withDuration: 0.22) { self.logoImageView.alpha = 1 }
                }
            }
        }
    }

    // MARK: - Helpers

    /// A season or episode slide is the show's, so it reads "TV Show", without the
    /// episode's year. An episode adds which one it is.
    private func metaLine(for item: MediaItem) -> String? {
        var parts: [String] = []
        if let kindLabel = typeLabel(for: item.kind) { parts.append(kindLabel) }
        if item.kind != .season, item.kind != .episode, let year = item.year { parts.append(String(year)) }
        if item.kind == .episode {
            if let s = item.seasonNumber, let e = item.episodeNumber { parts.append(String(localized: "S\(s), E\(e)")) }
            if item.seriesTitle != nil { parts.append(item.title) }
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private func typeLabel(for kind: MediaKind) -> String? {
        switch kind {
        case .movie: return String(localized: "Movie")
        case .show, .season, .episode: return String(localized: "TV Show")
        default: return nil
        }
    }

    private func tagline(for item: MediaItem) -> String? {
        guard let overview = item.overview, !overview.isEmpty else { return nil }
        if let endIdx = overview.firstIndex(where: { ".!?".contains($0) }) {
            return String(overview[..<overview.index(after: endIdx)])
        }
        return overview
    }
}
