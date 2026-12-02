// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2025-2026 Bain Gurley

// Long-press action menu for poster tiles: a glass panel at the pressed tile over a dimmed backdrop.
// Hand-built because UIKit context menus never engage on tvOS 26; driven by `TileLongPress`.
// Each row owns Select through a press-typed tap (a bare control's primaryAction misses Select).

import UIKit

/// One tappable entry in the tile long-press menu. Plain data + closure —
/// deliberately not UIAction, whose handler cannot be invoked publicly.
struct TileMenuAction {
    let title: String
    let systemImage: String
    var destructive: Bool = false
    let handler: () -> Void
    /// Set on a row that waits on the server: it shows a spinner until this answers with the real row.
    private(set) var resolve: (@MainActor @Sendable () async -> TileMenuAction)?
    /// Every title the row may end up with, so the panel is wide enough before it knows.
    private(set) var sizingTitles: [String] = []
    /// Remedia: a second, smaller line under the title, for a row that has more to say (a film's version).
    var detail: String?
    /// Remedia: the menu opens with focus on this row, where it opens on its first row otherwise.
    var startsInFocus = false
    /// Remedia: a value at the trailing end of the title's line, so the rows' values stand in one column.
    var aside: String?
    /// Remedia: words shown before `aside` only while the row holds focus.
    var focusNote: String?

    /// A literal `title` is extracted to the string catalog; a server's text goes through `verbatim:`.
    init(title: String.LocalizationValue, systemImage: String, destructive: Bool = false, handler: @escaping () -> Void) {
        self.init(verbatim: String(localized: title), systemImage: systemImage, destructive: destructive, handler: handler)
    }

    init(verbatim title: String, systemImage: String, destructive: Bool = false, handler: @escaping () -> Void) {
        self.title = title
        self.systemImage = systemImage
        self.destructive = destructive
        self.handler = handler
    }

    /// A row that shows `title` and a spinner until `resolve` returns the real action.
    static func pending(title: String.LocalizationValue, sizedFor titles: [String],
                        resolve: @escaping @MainActor @Sendable () async -> TileMenuAction) -> TileMenuAction {
        var action = TileMenuAction(title: title, systemImage: "", handler: {})
        action.resolve = resolve
        action.sizingTitles = titles
        return action
    }
}

/// What a menu is about, shown above its actions: the programme a Live TV
/// menu acts on, with its time and a few lines of description. Optional; tile
/// menus leave it out.
struct TileMenuHeader {
    let title: String
    var detail: String? = nil
    var summary: String? = nil
}

/// Installs the select long-press that opens tile menus. One shared
/// permissive delegate: the recognizer must be allowed to run alongside
/// the collection view's own press recognizers or the system's
/// select-press recognition forces it to fail before it can begin.
@MainActor
enum TileLongPress {
    static let minimumPressDuration: TimeInterval = 0.6

    private final class SimultaneousDelegate: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
            true
        }
    }

    private static let sharedDelegate = SimultaneousDelegate()

    static func makeRecognizer(target: Any?, action: Selector) -> UILongPressGestureRecognizer {
        let recognizer = UILongPressGestureRecognizer(target: target, action: action)
        recognizer.allowedPressTypes = [NSNumber(value: UIPress.PressType.select.rawValue)]
        recognizer.minimumPressDuration = minimumPressDuration
        recognizer.delegate = sharedDelegate
        return recognizer
    }

    /// Select for a view that also opens a menu on hold: fires on release, and
    /// never once `longPress` has claimed the press.
    static func makeSelectTap(target: Any?, action: Selector,
                              yieldingTo longPress: UILongPressGestureRecognizer) -> UITapGestureRecognizer {
        let tap = UITapGestureRecognizer(target: target, action: action)
        tap.allowedPressTypes = [NSNumber(value: UIPress.PressType.select.rawValue)]
        tap.cancelsTouchesInView = false
        tap.delegate = sharedDelegate
        tap.require(toFail: longPress)
        return tap
    }

    /// The collection-view cell that currently has focus, resolved from the
    /// engine's focused view (focus can sit on the cell or a subview).
    /// Not `UIScreen.focusedView`: this app's focus is scene-based, and that
    /// accessor raises an assertion (crashed Live TV Browse's `viewWillAppear`).
    static func focusedCell(in collectionView: UICollectionView) -> IndexPath? {
        var view = UIFocusSystem.focusSystem(for: collectionView)?.focusedItem as? UIView
        while let current = view {
            if let cell = current as? UICollectionViewCell,
               let indexPath = collectionView.indexPath(for: cell) {
                return indexPath
            }
            view = current.superview
        }
        return nil
    }
}

