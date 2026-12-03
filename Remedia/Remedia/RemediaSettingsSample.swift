// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaSettingsSample.swift
//  Remedia
//
//  What Settings' left panel shows, in place of the page's icon, while a row whose effect can be
//  seen has focus: a small sketch of the screen the row changes, drawn as the row's value says,
//  with the part the row sets lit. A library's page, the sidebar, subtitles, Top Shelf, a new
//  title's card, Home's seasonal and Networks rows, the remote's skip lengths and Up Next. On a
//  picker's page the option in focus is drawn (`si_`, `sbi_`, `ac_`, `sm_`). Shapes only, no words
//  and no titles: nothing to translate and nothing of a library's. The sketch follows the value
//  itself (`UserDefaults.didChangeNotification`), so a press changes it under the remote. It takes
//  no focus and no press, and VoiceOver reads the row's description instead.
//
//  `shapes(for:)` is pure but for the settings it reads; the view only draws what it says.
//

import UIKit

@MainActor
enum RemediaSettingsSample {
    struct Shape: Equatable {
        enum Look: Equatable { case screen, picture, tile, line, accent, symbol(String) }
        var look: Look
        var frame: CGRect
        /// The row (or piece) this shape stands for, so a test can find it.
        var part: String?
        /// The part the row in focus sets: drawn with a white rim.
        var lit = false
    }

    /// The sketch is drawn in this space, a TV's 16:9.
    static let canvas = CGSize(width: 760, height: 428)

    static let libraryRows = ["libraryHero", "recentRows", "moviesContinueWatching", "moviesCollectionsRow", "showsContinueWatching"]
    static let sidebarRows = ["collectionsInSidebar", "timeMachineInSidebar", "journeysInSidebar"]
    static let rowIDs = libraryRows + sidebarRows + [
        "subtitleMode", "subtitleSDH", "topShelfStyle", "newTitleCards", "seasonalOnHome", "networksOnHome",
        "skipLength", "skipBackLength", "autoplayCountdown", "atTheCredits",
    ]

    /// The sketch for a row (or a picker's option), or nil when the row has none.
    static func shapes(for id: String) -> [Shape]? {
        if libraryRows.contains(id) { return library(lit: id) }
        if sidebarRows.contains(id) { return sidebar(lit: id) }
        if let n = option(id, "si_") { return skip(forward: n, back: back(), lit: "skipLength") }
        if let n = option(id, "sbi_") { return skip(forward: forward(), back: n, lit: "skipBackLength") }
        if let n = option(id, "ac_") { return upNext(countdown: n, credits: .upNext) }
        if id.hasPrefix("sm_"), let mode = SubtitleMode.allCases.first(where: { "sm_\($0)" == id }) { return subtitles(mode) }
        switch id {
        case "subtitleMode": return subtitles(.current)
        case "subtitleSDH": return sdh(TrackIntentStore.subtitleSDH)
        case "topShelfStyle": return topShelf(fullScreen: TopShelfCache.shared.fullScreen)
        case "newTitleCards": return newTitleCard(RemediaNewTitleCards.isSwitchedOn)
        case "seasonalOnHome", "networksOnHome": return home(lit: id)
        case "skipLength", "skipBackLength": return skip(forward: forward(), back: back(), lit: id)
        case "autoplayCountdown": return upNext(countdown: AutoplayCountdown.current.rawValue, credits: .upNext)
        case "atTheCredits": return upNext(countdown: AutoplayCountdown.current.rawValue, credits: CreditsBehavior.current())
        default: return nil
        }
    }

    private static func option(_ id: String, _ prefix: String) -> Int? {
        id.hasPrefix(prefix) ? Int(id.dropFirst(prefix.count)) : nil
    }
    private static func forward() -> Int { Int(InputConfig.tapSeekSeconds) }
    private static func back() -> Int { Int(InputConfig.tapSeekBackSeconds) }
    private static func on(_ key: String) -> Bool { UserDefaults.standard.object(forKey: key) as? Bool ?? true }

    // MARK: - Pieces

    private static func row(_ count: Int, size: CGSize, y: CGFloat, look: Shape.Look = .picture, part: String? = nil, lit: Bool = false) -> [Shape] {
        (0..<count).map { i in
            Shape(look: look, frame: CGRect(x: 24 + CGFloat(i) * (size.width + 12), y: y, width: size.width, height: size.height), part: part, lit: lit)
        }
    }
    private static func heading(_ y: CGFloat, width: CGFloat = 90) -> Shape {
        Shape(look: .line, frame: CGRect(x: 24, y: y, width: width, height: 8))
    }

