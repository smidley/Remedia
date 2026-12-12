// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import Combine
import MediaAccessibility
import UIKit
import TVUIKit

final class RemediaTimeMachineViewController: UIViewController, MenuBackHandling, UICollectionViewDataSource, UICollectionViewDelegate {
    private let server: JellyfinProvider
    private let visibleLibraries: () async throws -> [MediaLibrary]
    private let isCurrentUser: () -> Bool
    private var catalog: RemediaTimeCatalog?
    private var decades: [Int] = []
    private var index = 0
    private var years: [Int] = []
    private var exactYear: Int?
    private var allTitles = false
    private var shelfDescription = ""
    private var offMain: [AnyCancellable] = []
    private var almanac: Task<Void, Never>?
    private let anniversary = RemediaTimeAlmanacDisplay()
    private let mode = UIButton(type: .system)
    private var titles: [RemediaTimeCatalog.Title] = []
    /// The years whose empty cases stand on the shelf while a decade's films are slow to come (`standIn`).
    /// While there are any, `titles` is empty.
    private var standIns: [Int] = []
    private var kept: [(decade: Int, titles: [RemediaTimeCatalog.Title])] = []
    private var request: Task<Void, Never>?
    private var revision = 0
    private var departure: RemediaTimeJump?
    private var hasAppeared = false
    private weak var melting: RemediaTimeJump?
    private weak var damage: RemediaTimeDamage?
    private var lastBurst: (clock: Double, kind: RemediaTimeDamage.Burst)?
    private var ambient: Task<Void, Never>?
    private var cabinVisible = false

    private let cabin = RemediaTimeCabin()
    private let name = RemediaTimeNameplate()
    private let readout = RemediaTimeDisplay()
    private let status = RemediaTimeTicker()
    private let exitButton = UIButton(type: .system)
    private let retry = UIButton(type: .system)
    private let dial = RemediaTimeDial()
    private let caseGuide = UIFocusGuide()
    private let modeGuide = UIFocusGuide()
    private let layout = UICollectionViewFlowLayout()
    private lazy var shelf = RemediaTimeShelf(frame: .zero, collectionViewLayout: layout)
    /// The hull's main panel, as far as a case is drawn on it. The shelf fills it, and what the shelf
    /// draws is cut along the panel's outline, so a case that scrolls goes behind the frame round it.
    private let panel = UIView()
    private var preferred: UIView?
    /// The way between the case that was selected last and its film's page. Kept here while that page is
    /// open: a page holds its transitioning delegate weakly.
    private var carry: RemediaTimeCarry?

    static func open(providerID: String, libraryID: String, from sidebar: UIViewController) {
        guard sidebar.presentedViewController == nil,
              let library = ServerDataStore.shared.visibleLibraries.first(where: {
                  $0.kind == .movies && $0.providerID == providerID && $0.id == libraryID
              }), let server = MediaProviderRegistry.shared.provider(for: providerID) as? JellyfinProvider else { return }
        let machine = RemediaTimeMachineViewController(server: server, visibleLibraries: { [library] }, isCurrentUser: {
            MediaProviderRegistry.shared.provider(for: providerID) as? JellyfinProvider === server
        })
        machine.captureDeparture(from: sidebar.view)
        sidebar.present(machine, animated: false)
    }