/// Where the tile menu sits: beside the tile, right of it when there is room. Top edges line up, or,
/// when the panel would run off the bottom, bottom edges, so it grows upward like the system menu.
/// A panel taller than the safe area is cut to it; the popup scrolls its rows.
enum TileMenuPlacement {
    static func place(panel fullPanel: CGSize, beside tile: CGRect?, in bounds: CGRect)
        -> (frame: CGRect, anchor: CGPoint) {
        // Remedia: tvOS's safe area, 60 pt from the top and bottom. At 50 the edge of a low or a tall menu
        // stood in the strip a TV may cut off, and tvOS inset a cut menu's list by the 10 pt it was over.
        let safe = bounds.insetBy(dx: 80, dy: 60)
        let panel = CGSize(width: fullPanel.width, height: min(fullPanel.height, safe.height))
        let gap: CGFloat = 16
        guard let tile else {
            let origin = CGPoint(x: bounds.midX - panel.width / 2, y: bounds.midY - panel.height / 2)
            return (CGRect(origin: origin, size: panel), CGPoint(x: 0.5, y: 0.5))
        }
        var origin = CGPoint(x: tile.maxX + gap, y: tile.minY)
        var anchor = CGPoint(x: 0, y: 0)
        if origin.x + panel.width > safe.maxX {
            origin.x = tile.minX - gap - panel.width
            anchor.x = 1
        }
        if origin.y + panel.height > safe.maxY {
            origin.y = tile.maxY - panel.height
            anchor.y = 1
        }
        origin.x = min(max(origin.x, safe.minX), safe.maxX - panel.width)
        origin.y = min(max(origin.y, safe.minY), safe.maxY - panel.height)
        return (CGRect(origin: origin, size: panel), anchor)
    }
}

final class TileMenuPopupViewController: UIViewController {

    /// Action groups, with a hairline divider between groups.
    private let sections: [[TileMenuAction]]
    private let header: TileMenuHeader?
    /// The pressed tile's frame in window coordinates. The popup is
    /// full-screen, so window coords map 1:1 onto its view. The panel
    /// top-aligns with the tile and sits beside it.
    private let sourceFrame: CGRect?
    private var firstRow: MenuRowButton?
    /// Remedia: every row, top to bottom, for the one capsule (`RemediaMenuCapsule`).
    private(set) var rows: [MenuRowButton] = []
    private var panel: UIVisualEffectView!
    /// Remedia: fades a cut menu's rows toward an edge of the panel that hides more of them; nil where all fit.
    private var remediaFade: RemediaMenuFade?
    /// The dim the backdrop animates to.
    private let dimColor = UIColor.black.withAlphaComponent(0.55)
    private var isDismissing = false

    /// Present with `animated: false` — entrance/exit run in-controller so
    /// the panel can grow from / shrink to the tile's corner.
    init(sections: [[TileMenuAction]], sourceFrame: CGRect? = nil, header: TileMenuHeader? = nil) {
        self.sections = sections.filter { !$0.isEmpty }
        self.header = header
        self.sourceFrame = sourceFrame
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .overFullScreen
    }
    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    // Layout constants, matched against a screenshot of the system menu
    // (1920x1080), tvOS 27: 66pt row pitch, hairline group dividers, glass panel
    // with 16pt content inset, panel corner 50.
    private let rowHeight: CGFloat = 66
    private let panelInset: CGFloat = 16
    private let dividerVerticalPad: CGFloat = 8