    // MARK: - Scenes

    /// A movie library's page (or a show library's, for its Continue Watching): the top picture,
    /// the rows the switches list, then the list itself, which runs on past the foot.
    private static func library(lit: String) -> [Shape] {
        let shows = lit == "showsContinueWatching"
        var shapes: [Shape] = [], y: CGFloat = 20
        if on("showLibraryHero") {
            shapes.append(Shape(look: .picture, frame: CGRect(x: 0, y: 0, width: canvas.width, height: 120), part: "libraryHero", lit: lit == "libraryHero"))
            shapes += [heading(70, width: 170), Shape(look: .line, frame: CGRect(x: 24, y: 88, width: 260, height: 6))]
            y = 134
        }
        let cw: RemediaLibrarySwitch = shows ? .showsContinueWatching : .moviesContinueWatching
        if cw.isOn() {
            shapes.append(heading(y))
            shapes += row(4, size: CGSize(width: 168, height: 50), y: y + 16, part: shows ? "showsContinueWatching" : "moviesContinueWatching", lit: lit.hasSuffix("ContinueWatching"))
            y += 74
        }
        if !shows, RemediaLibrarySwitch.moviesCollectionsRow.isOn() {
            shapes.append(heading(y))
            shapes += row(11, size: CGSize(width: 50, height: 70), y: y + 16, look: .tile, part: "moviesCollectionsRow", lit: lit == "moviesCollectionsRow")
            y += 94
        }
        if on("showLibraryRecentRows") {
            shapes.append(heading(y))
            shapes += row(11, size: CGSize(width: 50, height: 70), y: y + 16, part: "recentRows", lit: lit == "recentRows")
            y += 94
        }
        shapes.append(heading(y, width: 60))
        let tile = shows && !RemediaLibrarySwitch.showsPosters.isOn() ? CGSize(width: 168, height: 95) : CGSize(width: 60, height: 86)
        var top = y + 16
        while top < canvas.height {
            shapes += row(Int((canvas.width - 24) / (tile.width + 12)), size: tile, y: top, look: .tile)
            top += tile.height + 12
        }
        return shapes
    }

    /// The open sidebar, with Movies' rows set in under it as the switches list them.
    private static func sidebar(lit: String) -> [Shape] {
        var shapes = [Shape(look: .picture, frame: CGRect(x: 0, y: 0, width: canvas.width, height: canvas.height)),
                      Shape(look: .screen, frame: CGRect(x: 16, y: 16, width: 280, height: canvas.height - 32))]
        var rows: [(icon: String, setIn: Bool, part: String?)] = [("magnifyingglass", false, nil), ("house", false, nil), ("film", false, nil)]
        if RemediaSidebarSwitch.collections.isOn { rows.append((RemediaCollectionsRow.icon, true, "collectionsInSidebar")) }
        if RemediaSidebarSwitch.timeMachine.isOn { rows.append(("clock.arrow.circlepath", true, "timeMachineInSidebar")) }
        if RemediaJourneyPlace.shared.inSidebar { rows.append((RemediaJourneyPages.icon, true, "journeysInSidebar")) }
        rows += [("tv", false, nil), ("gearshape", false, nil)]
        for (i, row) in rows.enumerated() {
            let y = 40 + CGFloat(i) * 46, x: CGFloat = row.setIn ? 64 : 36
            let isLit = row.part == lit
            if isLit { shapes.append(Shape(look: .tile, frame: CGRect(x: 28, y: y - 6, width: 256, height: 40), part: row.part, lit: true)) }
            shapes.append(Shape(look: .symbol(row.icon), frame: CGRect(x: x, y: y, width: 28, height: 28), part: row.part))
            shapes.append(Shape(look: .line, frame: CGRect(x: x + 40, y: y + 10, width: row.setIn ? 110 : 130, height: 8), part: row.part))
        }
        return shapes
    }

