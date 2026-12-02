// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import UIKit

private final class CaseSolid: UIView {
    override class var layerClass: AnyClass { CATransformLayer.self }
}

final class RemediaTimeCaseCell: UICollectionViewCell {
    private let solid = CaseSolid()
    private let lid = CaseSolid()
    private let liner = RemediaTimeDiscTray(holdsDisc: false)
    private let tray = RemediaTimeDiscTray(holdsDisc: true)
    private let tape = UIImageView(image: UIImage(named: "TimeMachineTape"))
    private let sleeveLip = CAGradientLayer()
    private let front = UIView()
    private let spine = UIView()
    private let shell = UIImageView()
    private let art = UIImageView()
    private let imprint = UILabel()
    private let spineTitle = UILabel()
    private let fallback = UILabel()
    private let caption = UILabel()
    private let year = UILabel()
    private let shine = CAGradientLayer()
    private let hinge = CAGradientLayer()
    private let hub = CALayer()
    private let reelEdges = (0..<8).map { _ in CALayer() }
    private lazy var coverLight = RemediaTimeReflection(on: front.layer)
    private lazy var spineLight = RemediaTimeReflection(on: spine.layer)
    /// The light in the tape's reel window.
    private(set) lazy var reelLight = RemediaTimeReelLight(on: tape.layer)
    private var format = RemediaCaseFormat.vhs
    private var imageTask: Task<Void, Never>?
    private var item: MediaItem?
    private var releaseYear = 0
    /// True of a copy that is drawn as held in focus, though it has none (`carried`).
    private var held = false

    private var discURL: URL?
    private var discTask: Task<Void, Never>?
    private var discImage: UIImage?
    private var movieTitle = ""
    private var isDisc: Bool { format == .dvd || format == .bluRay }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isAccessibilityElement = true
        accessibilityTraits = .button
        solid.isUserInteractionEnabled = false
        contentView.addSubview(solid)
        for edge in reelEdges { solid.layer.addSublayer(edge) }
        solid.addSubview(spine)
        solid.addSubview(tray)
        solid.addSubview(tape)
        solid.addSubview(lid)
        lid.layer.anchorPoint = CGPoint(x: 0, y: 0.5)
        lid.addSubview(liner)
        liner.layer.isDoubleSided = false
        liner.layer.transform = CATransform3DMakeRotation(.pi, 0, 1, 0)
        lid.addSubview(front)
        front.layer.isDoubleSided = false
        sleeveLip.colors = [UIColor(white: 0.08, alpha: 0.8).cgColor, UIColor(white: 0.63, alpha: 1).cgColor,
                            UIColor(white: 0.24, alpha: 1).cgColor]
        sleeveLip.locations = [0, 0.62, 1]
        front.clipsToBounds = true
        spine.clipsToBounds = true
        front.addSubview(shell)
        front.addSubview(art)
        art.contentMode = .scaleAspectFill
        art.clipsToBounds = true
        front.addSubview(fallback)
        fallback.font = .systemFont(ofSize: 22, weight: .heavy)
        fallback.adjustsFontSizeToFitWidth = true
        fallback.minimumScaleFactor = 0.6
        fallback.numberOfLines = 3
        fallback.textAlignment = .center
        fallback.textColor = .white
        front.addSubview(imprint)
        imprint.font = .italicSystemFont(ofSize: 16)
        imprint.textAlignment = .center
        imprint.textColor = .white
        hub.backgroundColor = UIColor(white: 0.075, alpha: 1).cgColor
        hub.borderWidth = 2
        hub.borderColor = UIColor(white: 0.68, alpha: 1).cgColor
        front.layer.addSublayer(hub)
        spine.layer.addSublayer(hinge)
        hinge.startPoint = CGPoint(x: 0, y: 0.5)
        hinge.endPoint = CGPoint(x: 1, y: 0.5)
        hinge.colors = [UIColor(white: 0.84, alpha: 0.36).cgColor, UIColor.clear.cgColor, UIColor.black.withAlphaComponent(0.65).cgColor, UIColor.white.withAlphaComponent(0.32).cgColor]
        hinge.locations = [0, 0.17, 0.83, 1]
        spine.addSubview(spineTitle)
        spineTitle.textColor = .white
        spineTitle.font = .systemFont(ofSize: 17, weight: .semibold)
        spineTitle.textAlignment = .center
        spineTitle.adjustsFontSizeToFitWidth = true
        spineTitle.minimumScaleFactor = 0.7
        spineTitle.transform = CGAffineTransform(rotationAngle: .pi / 2)
        shine.colors = [UIColor.white.withAlphaComponent(0.13).cgColor, UIColor.clear.cgColor, UIColor.white.withAlphaComponent(0.045).cgColor, UIColor.clear.cgColor]
        shine.locations = [0, 0.22, 0.60, 0.75]
        shine.startPoint = .zero
        shine.endPoint = CGPoint(x: 1, y: 0.7)
        front.layer.addSublayer(shine)
        front.layer.addSublayer(sleeveLip)
        for label in [caption, year] { label.textAlignment = .center; contentView.addSubview(label) }
        caption.font = .systemFont(ofSize: 25, weight: .semibold)
        year.font = .monospacedDigitSystemFont(ofSize: 20, weight: .medium)
        year.textColor = UIColor(white: 0.79, alpha: 1)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Not Storyboard-backed") }