    override func viewDidLoad() {
        super.viewDidLoad()

        // The system menu dims the UI behind the panel; content stays
        // visible (no blur). Starts clear; the entrance animates it in.
        view.backgroundColor = .clear

        var arranged: [UIView] = []
        let headerView = header.map(Self.makeHeaderView)
        if let headerView {
            arranged.append(headerView)
            if !sections.isEmpty { arranged.append(DividerView()) }
        }
        for (sectionIndex, section) in sections.enumerated() {
            if sectionIndex > 0 {
                arranged.append(DividerView())
            }
            for action in section {
                let row = MenuRowButton(action: action) { [weak self] handler in
                    self?.animateOut { handler() }
                }
                if firstRow == nil || action.startsInFocus { firstRow = row }   // Remedia: or the row that asks to start in focus
                rows.append(row)  // Remedia: for the one capsule
                arranged.append(row)
            }
        }

        let stack = UIStackView(arrangedSubviews: arranged)
        stack.axis = .vertical
        stack.alignment = .fill
        stack.spacing = 0
        stack.translatesAutoresizingMaskIntoConstraints = false
        // Remedia: a divider's hairline lies under the capsule as it crosses it.
        stack.subviews.filter { $0 is DividerView }.forEach(stack.sendSubviewToBack)
        // Remedia: a row's ink reaches across a divider beside it, and only the capsule's overhang into a row.
        for (index, view) in arranged.enumerated() {
            (view as? MenuRowButton)?.ink.reach(dividerAbove: index > 0 && arranged[index - 1] is DividerView,
                                                dividerBelow: index + 1 < arranged.count && arranged[index + 1] is DividerView)
        }

        let effect: UIVisualEffect
        if #available(tvOS 26.0, *) { effect = UIGlassEffect() }
        else { effect = UIBlurEffect(style: .regular) }
        panel = UIVisualEffectView(effect: effect)
        panel.layer.cornerRadius = 50
        panel.layer.cornerCurve = .continuous
        panel.clipsToBounds = true
        // The focus engine scrolls this when a menu is taller than the screen.
        let scroll = UIScrollView()
        scroll.showsVerticalScrollIndicator = false
        scroll.translatesAutoresizingMaskIntoConstraints = false
        panel.contentView.addSubview(scroll)
        scroll.addSubview(stack)
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: panel.contentView.topAnchor),
            scroll.bottomAnchor.constraint(equalTo: panel.contentView.bottomAnchor),
            scroll.leadingAnchor.constraint(equalTo: panel.contentView.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: panel.contentView.trailingAnchor),
            stack.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor, constant: panelInset),
            stack.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -panelInset),
            stack.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor, constant: panelInset),
            stack.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor, constant: -panelInset),
            stack.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor, constant: -panelInset * 2),
        ])

        // Panel size: rows + dividers, wide enough for the longest title. A
        // header asks for a wider panel so its description reads as prose.
        let dividerCount = max(0, sections.count - 1) + (headerView != nil && !sections.isEmpty ? 1 : 0)
        let minimumWidth: CGFloat = headerView == nil ? 440 : 620
        let panelWidth = min(max(Self.widestRowWidth(for: sections) + panelInset * 2, minimumWidth), 680)
        var headerHeight: CGFloat = 0
        if let headerView {
            headerHeight = ceil(headerView.systemLayoutSizeFitting(
                CGSize(width: panelWidth - panelInset * 2, height: UIView.layoutFittingCompressedSize.height),
                withHorizontalFittingPriority: .required,
                verticalFittingPriority: .fittingSizeLevel
            ).height)
        }
        // Remedia: each row's own height, since a row with a second line is taller.
        let panelHeight = sections.joined().reduce(CGFloat(0)) { $0 + MenuRowButton.height(of: $1) }
            + CGFloat(dividerCount) * (1 + dividerVerticalPad * 2)
            + headerHeight
            + panelInset * 2

        let placement = TileMenuPlacement.place(panel: CGSize(width: panelWidth, height: panelHeight),
                                                beside: sourceFrame, in: view.bounds)
        panel.frame = placement.frame
        // Remedia: a menu cut to the safe area says at its edges that rows follow.
        remediaFade = RemediaMenuFade(scroll, in: panel.contentView, rows: panelHeight, panel: placement.frame.size,
                                      padding: panelInset)
        view.addSubview(panel)

        // The system menu grows out of the tile-side corner and shrinks back into it.
        let anchor = placement.anchor
        let frame = panel.frame
        panel.layer.anchorPoint = anchor
        panel.layer.position = CGPoint(x: frame.minX + frame.width * anchor.x,
                                       y: frame.minY + frame.height * anchor.y)

        // Entrance start state; animated in viewDidAppear.
        panel.transform = CGAffineTransform(scaleX: 0.02, y: 0.02)
        panel.alpha = 0

        // Menu cancels (rows own Select via their own recognizers).
        let menuTap = UITapGestureRecognizer(target: self, action: #selector(menuPressed))
        menuTap.allowedPressTypes = [NSNumber(value: UIPress.PressType.menu.rawValue)]
        view.addGestureRecognizer(menuTap)
    }

    /// Title, a detail line, and up to four lines of summary, inset to line up
    /// with the row titles below.
    private static func makeHeaderView(_ header: TileMenuHeader) -> UIView {
        let title = UILabel()
        title.text = header.title
        title.font = .systemFont(ofSize: 32, weight: .bold)
        title.textColor = .white
        title.numberOfLines = 2

        let stack = UIStackView(arrangedSubviews: [title])
        stack.axis = .vertical
        stack.spacing = 8
        stack.alignment = .fill

        if let detail = header.detail, !detail.isEmpty {
            let label = UILabel()
            label.text = detail
            label.font = .systemFont(ofSize: 22, weight: .medium)
            label.textColor = UIColor.white.withAlphaComponent(0.65)
            label.numberOfLines = 2
            stack.addArrangedSubview(label)
        }
        if let summary = header.summary, !summary.isEmpty {
            let label = UILabel()
            label.text = summary
            label.font = .systemFont(ofSize: 21, weight: .regular)
            label.textColor = UIColor.white.withAlphaComponent(0.8)
            label.numberOfLines = 4
            stack.setCustomSpacing(14, after: stack.arrangedSubviews.last ?? title)
            stack.addArrangedSubview(label)
        }

        let container = UIView()
        stack.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: container.topAnchor, constant: 14),
            stack.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 26),
            stack.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -26),
            stack.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -8),
        ])
        return container
    }

    private static func widestRowWidth(for sections: [[TileMenuAction]]) -> CGFloat {
        let font = MenuRowButton.titleFont
        var widest: CGFloat = 0
        for title in sections.joined().flatMap({ [$0.title] + $0.sizingTitles }) {
            let text = (title as NSString).size(withAttributes: [.font: font]).width
            widest = max(widest, MenuRowButton.contentWidth(forTitleWidth: text))
        }
        // Remedia: and for a row's second line.
        for detail in sections.joined().compactMap(\.detail) {
            let text = (detail as NSString).size(withAttributes: [.font: MenuRowContent.detailFont]).width
            widest = max(widest, MenuRowButton.contentWidth(forTitleWidth: text))
        }
        // Remedia: and for a title with its focus note and its value beside it.
        for action in sections.joined() where action.aside != nil || action.focusNote != nil {
            widest = max(widest, MenuRowContent.width(of: action))
        }
        return ceil(widest)
    }

    @objc private func menuPressed() { animateOut() }

    /// Shrink back into the tile's corner, then tear down. `completion`
    /// runs after the dismissal (action handlers).
    private func animateOut(completion: (() -> Void)? = nil) {
        guard !isDismissing else { return }
        isDismissing = true
        let exit = UIViewPropertyAnimator(duration: 0.22, curve: .easeIn) {
            self.panel.transform = CGAffineTransform(scaleX: 0.02, y: 0.02)
            self.panel.alpha = 0
            self.view.backgroundColor = .clear
        }
        exit.addCompletion { _ in
            self.dismiss(animated: false) { completion?() }
        }
        exit.startAnimation()
    }

    // Remedia: the menu's one capsule follows focus from row to row.
    override func didUpdateFocus(in context: UIFocusUpdateContext, with coordinator: UIFocusAnimationCoordinator) {
        super.didUpdateFocus(in: context, with: coordinator)
        remediaFocusMoved(to: context.nextFocusedView, from: context.previouslyFocusedView)
    }

    func remediaFocusMoved(to next: UIView?, from previous: UIView?) {
        guard let next = rows.firstIndex(where: { $0 === next }) else { return }
        RemediaMenuCapsule.move(rows.map(\.ink), to: next, from: rows.firstIndex { $0 === previous })
        // A row's focus note shows while the row holds focus, and only then.
        RemediaMotion.animate(RemediaMotion.quick) { [rows] in
            for (index, row) in rows.enumerated() { row.showsNote(index == next) }
        }
    }

    override var preferredFocusEnvironments: [UIFocusEnvironment] {
        [firstRow].compactMap { $0 }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        // Grow out of the tile's corner (the anchor set in viewDidLoad).
        let entrance = UIViewPropertyAnimator(duration: 0.42, dampingRatio: 0.82) {
            self.panel.transform = .identity
            self.view.backgroundColor = self.dimColor
        }
        // The panel fades in faster than it grows, like the system menu.
        UIViewPropertyAnimator(duration: 0.15, curve: .easeOut) {
            self.panel.alpha = 1
        }.startAnimation()
        entrance.startAnimation()
        setNeedsFocusUpdate()
        updateFocusIfNeeded()
    }
}