    /// Two films playing: one in the home language, one in another. A caption shows on each the
    /// mode says it shows on.
    private static func subtitles(_ mode: SubtitleMode) -> [Shape] {
        let screens = [CGRect(x: 0, y: 100, width: 370, height: 208), CGRect(x: 390, y: 100, width: 370, height: 208)]
        let captioned: [Bool] = switch mode {
        case .off: [false, false]
        case .always: [true, true]
        case .foreignAudio, .forcedOnly: [false, true]
        }
        var shapes: [Shape] = []
        for (i, screen) in screens.enumerated() {
            shapes.append(Shape(look: .picture, frame: screen))
            shapes.append(Shape(look: .symbol(i == 0 ? "person.wave.2" : "globe"), frame: CGRect(x: screen.minX + 14, y: screen.minY + 14, width: 36, height: 36)))
            if captioned[i] {
                shapes.append(Shape(look: .line, frame: CGRect(x: screen.midX - 110, y: screen.maxY - 44, width: 220, height: 12), part: "caption", lit: true))
                shapes.append(Shape(look: .line, frame: CGRect(x: screen.midX - 80, y: screen.maxY - 26, width: 160, height: 12), part: "caption-line"))
            }
        }
        return shapes
    }

    /// A film with a caption; SDH adds a line for the sound, marked with a note.
    private static func sdh(_ on: Bool) -> [Shape] {
        var shapes = [Shape(look: .picture, frame: CGRect(origin: .zero, size: canvas)),
                      Shape(look: .line, frame: CGRect(x: 230, y: 368, width: 300, height: 14), part: "caption")]
        if on {
            shapes.append(Shape(look: .symbol("music.note"), frame: CGRect(x: 266, y: 330, width: 28, height: 28), part: "subtitleSDH", lit: true))
            shapes.append(Shape(look: .line, frame: CGRect(x: 302, y: 340, width: 190, height: 14), part: "subtitleSDH", lit: true))
        }
        return shapes
    }

    /// The Apple TV's Home Screen with Remedia's icon in focus: two cards above, or one picture.
    private static func topShelf(fullScreen: Bool) -> [Shape] {
        var shapes: [Shape] = []
        if fullScreen {
            shapes.append(Shape(look: .picture, frame: CGRect(x: 0, y: 0, width: canvas.width, height: 270), part: "topShelfStyle", lit: true))
            shapes.append(Shape(look: .line, frame: CGRect(x: 40, y: 200, width: 180, height: 14)))
        } else {
            shapes += row(2, size: CGSize(width: 350, height: 197), y: 40, part: "topShelfStyle", lit: true)
        }
        for i in 0..<5 {
            let frame = CGRect(x: 24 + CGFloat(i) * 148, y: 300, width: 136, height: 80)
            shapes.append(Shape(look: i == 0 ? .accent : .tile, frame: i == 0 ? frame.insetBy(dx: -6, dy: -4) : frame))
        }
        return shapes
    }

    /// A page with a new title's small card in its top right corner, or none.
    private static func newTitleCard(_ on: Bool) -> [Shape] {
        var shapes = [Shape(look: .picture, frame: CGRect(origin: .zero, size: canvas))]
        if on {
            shapes.append(Shape(look: .screen, frame: CGRect(x: 488, y: 24, width: 248, height: 82), part: "newTitleCards", lit: true))
            shapes.append(Shape(look: .tile, frame: CGRect(x: 498, y: 34, width: 110, height: 62), part: "newTitleCards"))
            shapes.append(Shape(look: .line, frame: CGRect(x: 620, y: 46, width: 90, height: 8), part: "newTitleCards"))
            shapes.append(Shape(look: .line, frame: CGRect(x: 620, y: 66, width: 64, height: 8), part: "newTitleCards"))
        }
        return shapes
    }

    /// Home: the top picture, Continue Watching, the holiday's card and row, a row, and Networks last.
    private static func home(lit: String) -> [Shape] {
        var shapes = [Shape(look: .picture, frame: CGRect(x: 0, y: 0, width: canvas.width, height: 100))]
        shapes += row(4, size: CGSize(width: 168, height: 50), y: 112)
        var y: CGFloat = 176
        if RemediaSeasonStore.shared.isOn {
            shapes.append(Shape(look: .symbol("snowflake"), frame: CGRect(x: 24, y: y, width: 18, height: 18), part: "seasonalOnHome"))
            shapes.append(Shape(look: .picture, frame: CGRect(x: 24, y: y + 24, width: 230, height: 72), part: "seasonalOnHome", lit: lit == "seasonalOnHome"))
            for i in 0..<6 {
                shapes.append(Shape(look: .tile, frame: CGRect(x: 266 + CGFloat(i) * 80, y: y + 24, width: 72, height: 72), part: "seasonalOnHome"))
            }
            y += 106
        }
        shapes.append(heading(y))
        shapes += row(11, size: CGSize(width: 50, height: 60), y: y + 16, look: .tile)
        y += 84
        if !HomeRowSettings.isHidden(RemediaNetworkRow.hiddenID) {
            shapes.append(heading(y))
            shapes += row(6, size: CGSize(width: 108, height: 40), y: y + 16, look: .tile, part: "networksOnHome", lit: lit == "networksOnHome")
        }
        return shapes
    }