    /// Dresses the case as `item`'s, of `releaseYear`'s kind. With no item it is an empty case that stands
    /// in for a film on its way: the kind's own case with no artwork and no word on it, dim, and nothing
    /// for VoiceOver.
    func configure(_ item: MediaItem?, year releaseYear: Int, discURL: URL? = nil) {
        imageTask?.cancel()
        discTask?.cancel()
        discTask = nil
        self.discURL = discURL
        discImage = nil
        self.item = item
        self.releaseYear = releaseYear
        movieTitle = item?.title ?? ""
        format = .init(year: releaseYear)
        tray.label(movieTitle, image: nil)
        tray.bluRay = format == .bluRay
        if isDisc { tray.discStreak.decade(releaseYear / 10 * 10) }
        liner.bluRay = tray.bluRay
        tray.isHidden = !isDisc
        liner.isHidden = !isDisc
        tape.isHidden = format != .vhs
        sleeveLip.isHidden = format != .vhs
        let plastic: UIColor
        switch format {
        case .film: plastic = UIColor(white: 0.66, alpha: 1)
        case .vhs: plastic = UIColor(white: 0.13, alpha: 1)
        case .dvd: plastic = UIColor(white: 0.105, alpha: 1)
        case .bluRay: plastic = UIColor(red: 0.025, green: 0.39, blue: 0.91, alpha: 0.55)
        }
        shell.image = switch format {
        case .film: UIImage(named: "TimeMachineReel")
        default: nil
        }
        front.backgroundColor = plastic
        spine.backgroundColor = plastic
        spine.isHidden = format == .film
        hub.isHidden = format != .film
        imprint.isHidden = format == .vhs || format == .film
        imprint.text = item == nil ? nil : format.label
        spineTitle.text = item?.title
        fallback.text = item?.title
        caption.text = item?.title
        year.text = item == nil ? nil : String(releaseYear)
        isAccessibilityElement = item != nil
        accessibilityLabel = item.map { [$0.title, String(releaseYear), format.label].joined(separator: ", ") }
        contentView.alpha = item == nil ? 0.3 : 1
        art.image = item?.artwork.poster.flatMap { ImageCacheManager.shared.cachedImage(for: $0) }
        fallback.isHidden = art.image != nil
        if let url = item?.artwork.poster, art.image == nil {
            imageTask = Task { @MainActor [weak self] in
                let image = await ImageCacheManager.shared.image(for: url)
                guard !Task.isCancelled else { return }
                self?.art.image = image
                self?.fallback.isHidden = image != nil
            }
        }
        if isFocused { loadDisc() }
        setNeedsLayout()
    }

    /// Whether the case shows its film's cover picture, and not its name in the picture's place.
    var hasCover: Bool { art.image != nil }

    /// A copy of the case, drawn as it is `held` in focus or as it stands at rest: what is carried between
    /// the shelf and the film's page (`RemediaTimeCarry`). It is exactly as large as the case, so it is
    /// laid out as the case is, and has no name under it and nothing for the remote or for VoiceOver.
    func carried(held: Bool) -> RemediaTimeCaseCell {
        let copy = RemediaTimeCaseCell(frame: bounds)
        copy.held = held
        copy.configure(item, year: releaseYear, discURL: discURL)
        copy.imageTask?.cancel()
        copy.art.image = art.image
        copy.fallback.isHidden = fallback.isHidden
        copy.tray.label(movieTitle, image: discImage)
        copy.caption.isHidden = true
        copy.year.isHidden = true
        copy.isUserInteractionEnabled = false
        copy.isAccessibilityElement = false
        copy.accessibilityElementsHidden = true
        return copy
    }