// MARK: - Divider

/// Hairline group separator, inset like the system menu's.
private final class DividerView: UIView {
    override init(frame: CGRect) {
        super.init(frame: frame)
        let line = UIView()
        line.backgroundColor = UIColor.white.withAlphaComponent(0.25)
        line.translatesAutoresizingMaskIntoConstraints = false
        addSubview(line)
        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 1 + 8 * 2),
            line.heightAnchor.constraint(equalToConstant: 1),
            line.centerYAnchor.constraint(equalTo: centerYAnchor),
            line.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            line.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
        ])
    }
    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }
}

// MARK: - Focusable action row

/// A focusable action row matching the system context menu's: SF-symbol
/// glyph leading, then the title, white (red for destructive) on the glass.
/// Remedia: the row in focus has no capsule of its own. The menu's one capsule
/// (`RemediaMenuCapsule`) glides between rows, and shows each row through its
/// ink: a white capsule with dark content, or a red one with white content.
final class MenuRowButton: UIView {

    static let titleFont = MenuRowContent.titleFont

    static func contentWidth(forTitleWidth titleWidth: CGFloat) -> CGFloat {
        MenuRowContent.width(forTitleWidth: titleWidth)
    }

    /// Remedia: a row with a second line is taller by it.
    static func height(of action: TileMenuAction) -> CGFloat { action.detail == nil ? 66 : 98 }