    /// A film paused on its seek bar, with what the remote's Left and Right skip.
    private static func skip(forward: Int, back: Int, lit: String) -> [Shape] {
        [Shape(look: .picture, frame: CGRect(origin: .zero, size: canvas)),
         Shape(look: .symbol("gobackward.\(back)"), frame: CGRect(x: 210, y: 130, width: 130, height: 130), part: "skipBackLength", lit: lit == "skipBackLength"),
         Shape(look: .symbol("goforward.\(forward)"), frame: CGRect(x: 420, y: 130, width: 130, height: 130), part: "skipLength", lit: lit == "skipLength"),
         Shape(look: .line, frame: CGRect(x: 40, y: 372, width: 680, height: 8)),
         Shape(look: .accent, frame: CGRect(x: 40, y: 372, width: 260, height: 8))]
    }

    /// The credits rolling, with what comes over them: Up Next with its countdown, a skip button,
    /// or nothing.
    private static func upNext(countdown: Int, credits: CreditsBehavior) -> [Shape] {
        var shapes = [Shape(look: .screen, frame: CGRect(origin: .zero, size: canvas))]
        for i in 0..<8 {
            let width: CGFloat = i.isMultiple(of: 3) ? 120 : 180
            shapes.append(Shape(look: .line, frame: CGRect(x: 230 - width / 2, y: 60 + CGFloat(i) * 40, width: width, height: 8)))
        }
        switch credits {
        case .upNext:
            shapes.append(Shape(look: .tile, frame: CGRect(x: 448, y: 150, width: 288, height: 250), part: "upNext", lit: true))
            shapes.append(Shape(look: .picture, frame: CGRect(x: 460, y: 162, width: 264, height: 148), part: "upNext"))
            shapes.append(Shape(look: .line, frame: CGRect(x: 460, y: 326, width: 150, height: 10), part: "upNext"))
            if countdown > 0 {
                shapes.append(Shape(look: .symbol("\(countdown).circle"), frame: CGRect(x: 676, y: 340, width: 44, height: 44), part: "countdown"))
            }
        case .skipButton:
            shapes.append(Shape(look: .accent, frame: CGRect(x: 548, y: 352, width: 188, height: 48), part: "skipButton"))
            shapes.append(Shape(look: .symbol("forward.end"), frame: CGRect(x: 626, y: 362, width: 32, height: 28), part: "skipButton"))
        case .nothing:
            break
        }
        return shapes
    }
}