    init(server: JellyfinProvider, visibleLibraries: @escaping () async throws -> [MediaLibrary],
         isCurrentUser: @escaping () -> Bool) {
        self.server = server
        self.visibleLibraries = visibleLibraries
        self.isCurrentUser = isCurrentUser
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .fullScreen
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Not Storyboard-backed") }

    deinit { request?.cancel(); almanac?.cancel(); ambient?.cancel() }

    private func captureDeparture(from view: UIView) {
        if !UIAccessibility.isReduceMotionEnabled { departure = RemediaTimeJump(departing: view) }
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        view.accessibilityIdentifier = "remedia.time-machine"
        cabin.isUserInteractionEnabled = false
        readout.isOpaque = false
        readout.isAccessibilityElement = true
        readout.contentMode = .redraw
        readout.phosphor = cabin.phosphor
        readout.accessibilityTraits = .header
        mode.isHidden = true
        mode.addAction(UIAction { [weak self] _ in self?.toggleMode() }, for: .primaryActionTriggered)
        var exit = UIButton.Configuration.gray()
        exit.title = String(localized: "Exit")
        exit.image = UIImage(systemName: "rectangle.portrait.and.arrow.right",
                             withConfiguration: UIImage.SymbolConfiguration(pointSize: 19, weight: .medium))
        exit.imagePadding = 10
        exit.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
            var text = incoming
            text.font = .systemFont(ofSize: 24, weight: .semibold)
            return text
        }
        exit.contentInsets = NSDirectionalEdgeInsets(top: 4, leading: 12, bottom: 4, trailing: 12)
        exit.cornerStyle = .fixed
        exit.background.cornerRadius = 6
        exit.background.strokeColor = UIColor(white: 0.48, alpha: 0.70)
        exit.background.strokeWidth = 1
        exitButton.configuration = exit
        exitButton.accessibilityLabel = String(localized: "Exit Time Machine")
        exitButton.addAction(UIAction { [weak self] _ in self?.leave() }, for: .primaryActionTriggered)
        retry.setTitle(String(localized: "Try Again"), for: .normal)
        retry.addAction(UIAction { [weak self] _ in self?.load() }, for: .primaryActionTriggered)
        retry.isHidden = true
        layout.scrollDirection = .horizontal
        layout.minimumLineSpacing = 28
        shelf.backgroundColor = .clear
        shelf.showsHorizontalScrollIndicator = false
        shelf.remembersLastFocusedIndexPath = true
        // The shelf's insets are its own: none is added for the screen's safe area.
        shelf.contentInsetAdjustmentBehavior = .never
        panel.layer.mask = CAShapeLayer()
        panel.addSubview(shelf)
        shelf.register(RemediaTimeCaseCell.self, forCellWithReuseIdentifier: "case")
        shelf.dataSource = self
        shelf.delegate = self
        dial.turn = { [weak self] in self?.turn($0) }
        dial.wheelTravel = { [weak self] delta in self?.cabin.viewport.bend(by: delta * 12) }
        dial.enterYear = { [weak self] in self?.enterYear() }
        dial.isHidden = true
        for child in [cabin, name, readout, status, exitButton, panel, dial, retry, anniversary, mode] { view.addSubview(child) }
        // A year can have a single case on the far left while the mode button is on the right.
        // Give the remote a vertical path to both from anywhere along the dial or shelf.
        for guide in [caseGuide, modeGuide] {
            view.addLayoutGuide(guide)
            guide.isEnabled = false
        }
        caseGuide.preferredFocusEnvironments = [shelf]
        modeGuide.preferredFocusEnvironments = [mode]
        NSLayoutConstraint.activate([
            caseGuide.leadingAnchor.constraint(equalTo: dial.leadingAnchor),
            caseGuide.trailingAnchor.constraint(equalTo: dial.trailingAnchor),
            caseGuide.topAnchor.constraint(equalTo: shelf.bottomAnchor),
            caseGuide.bottomAnchor.constraint(equalTo: dial.topAnchor),
            modeGuide.leadingAnchor.constraint(equalTo: dial.leadingAnchor),
            modeGuide.trailingAnchor.constraint(equalTo: mode.leadingAnchor),
            modeGuide.topAnchor.constraint(equalTo: mode.topAnchor),
            modeGuide.bottomAnchor.constraint(equalTo: mode.bottomAnchor)
        ])
        preferred = exitButton
        // Foundation posts the day's change, and MediaAccessibility its Dim Flashing Lights, from threads of
        // their own: heard on the main queue, where the page's work is. UIKit posts the rest there itself.
        offMain = [
            NotificationCenter.default.publisher(for: .NSCalendarDayChanged)
                .receive(on: DispatchQueue.main)
                .sink { [weak self] _ in self?.refreshDay() },
            NotificationCenter.default.publisher(for: Notification.Name(kMADimFlashingLightsChangedNotification as String))
                .receive(on: DispatchQueue.main)
                .sink { [weak self] _ in self?.resumeEffects() }
        ]
        for name in [UIAccessibility.reduceMotionStatusDidChangeNotification, UIApplication.didBecomeActiveNotification] {
            NotificationCenter.default.addObserver(self, selector: #selector(resumeEffects), name: name, object: nil)
        }
        NotificationCenter.default.addObserver(self, selector: #selector(stopEffects), name: UIApplication.willResignActiveNotification, object: nil)
        load()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let b = view.bounds, safe = view.safeAreaLayoutGuide.layoutFrame
        cabin.frame = b
        let margin = max(safe.minX, b.width * 0.063)
        let top = max(safe.minY, b.height * 0.091)
        // The hull artwork stretches with the cabin. Center both instruments on the flat
        // left panel, below its lamp and between the diagonal brace and the window flange.
        let leftCenter = b.width * 0.195
        let plateWidth = b.width * 0.134
        name.frame = CGRect(x: leftCenter - plateWidth / 2, y: top,
                            width: plateWidth, height: b.height * 0.038)
        let yearWidth = b.width * 0.149
        readout.frame = CGRect(x: leftCenter - yearWidth / 2, y: name.frame.maxY + b.height * 0.009,
                               width: yearWidth, height: yearWidth * 153 / 402)
        let tickerWidth = min(b.width - 2 * margin, b.width * 0.61)
        status.frame = CGRect(x: b.midX - tickerWidth / 2, y: b.height * 0.265, width: tickerWidth, height: b.height * 0.057)
        let rightCenter = b.width * 0.836
        let exitWidth = min(b.width * 0.13, max(b.width * 0.08, exitButton.intrinsicContentSize.width + 10))
        exitButton.frame = CGRect(x: rightCenter - exitWidth / 2, y: name.frame.minY,
                                  width: exitWidth, height: b.height * 0.048)
        let modeWidth = b.width * 0.138
        mode.frame = CGRect(x: rightCenter - modeWidth / 2, y: exitButton.frame.maxY + b.height * 0.018,
                            width: modeWidth, height: 68)
        anniversary.frame = CGRect(x: margin + b.height * 0.242, y: b.height * 0.728, width: b.width - 2 * margin - b.height * 0.242, height: b.height * 0.08)
        // Between the feet of the frame's two side walls, as measured on the hull's picture.
        panel.frame = CGRect(x: b.width * 0.0745, y: b.height * 0.327, width: b.width * 0.8515, height: b.height * 0.39)
        shelf.frame = panel.bounds
        (panel.layer.mask as? CAShapeLayer)?.path = Self.outline(of: panel.bounds.size)
        // A case in focus opens past its own cell, and the panel is narrower at its foot, where the frame
        // cuts a notch into each corner: the first and the last case rest this far inside the shelf's ends.
        // ponytail: any other case in focus rests as far inside only because 80 points is what tvOS itself
        // keeps between a scroll view's edge and what is in focus (measured on tvOS 27.2). If a tvOS keeps
        // less, stop the shelf in scrollViewWillEndDragging, as RemediaProfilePictureViewController does.
        let pad = b.width / 24
        let cellSize = CGSize(width: min(300, (b.width - 2 * margin) / 5.3), height: max(120, shelf.bounds.height - 12))
        if layout.itemSize != cellSize {
            layout.itemSize = cellSize
            layout.sectionInset = UIEdgeInsets(top: 6, left: pad, bottom: 6, right: pad)
        }
        retry.frame = CGRect(x: b.midX - 155, y: panel.frame.midY - 35, width: 310, height: 70)
        dial.frame = CGRect(x: margin, y: b.height * 0.753, width: b.width - 2 * margin, height: b.height * 0.185)
        departure?.frame = b
    }

    /// The outline of the hull's main panel in a box of `size`: a rectangle whose two lower corners the
    /// frame cuts a notch into, with a slope under each notch. Measured on the hull's picture, and drawn
    /// on the foot of the frame's wall or a little inside it. One list serves both sides, though the
    /// picture is not quite the same on both: the left side is up to nine points inside the foot, and the
    /// wall of the right notch is on it.
    /// ponytail: a shape mask is drawn off screen while the shelf moves. If the shelf stutters on an
    /// Apple TV, clip the panel to its box and lay the hull's two notch corners over it instead.
    private static func outline(of size: CGSize) -> CGPath {
        // The right side from the top down, in parts of the box's width and height. The left side mirrors it.
        let right: [(x: CGFloat, y: CGFloat)] = [(1, 0), (1, 0.596), (0.9725, 0.738), (0.9725, 0.886), (0.9443, 1)]
        let corners = right.map { CGPoint(x: $0.x * size.width, y: $0.y * size.height) }
            + right.reversed().map { CGPoint(x: (1 - $0.x) * size.width, y: $0.y * size.height) }
        let path = CGMutablePath()
        path.addLines(between: corners)
        path.closeSubpath()
        return path
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        // Present the captured sidebar frame before UIKit exposes the destination's first frame.
        if !hasAppeared, let departure {
            departure.frame = view.bounds
            departure.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            view.addSubview(departure)
        }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard validateUser() else { return }
        cabinVisible = true
        status.setActive(true)
        MenuPressInterceptor.register(self)
        if !hasAppeared {
            hasAppeared = true
            RemediaTimeSound.play()
            if let jump = departure {
                departure = nil
                melting = jump
                jump.ignite()
                if !UIAccessibility.isReduceMotionEnabled {
                    emit(.impact)
                    cabin.powerFailure()
                }
            }
        }
        scheduleAmbience()
    }

    private func emit(_ burst: RemediaTimeDamage.Burst) {
        let effect = RemediaTimeDamage(frame: view.bounds)
        effect.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        if burst == .impact { view.addSubview(effect) } else { view.insertSubview(effect, aboveSubview: cabin) }
        damage = effect
        let clock = CACurrentMediaTime()
        lastBurst = (clock, burst)
        effect.ignite(at: clock, burst: burst)
        dial.reflect(since: clock, burst: burst)
        cabin.viewport.reflection.illuminate(since: clock, at: CGPoint(x: 0.51, y: 0.15), gloss: 0.98, burst: burst)
        for case let cell as RemediaTimeCaseCell in shelf.visibleCells { cell.reflect(since: clock, burst: burst) }
    }

    // Both systems sleep between events. No display link runs for an idle cabin.
    private func scheduleAmbience() {
        guard ambient == nil, cabinVisible, viewIfLoaded?.window != nil, presentedViewController == nil,
              UIApplication.shared.applicationState == .active, !UIAccessibility.isReduceMotionEnabled else { return }
        ambient = Task { [weak self] in
            var vent = CACurrentMediaTime() + Double.random(in: RemediaMotion.timeMachineVentInterval)
            var lamp = CACurrentMediaTime() + Double.random(in: RemediaMotion.timeMachineLampInterval)
            var port = Bool.random()
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(max(0, min(vent, lamp) - CACurrentMediaTime()))) } catch { return }
                guard let self, cabinVisible, !Task.isCancelled else { return }
                let now = CACurrentMediaTime()
                if vent <= now {
                    if presentedViewController == nil { emit(port ? .cable : .vent) }
                    port.toggle()
                    vent = now + Double.random(in: RemediaMotion.timeMachineVentInterval)
                }
                if lamp <= now {
                    if presentedViewController == nil { cabin.flickerPortLamp() }
                    lamp = now + Double.random(in: RemediaMotion.timeMachineLampInterval)
                }
            }
        }
    }

    @objc private func resumeEffects() {
        stopEffects()
        status.setActive(cabinVisible && UIApplication.shared.applicationState == .active)
        scheduleAmbience()
    }

    @objc private func stopEffects() {
        status.setActive(false)
        departure?.removeFromSuperview()
        departure = nil
        melting?.removeFromSuperview()
        damage?.removeFromSuperview()
        ambient?.cancel()
        ambient = nil
        lastBurst = nil
        dial.stopReflection()
        cabin.viewport.reflection.stop()
        for case let cell as RemediaTimeCaseCell in shelf.visibleCells { cell.stopReflection() }
        cabin.stop()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        cabinVisible = false
        stopEffects()
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        MenuPressInterceptor.resign(self)
        if isBeingDismissed || presentingViewController == nil { cancelRequest(); almanac?.cancel() }
    }

    override var preferredFocusEnvironments: [UIFocusEnvironment] {
        if let preferred, !preferred.isHidden { return [preferred] }
        return super.preferredFocusEnvironments
    }

    override func didUpdateFocus(in context: UIFocusUpdateContext, with coordinator: UIFocusAnimationCoordinator) {
        super.didUpdateFocus(in: context, with: coordinator)
        caseGuide.isEnabled = context.nextFocusedView === dial && !shelf.isInert && !titles.isEmpty
    }

    func handleMenuBack() -> Bool {
        // Back in the moment after a film's page has come in, before focus is inside that page, closes the page:
        // nobody else takes the press then, and tvOS would leave the app.
        if carry?.takesBack() == true { return true }
        guard presentedViewController == nil, viewIfLoaded?.window?.isKeyWindow == true else { return false }
        leave()
        return true
    }

    private func leave() {
        cancelRequest()
        almanac?.cancel()
        dismiss(animated: false)
    }

    private func validateUser() -> Bool {
        guard isCurrentUser() else {
            titles = []
            standIns = []
            kept = []
            anniversary.clear()
            shelf.reloadData()
            leave()
            return false
        }
        return true
    }

    private func cancelRequest() {
        revision += 1
        request?.cancel()
    }

    /// Asks for the films of the decade the dial is on: at the first load, at Try Again, and for a decade
    /// this visit has not kept (`reloadShelf`).
    private func load() {
        cancelRequest()
        let asked = revision
        if retry.isFocused { focus(dial.isHidden ? exitButton : dial) }
        retry.isHidden = true
        // What stands on the shelf is no longer the decade's own. It stays drawn until that decade's cases
        // come, or empty ones in their place, so the shelf is not emptied while a quick answer is on its
        // way: but no case on it takes focus or opens, and Up from the dial does not lead there.
        shelf.isInert = true
        caseGuide.isEnabled = false
        if (UIFocusSystem.focusSystem(for: view)?.focusedItem as? UIView)?.isDescendant(of: shelf) == true { focus(dial) }
        // An empty shelf has nothing to show for the wait: the readout says at once that films are looked for.
        if titles.isEmpty { status.show(String(localized: "Finding titles…")) }
        request = Task { [weak self] in
            guard let self, validateUser() else { return }
            do {
                if catalog == nil {
                    let libraries = try await visibleLibraries()
                    guard revision == asked, validateUser() else { return }
                    let source = RemediaTimeCatalog(server: server, visible: libraries)
                    let releaseYears = try await source.years()
                    let found = Array(Set(releaseYears.map { $0 / 10 * 10 })).sorted()
                    guard revision == asked, validateUser() else { return }
                    catalog = source
                    years = releaseYears
                    decades = found
                    if !found.isEmpty { loadAnniversary(source) }
                    index = found.indices.min { abs(found[$0] - 1990) < abs(found[$1] - 1990) } ?? 0
                }
                guard let catalog, !decades.isEmpty else {
                    status.show(String(localized: "No movies with a release year."))
                    focus(exitButton)
                    return
                }
                let decade = decades[index]
                let firstVisit = dial.isHidden
                showDecade(decade)
                if firstVisit || preferred === retry { focus(dial) }
                // Films that take longer than a quick answer does have empty cases stand in for them. The
                // wait is its own, whatever the window's flight takes, and is over once the films have come,
                // the load has failed or the dial has moved on.
                let wait = Task { [weak self] in
                    try? await Task.sleep(for: .seconds(RemediaMotion.timeMachineShelfWait))
                    guard let self, !Task.isCancelled, revision == asked, validateUser() else { return }
                    standIn(for: decade)
                }
                defer { wait.cancel() }
                let found = try await catalog.titles(in: decade)
                guard revision == asked, validateUser() else { return }
                kept.append((decade, found))
                if kept.count > 3 { kept.removeFirst() }
                show(found, dissolving: true)
            } catch {
                guard revision == asked, !Task.isCancelled, validateUser() else { return }
                // Try Again stands on an empty shelf: no case of the decade the dial left, and no empty one.
                titles = []
                standIns = []
                restock(dissolving: false)
                status.show(String(localized: "Couldn’t load titles from Jellyfin."))
                retry.isHidden = false
                if dial.isHidden { focus(retry) }
            }
        }
    }

    private func turn(_ step: Int) {
        guard validateUser() else { return }
        if let exactYear, let place = years.firstIndex(of: exactYear) {
            guard let next = years[safe: place + step] else { return }
            tune(to: next)
            return
        }
        guard decades.indices.contains(index + step) else { return }
        index += step
        reloadShelf()
    }

    private func tune(to year: Int) {
        guard let decadeIndex = decades.firstIndex(of: year / 10 * 10) else { return }
        let previous = exactYear ?? decades[index]
        if year != previous, year / 10 == previous / 10 { cabin.viewport.bend(by: year > previous ? 0.94 : -0.94) }
        index = decadeIndex
        exactYear = year
        reloadShelf()
    }

    private func toggleMode() {
        guard validateUser() else { return }
        allTitles = exactYear == nil && !allTitles
        exactYear = nil
        reloadShelf()
    }

    private func enterYear() {
        guard presentedViewController == nil, validateUser(), !years.isEmpty else { return }
        let pad = TVDigitEntryViewController()
        pad.numberOfDigits = 4
        pad.isSecureDigitEntry = false
        pad.titleText = String(localized: "Enter year")
        pad.entryCompletionHandler = { [weak self, weak pad] digits in
            guard let self, let pad, self.presentedViewController === pad, !pad.isBeingDismissed else { return }
            guard let year = Int(digits), self.years.contains(year) else {
                pad.promptText = String(localized: "No titles for that year. Enter another year.")
                pad.clearEntry(animated: false)
                return
            }
            pad.entryCompletionHandler = { _ in }
            pad.dismiss(animated: false) { [weak self] in
                guard let self, self.validateUser() else { return }
                self.tune(to: year)
                self.focus(self.dial)
            }
        }
        pad.modalPresentationStyle = .fullScreen
        present(pad, animated: false)
    }

    private func refreshDay() {
        anniversary.clear()
        if let catalog, validateUser() { loadAnniversary(catalog) }
    }

    private func loadAnniversary(_ source: RemediaTimeCatalog) {
        almanac?.cancel()
        almanac = Task { [weak self] in
            let today = Date()
            guard let movie = try? await RemediaTimeAlmanac.movieToday(source, on: today),
                  !Task.isCancelled, let self, validateUser(), let release = movie.releaseDate else { return }
            let date = today.formatted(.dateTime.month(.wide).day())
            let year = String(release.prefix(4))
            let caption = movie.title + " (" + year + ")"
            anniversary.show(date: date, movie: caption, fact: nil)
            let dto: JFItem? = try? await server.client.get("Items/\(movie.ref.itemID)")
            guard !Task.isCancelled, validateUser(), let dto, let fact = RemediaTimeAlmanac.fact(dto) else { return }
            anniversary.show(date: date, movie: caption, fact: fact)
        }
    }

    /// The dial, the pill or a year that was typed changed what the shelf is to hold. A decade kept from
    /// this visit is simply there: its cases take the shelf at once, with no wait and no word of looking.
    private func reloadShelf() {
        guard catalog != nil, let decade = decades[safe: index],
              let cached = kept.first(where: { $0.decade == decade }) else { return load() }
        cancelRequest()
        if retry.isFocused { focus(dial) }
        retry.isHidden = true
        showDecade(decade)
        show(cached.titles, dissolving: false)
    }

    /// A decade's films are slow to come: until they do, empty cases stand on the shelf, each of its
    /// year's kind. One for each of the decade's years the library has films of, as its yearly picks
    /// will stand; for a year that was typed, its one case.
    private func standIn(for decade: Int) {
        titles = []
        standIns = exactYear.map { [$0] } ?? years.filter { $0 / 10 * 10 == decade }
        status.show(String(localized: "Finding titles…"))
        restock(dissolving: true)
    }

    /// Draws what the shelf now holds, from its start: `RemediaTimeShelf` counts on the first case being
    /// on screen whenever the cases change. With `dissolving`, what stood there gives way in one dissolve.
    private func restock(dissolving: Bool) {
        let change = {
            self.shelf.reloadData()
            self.shelf.setContentOffset(.zero, animated: false)
        }
        if dissolving { RemediaMotion.swap(in: shelf, over: RemediaMotion.timeMachineShelfSwap, change) } else { change() }
    }

    private func showDecade(_ decade: Int) {
        // The dial, readout and shelf answer every click; the sky and the light on the metal wait for a rest.
        cabin.viewport.settle(on: decade)
        cabin.decade = decade
        // No dissolve of the whole readout: only the segments that switch off fade, in the
        // colour they were lit in, so the number is set before the era's phosphor.
        readout.number = exactYear ?? decade
        readout.phosphor = cabin.phosphor
        readout.showsDecade = exactYear == nil
        readout.accessibilityLabel = exactYear.map(String.init) ?? LibraryFilter.decadeTitle(decade)
        dial.isHidden = false
        if let exactYear, let yearIndex = years.firstIndex(of: exactYear) {
            dial.show(years, at: yearIndex, exact: true)
        } else { dial.show(decades, at: index, exact: false) }
        mode.setTitle(exactYear == nil && !allTitles ? String(localized: "All titles") : String(localized: "Yearly picks"), for: .normal)
        mode.isHidden = false
        modeGuide.isEnabled = true
    }

    /// Puts a decade's films on the shelf as the dial and the pill have them listed. With `dissolving`,
    /// films that have just come from the server take the place of what stood there in one dissolve;
    /// without it, a kept decade's are simply there.
    private func show(_ found: [RemediaTimeCatalog.Title], dissolving: Bool) {
        if let exactYear {
            titles = found.filter { $0.year == exactYear }
            // Keep the yearly pick first when another movie has more plays.
            if let pick = RemediaTimeCatalog.yearlyPicks(from: titles).first, let at = titles.firstIndex(where: { $0.id == pick.id }) {
                titles.remove(at: at)
                titles.insert(pick, at: 0)
            }
            shelfDescription = titles.isEmpty ? String(localized: "No titles for that year.") : String(localized: "All titles")
        } else if allTitles {
            titles = found
            shelfDescription = String(localized: "Most played first, then community rating.")
        } else {
            titles = RemediaTimeCatalog.yearlyPicks(from: found)
            shelfDescription = String(localized: "Yearly picks")
        }
        standIns = []
        shelf.isInert = false
        caseGuide.isEnabled = dial.isFocused && !titles.isEmpty
        status.show(found.isEmpty ? String(localized: "No movies in this decade.") : shelfDescription)
        restock(dissolving: dissolving)
    }

    func collectionView(_ collectionView: UICollectionView, didUpdateFocusIn context: UICollectionViewFocusUpdateContext,
                        with coordinator: UIFocusAnimationCoordinator) {
        if let path = context.nextFocusedIndexPath, let title = titles[safe: path.item] {
            if context.previouslyFocusedIndexPath != path {
                let movingLeft = context.focusHeading.contains(.left)
                cabin.viewport.bend(by: movingLeft ? -0.76 : 0.76)
            }
            status.show([title.dto.name, title.year.description].compactMap { $0 }.joined(separator: "  ·  "), scrolling: true)
        } else if !titles.isEmpty {
            status.show(shelfDescription)
        }
    }

    func focus(_ target: UIView) {
        preferred = target
        setNeedsFocusUpdate()
        updateFocusIfNeeded()
    }

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        standIns.isEmpty ? titles.count : standIns.count
    }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: "case", for: indexPath) as! RemediaTimeCaseCell
        if let year = standIns[safe: indexPath.item] {
            cell.configure(nil, year: year)
        } else {
            let title = titles[indexPath.item]
            cell.configure(title.item(on: server), year: title.year, discURL: title.discURL(on: server))
        }
        return cell
    }

    func collectionView(_ collectionView: UICollectionView, canFocusItemAt indexPath: IndexPath) -> Bool { !shelf.isInert }

    func collectionView(_ collectionView: UICollectionView, willDisplay cell: UICollectionViewCell, forItemAt indexPath: IndexPath) {
        if let lastBurst, let cell = cell as? RemediaTimeCaseCell { cell.reflect(since: lastBurst.clock, burst: lastBurst.kind) }
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        guard validateUser(), presentedViewController == nil, !shelf.isInert, let title = titles[safe: indexPath.item] else { return }
        preferred = shelf
        let detail = PreviewCarouselViewController(items: [title.item(on: server)], selectedIndex: 0, sourceFrame: .zero,
                                                   sourceTarget: nil, standaloneDetail: true, onDismiss: { _ in })
        // The page comes and goes by the case it was opened from, for as long as the shelf shows that case.
        let id = title.id
        let carry = RemediaTimeCarry { [weak self] in
            guard let self, titles[safe: indexPath.item]?.id == id else { return nil }
            return shelf.cellForItem(at: indexPath) as? RemediaTimeCaseCell
        }
        self.carry = carry
        carry.open(detail, over: self)
    }
}