    private let content = MenuRowContent()
    private let inkContent = MenuRowContent()
    let ink: RemediaMenuInk
    private var destructive: Bool
    private let onPress: (@escaping () -> Void) -> Void
    private var handler: () -> Void
    private var isPending: Bool

    override var canBecomeFocused: Bool { true }

    init(action: TileMenuAction, onPress: @escaping (@escaping () -> Void) -> Void) {
        self.destructive = action.destructive
        self.onPress = onPress
        self.handler = action.handler
        self.isPending = action.resolve != nil
        ink = RemediaMenuInk(showing: inkContent)
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false

        content.translatesAutoresizingMaskIntoConstraints = false
        addSubview(content)
        ink.cover(self)
        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: Self.height(of: action)),   // Remedia: by its lines
            content.leadingAnchor.constraint(equalTo: leadingAnchor),
            content.trailingAnchor.constraint(equalTo: trailingAnchor),
            content.topAnchor.constraint(equalTo: topAnchor),
            content.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        show(action)
        if let resolve = action.resolve {
            [content, inkContent].forEach { $0.spinner.startAnimating() }
            Task { [weak self] in
                let resolved = await resolve()
                self?.apply(resolved)
            }
        }

        let tap = UITapGestureRecognizer(target: self, action: #selector(pressed))
        tap.allowedPressTypes = [NSNumber(value: UIPress.PressType.select.rawValue)]
        addGestureRecognizer(tap)
    }
    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    @objc private func pressed() {
        guard !isPending else { return }
        onPress(handler)
    }

    /// The pending row becomes the real one in place.
    private func apply(_ action: TileMenuAction) {
        isPending = false
        handler = action.handler
        destructive = action.destructive
        [content, inkContent].forEach { $0.spinner.stopAnimating() }
        show(action)
    }

    private func show(_ action: TileMenuAction) {
        for side in [content, inkContent] {
            side.iconView.image = UIImage(systemName: action.systemImage)
            side.labelView.text = action.title
            side.say(action.detail)   // Remedia: the second line, where the row has one
            side.set(aside: action.aside, note: action.focusNote)   // Remedia
        }
        content.paint(destructive ? .systemRed : .white, pending: isPending)
        inkContent.paint(destructive ? .white : .black, pending: isPending)
        ink.backgroundColor = destructive ? .systemRed : .white
    }

    /// Remedia: shows or hides the row's focus note, on the glass and in the capsule alike.
    func showsNote(_ shows: Bool) {
        [content, inkContent].forEach { $0.noteView?.alpha = shows ? 1 : 0 }
    }
}

/// A row's glyph, spinner and title, laid out as the system menu's.
final class MenuRowContent: UIView {

    static let titleFont = UIFont.systemFont(ofSize: 26, weight: .medium)

    private static let leadingPad: CGFloat = 26
    private static let iconWidth: CGFloat = 40
    private static let iconTitleGap: CGFloat = 14
    private static let trailingPad: CGFloat = 30

    static func width(forTitleWidth titleWidth: CGFloat) -> CGFloat {
        leadingPad + iconWidth + iconTitleGap + titleWidth + trailingPad
    }