/// Draws a `RemediaSettingsSample` sketch inside the panel, and follows the row's value.
@MainActor
final class RemediaSettingsSampleView: UIView {
    private let screen = UIView()
    private(set) var id: String?
    private(set) var shown: [RemediaSettingsSample.Shape] = []
    /// Each shape's view, by the shape's place in its sketch, so a shape that stays keeps its view.
    private(set) var drawn: [String: UIView] = [:]
    private var watch: NSObjectProtocol?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        accessibilityElementsHidden = true
        screen.bounds = CGRect(origin: .zero, size: RemediaSettingsSample.canvas)
        screen.layer.cornerRadius = 24
        screen.layer.cornerCurve = .continuous
        screen.layer.borderWidth = 1
        screen.layer.borderColor = UIColor(white: 1, alpha: 0.14).cgColor
        screen.backgroundColor = UIColor(white: 0, alpha: 0.35)
        screen.clipsToBounds = true
        addSubview(screen)
        watch = NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.follow() }
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    isolated deinit {
        if let watch { NotificationCenter.default.removeObserver(watch) }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let scale = min(1, (bounds.width - 40) / RemediaSettingsSample.canvas.width)
        screen.transform = CGAffineTransform(scaleX: scale, y: scale)
        screen.center = CGPoint(x: bounds.midX, y: bounds.midY)
    }

    /// Draws the row's sketch; false when the row has none. A sketch already on screen moves to
    /// the new one shape by shape.
    @discardableResult
    func show(id: String?) -> Bool {
        self.id = id
        guard let shapes = id.flatMap(RemediaSettingsSample.shapes(for:)) else { return false }
        draw(shapes, moving: !isHidden && window != nil)
        return true
    }

    private func follow() {
        guard !isHidden, let shapes = id.flatMap(RemediaSettingsSample.shapes(for:)), shapes != shown else { return }
        draw(shapes, moving: window != nil)
    }

    /// A shape's name in its sketch: what it looks like, what it stands for, and which of those it is.
    static func keys(_ shapes: [RemediaSettingsSample.Shape]) -> [String] {
        var seen: [String: Int] = [:]
        return shapes.map { shape in
            let base = "\(shape.look)|\(shape.part ?? "")"
            let n = seen[base, default: 0]
            seen[base] = n + 1
            return "\(base)|\(n)"
        }
    }

    /// A shape that stays glides to its new place; one that comes fades and grows in, and one
    /// that goes fades and shrinks away.
    private func draw(_ shapes: [RemediaSettingsSample.Shape], moving: Bool) {
        guard shapes != shown else { return }
        shown = shapes
        var next: [String: UIView] = [:], staying: [(UIView, RemediaSettingsSample.Shape)] = [], coming: [UIView] = []
        for (key, shape) in zip(Self.keys(shapes), shapes) {
            if let view = drawn.removeValue(forKey: key) {
                screen.bringSubviewToFront(view)
                staying.append((view, shape))
                next[key] = view
            } else {
                let view = make(shape.look)
                place(view, shape)
                screen.addSubview(view)
                if moving {
                    view.alpha = 0
                    view.transform = CGAffineTransform(scaleX: 0.9, y: 0.9)
                }
                coming.append(view)
                next[key] = view
            }
        }
        let going = Array(drawn.values)
        drawn = next
        guard moving else {
            staying.forEach { place($0.0, $0.1) }
            going.forEach { $0.removeFromSuperview() }
            return
        }
        RemediaMotion.animate(RemediaMotion.settle, {
            staying.forEach { self.place($0.0, $0.1) }
            coming.forEach { $0.alpha = 1; $0.transform = .identity }
            going.forEach { $0.alpha = 0; $0.transform = CGAffineTransform(scaleX: 0.9, y: 0.9) }
        }, done: { going.forEach { $0.removeFromSuperview() } })
    }

    private func make(_ look: RemediaSettingsSample.Shape.Look) -> UIView {
        let view: UIView
        switch look {
        case .symbol(let name):
            let image = UIImageView(image: UIImage(systemName: name))
            image.contentMode = .scaleAspectFit
            return image
        case .picture: view = Gradient()
        case .screen: view = UIView(); view.backgroundColor = UIColor(white: 0.06, alpha: 0.92)
        case .tile: view = UIView(); view.backgroundColor = UIColor(white: 1, alpha: 0.14)
        case .line: view = UIView()
        case .accent: view = UIView(); view.backgroundColor = UIColor(white: 1, alpha: 0.85)
        }
        view.layer.cornerCurve = .continuous
        view.clipsToBounds = true
        return view
    }

    /// Puts a shape's view where the shape is and dresses it as the shape is lit.
    private func place(_ view: UIView, _ shape: RemediaSettingsSample.Shape) {
        view.bounds = CGRect(origin: .zero, size: shape.frame.size)
        view.center = CGPoint(x: shape.frame.midX, y: shape.frame.midY)
        switch shape.look {
        case .symbol: view.tintColor = UIColor(white: 1, alpha: shape.lit ? 1 : 0.7); return
        case .line: view.backgroundColor = UIColor(white: 1, alpha: shape.lit ? 0.9 : 0.32)
        default: break
        }
        view.layer.cornerRadius = shape.look == .line || shape.look == .accent ? min(shape.frame.height / 2, 12) : min(12, shape.frame.height / 6)
        let rim = shape.lit && shape.look != .line
        view.layer.borderWidth = rim ? 3 : 0
        view.layer.borderColor = UIColor.white.cgColor
    }

    /// A stand-in picture: a muted wash, darker at its foot, like artwork under a scrim.
    private final class Gradient: UIView {
        override class var layerClass: AnyClass { CAGradientLayer.self }
        override init(frame: CGRect) {
            super.init(frame: frame)
            let layer = self.layer as? CAGradientLayer
            layer?.colors = [UIColor(red: 0.24, green: 0.30, blue: 0.42, alpha: 1).cgColor,
                             UIColor(red: 0.10, green: 0.12, blue: 0.20, alpha: 1).cgColor]
            layer?.startPoint = CGPoint(x: 0.2, y: 0)
            layer?.endPoint = CGPoint(x: 0.8, y: 1)
        }
        required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    }
}