    private func loadDisc() {
        guard isDisc, let discURL, discImage == nil, discTask == nil else { return }
        if let cached = ImageCacheManager.shared.cachedImage(for: discURL) {
            discImage = cached
            tray.label(movieTitle, image: cached)
            return
        }
        discTask = Task { [weak self] in
            let image = await ImageCacheManager.shared.image(for: discURL)
            guard !Task.isCancelled, let self, self.discURL == discURL else { return }
            discTask = nil
            discImage = image
            tray.label(movieTitle, image: image)
        }
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        imageTask?.cancel()
        discTask?.cancel()
        discTask = nil
        discURL = nil
        discImage = nil
        tray.label("", image: nil)
        stopReflection()
        for part in [solid, lid, tape] { part.layer.removeAnimation(forKey: "handling") }
        tray.lidShadow.stop()
        tray.discStreak.stop()
        reelLight.stop()
        art.image = nil
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let area = bounds.insetBy(dx: 16, dy: 8)
        let height = max(1, area.height - 74)
        let ratio: CGFloat = switch format { case .film: 1; case .vhs: 0.57; case .dvd: 0.71; case .bluRay: 0.79 }
        let maxHeight = format == .vhs ? height * 0.735 : height
        let w = min(area.width, maxHeight * ratio), h = w / ratio
        // Nominal keep case dimensions in millimeters: DVD 135 x 190 x 14, US Blu-ray 135 x 171 x 11.
        let thickness: CGFloat = switch format { case .film: 0.12; case .vhs: 26 / 105; case .dvd: 14 / 135; case .bluRay: 11 / 135 }
        let depth = w * thickness
        solid.bounds = CGRect(x: 0, y: 0, width: w, height: h)
        solid.center = CGPoint(x: bounds.midX + 5, y: area.minY + (format == .vhs ? height / 2 : height - h / 2))
        lid.bounds = solid.bounds
        lid.layer.position = CGPoint(x: 0, y: h / 2)
        front.frame = solid.bounds
        liner.bounds = solid.bounds
        liner.center = CGPoint(x: w / 2, y: h / 2)
        liner.layer.zPosition = -1
        tray.frame = solid.bounds
        tray.layer.zPosition = -depth + 0.5
        tape.bounds = solid.bounds.insetBy(dx: w * 0.034, dy: h * 0.015)
        tape.center = CGPoint(x: w / 2, y: h / 2)
        tape.layer.zPosition = -depth * 0.5
        shell.frame = front.bounds
        front.layer.cornerRadius = format == .film ? w / 2 : format == .vhs ? 2 : 8
        sleeveLip.frame = CGRect(x: 0, y: h - 4, width: w, height: 4)
        spine.bounds = CGRect(x: 0, y: 0, width: depth, height: h)
        spine.layer.position = CGPoint(x: 0, y: h / 2)
        spine.layer.zPosition = -depth / 2
        spine.layer.transform = CATransform3DMakeRotation(-.pi / 2, 0, 1, 0)
        spine.layer.cornerRadius = 3
        spineTitle.bounds.size = CGSize(width: h - 16, height: depth)
        spineTitle.center = CGPoint(x: depth / 2, y: h / 2)
        let label: CGRect
        switch format {
        case .film: label = CGRect(x: w * 0.292, y: h * 0.29, width: w * 0.416, height: h * 0.416)
        case .vhs: label = front.bounds.insetBy(dx: 1, dy: 1)
        default: label = CGRect(x: 6, y: 25, width: w - 12, height: h - 32)
        }
        art.frame = label
        art.layer.cornerRadius = format == .film ? label.width / 2 : 3
        fallback.frame = label.insetBy(dx: 4, dy: 4)
        imprint.frame = CGRect(x: 5, y: 0, width: w - 10, height: 25)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (i, edge) in reelEdges.enumerated() {
            edge.isHidden = format != .film
            if format == .film {
                let flange = i == 0 || i == reelEdges.count - 1
                edge.frame = solid.bounds.insetBy(dx: flange ? 0 : 4, dy: flange ? 0 : 4)
                edge.cornerRadius = edge.bounds.width / 2
                edge.backgroundColor = (flange ? UIColor.lightGray : UIColor(white: i.isMultiple(of: 2) ? 0.12 : 0.19, alpha: 1)).cgColor
                edge.zPosition = -depth * CGFloat(reelEdges.count - i) / CGFloat(reelEdges.count)
            }
        }
        hub.frame = CGRect(x: w * 0.457, y: h * 0.457, width: w * 0.086, height: w * 0.086)
        hub.cornerRadius = hub.bounds.width / 2
        shine.frame = front.bounds
        hinge.frame = spine.bounds
        coverLight.layout(in: front.bounds)
        spineLight.layout(in: spine.bounds)
        reelLight.layout(in: tape.bounds)
        CATransaction.commit()
        caption.frame = CGRect(x: 0, y: area.minY + height + 12, width: bounds.width, height: 32)
        year.frame = caption.frame.offsetBy(dx: 0, dy: 30)
        pose(focused: isFocused || held, animated: false)
    }