    let iconView = UIImageView()
    let spinner = UIActivityIndicatorView(style: .medium)
    let labelView = UILabel()
    // Remedia: a second, smaller line under the title, and the column the two stand in.
    static let detailFont = UIFont.systemFont(ofSize: 21, weight: .regular)
    private(set) var detailView: UILabel?
    private let lines = UIStackView()
    // Remedia: a value at the end of the title's line (`aside`), and words before it shown in focus alone.
    static let asideFont = UIFont.monospacedDigitSystemFont(ofSize: 26, weight: .regular)
    private static let asideGap: CGFloat = 16
    private(set) var asideView: UILabel?
    private(set) var noteView: UILabel?

    /// Remedia: how wide a row has to be to show its title, its focus note and its aside on one line.
    static func width(of action: TileMenuAction) -> CGFloat {
        func measure(_ text: String?, _ font: UIFont) -> CGFloat {
            text.map { ($0 as NSString).size(withAttributes: [.font: font]).width + asideGap } ?? 0
        }
        let title = (action.title as NSString).size(withAttributes: [.font: titleFont]).width
        return width(forTitleWidth: title + measure(action.focusNote, detailFont) + measure(action.aside, asideFont))
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        iconView.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 22, weight: .semibold)
        iconView.contentMode = .scaleAspectFit
        labelView.font = Self.titleFont
        labelView.textAlignment = .left
        labelView.numberOfLines = 1
        // Remedia: the title and its second line are one column, centred as the title alone was.
        lines.axis = .vertical
        lines.spacing = 3
        lines.alignment = .leading   // Remedia: so the title alone can stop short of a row's aside
        lines.addArrangedSubview(labelView)
        for view in [iconView, spinner, lines] as [UIView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            iconView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Self.leadingPad),
            iconView.widthAnchor.constraint(equalToConstant: Self.iconWidth),
            iconView.centerYAnchor.constraint(equalTo: centerYAnchor),
            spinner.centerXAnchor.constraint(equalTo: iconView.centerXAnchor),
            spinner.centerYAnchor.constraint(equalTo: centerYAnchor),
            // Remedia: the column stands where the title stood.
            lines.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: Self.iconTitleGap),
            lines.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -Self.trailingPad),
            lines.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }
    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// Remedia: shows `detail` as the row's second line. A row with none holds the views it always held.
    func say(_ detail: String?) {
        if let detail, detailView == nil {
            let line = UILabel()
            line.font = Self.detailFont
            line.numberOfLines = 1
            lines.addArrangedSubview(line)
            detailView = line
        }
        detailView?.text = detail
        detailView?.isHidden = detail == nil
    }

    /// Remedia: the row's value at its end, and the note before it, which starts unseen.
    func set(aside: String?, note: String?) {
        if aside != nil || note != nil, asideView == nil {
            let asideView = UILabel(), noteView = UILabel()
            asideView.font = Self.asideFont
            noteView.font = Self.detailFont
            noteView.alpha = 0
            for label in [asideView, noteView] {
                label.translatesAutoresizingMaskIntoConstraints = false
                label.setContentCompressionResistancePriority(.required, for: .horizontal)
                label.setContentHuggingPriority(.required, for: .horizontal)
                addSubview(label)
            }
            NSLayoutConstraint.activate([
                asideView.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Self.trailingPad),
                asideView.firstBaselineAnchor.constraint(equalTo: labelView.firstBaselineAnchor),
                noteView.trailingAnchor.constraint(equalTo: asideView.leadingAnchor, constant: -Self.asideGap),
                noteView.firstBaselineAnchor.constraint(equalTo: labelView.firstBaselineAnchor),
                // The title stops before the note and the value; a second line keeps the row's width.
                labelView.trailingAnchor.constraint(lessThanOrEqualTo: noteView.leadingAnchor, constant: -Self.asideGap),
            ])
            (self.asideView, self.noteView) = (asideView, noteView)
        }
        asideView?.text = aside
        noteView?.text = note
    }

    func paint(_ color: UIColor, pending: Bool) {
        labelView.textColor = pending ? color.withAlphaComponent(0.5) : color
        detailView?.textColor = color.withAlphaComponent(0.6)   // Remedia
        asideView?.textColor = labelView.textColor   // Remedia
        noteView?.textColor = color.withAlphaComponent(0.6)   // Remedia
        iconView.tintColor = color
        spinner.color = color
    }
}