/// The Time Machine's shelf. The screen has it remember the case focus left it on
/// (`remembersLastFocusedIndexPath`), and tvOS keeps that place when the shelf's cases change: the dial and
/// the pill change them with focus elsewhere. A place the new cases still have is tvOS's own to return to.
/// With the place gone, tvOS has the shelf prefer no case and gives focus to the shelf itself: nothing on
/// screen is in focus, and Left and Right do nothing (measured on tvOS 27.2 in the simulator). So a place
/// that is gone is the shelf's first case, whatever picks the shelf: the focus guide over the dial, or a
/// move down from the pill. The first case is on screen then: every change of cases puts the shelf back at
/// its start (`restock`). A shelf with no case has none to give, and tvOS moves focus to no such shelf.
private final class RemediaTimeShelf: UICollectionView {
    /// True while what the shelf draws is not the cases of the decade the dial shows: the cases of the
    /// decade it left, or empty ones that stand in for films on their way. None of them takes focus then
    /// (the screen says so for each), and nor does the shelf for them.
    var isInert = false

    override var canBecomeFocused: Bool { !isInert && super.canBecomeFocused }

    override var preferredFocusEnvironments: [UIFocusEnvironment] {
        let remembered = super.preferredFocusEnvironments
        guard remembered.isEmpty, let first = cellForItem(at: IndexPath(item: 0, section: 0)) else { return remembered }
        return [first]
    }
}