    func reflect(since clock: Double, burst: RemediaTimeDamage.Burst = .impact) {
        guard let window, window.bounds.width > 0 else { return }
        let center = convert(CGPoint(x: bounds.midX, y: bounds.midY), to: window)
        let point = CGPoint(x: center.x / window.bounds.width, y: center.y / window.bounds.height)
        coverLight.illuminate(since: clock, at: point, gloss: format == .vhs ? 0.56 : 0.95, burst: burst)
        spineLight.illuminate(since: clock, at: point, gloss: 1, burst: burst)
        if isDisc { tray.reflect(since: clock, at: point, burst: burst) }
    }

    func stopReflection() { coverLight.stop(); spineLight.stop(); tray.stopReflection() }

    private func pose(focused: Bool, animated: Bool) {
        var perspective = CATransform3DIdentity
        perspective.m34 = -1 / 1320
        // An unfocused object rests spine out; picking it up brings its label face-on.
        let angle: CGFloat = focused ? 0.055 : (format == .film ? 0.80 : 0.99)
        let turn = CATransform3DRotate(perspective, angle, 0, 1, 0)
        let scale: CGFloat = focused ? (isDisc ? 0.88 : 1.035) : 1
        let w = solid.bounds.width, h = solid.bounds.height
        // Leave room under the sleeve for the emerging tape. Shift an open optical case
        // toward its tray so the lid can swing left without covering the neighboring case.
        let x = focused && isDisc ? w * 0.23 : 0
        let y = focused && format == .vhs ? -h * 0.15 : 0
        let handling = CATransform3DTranslate(turn, x, y, 0)
        move(solid.layer, to: CATransform3DScale(handling, scale, scale, scale), animated: animated)
        move(lid.layer, to: CATransform3DMakeRotation(focused && isDisc ? -2.12 : 0, 0, 1, 0), animated: animated)
        move(tape.layer, to: CATransform3DMakeTranslation(0, focused && format == .vhs ? h * 0.30 : 0, 0), animated: animated)
        // The lid's shadow on the tray and the light in the tape's window go by the same progress as the lid
        // and the tape, and get to their places on the same clock.
        tray.lidShadow.lid(opened: focused && isDisc ? 1 : 0, animated: animated)
        tray.discStreak.lid(opened: focused && isDisc ? 1 : 0, animated: animated)
        reelLight.tape(out: focused && format == .vhs ? 1 : 0, animated: animated)
        // A case in focus is told by its title alone: its face keeps the border it rests with.
        front.layer.borderColor = UIColor.white.withAlphaComponent(0.28).cgColor
        front.layer.borderWidth = 1
        caption.textColor = focused ? RemediaTimeCabin.amber : UIColor(white: 1, alpha: 0.78)
        caption.font = .systemFont(ofSize: 25, weight: focused ? .bold : .semibold)
    }

    private func move(_ layer: CALayer, to target: CATransform3D, animated: Bool) {
        guard !CATransform3DEqualToTransform(layer.transform, target) else { return }
        let current = layer.presentation()?.transform ?? layer.transform
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.transform = target
        layer.removeAnimation(forKey: "handling")
        if animated, !UIAccessibility.isReduceMotionEnabled {
            let move = CABasicAnimation(keyPath: "transform")
            move.fromValue = current
            move.toValue = target
            move.duration = RemediaMotion.timeMachineCaseOpen
            move.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            layer.add(move, forKey: "handling")
        }
        CATransaction.commit()
    }

    override func didUpdateFocus(in context: UIFocusUpdateContext, with coordinator: UIFocusAnimationCoordinator) {
        super.didUpdateFocus(in: context, with: coordinator)
        if isFocused { loadDisc() } else { discTask?.cancel(); discTask = nil }
        pose(focused: isFocused || held, animated: true)
    }
}
