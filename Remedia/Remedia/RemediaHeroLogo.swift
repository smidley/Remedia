//
//  RemediaHeroLogo.swift
//  Remedia
//
//  The Home hero's title logo, sized by its visible lettering and shaded where pale lettering crosses a bright
//  backdrop. The rules are pure (`RemediaHeroLogoRules.swift`); this is the part that reads pictures and draws.
//
//  - Measuring: each logo is read once, on a queue of its own, off Swift's pool (pixel math only: the
//    simulator's Vision saliency is no use, and an analysis on the pool starves a three-core Apple TV). The
//    result is kept by the logo's address. The slide waits for it before it fades in, so a logo never changes
//    size on screen.
//  - Shading: a soft black ellipse behind the logo, only as dark as the contrast rule asks for the backdrop
//    under it as the hero shows it (the backdrop with the hero's own scrim), and nothing where the lettering is
//    dark or the picture already stands out. It lies behind the logo only: the backdrop and its scrim are
//    untouched, so the rest of the artwork keeps its brightness.
//

import UIKit

@MainActor
final class RemediaHeroLogo {

    /// A logo ready to show: cut to what shows, drawn at the size its lettering asks for.
    struct Fit: @unchecked Sendable {
        let image: UIImage
        let ink: RemediaLogoInk
    }

    // MARK: - Measuring

    private final class Kept { let fit: Fit?; init(_ fit: Fit?) { self.fit = fit } }
    private static let kept = NSCache<NSURL, Kept>()
    private nonisolated static let queue = DispatchQueue(label: "remedia.hero-logo", qos: .userInitiated)

    /// The logo cut and sized by its lettering, or nil when nothing can be measured (the picture is used as it is).
    static func fit(_ image: UIImage, key: URL) async -> Fit? {
        if let hit = kept.object(forKey: key as NSURL) { return hit.fit }
        guard let cg = image.cgImage else { return nil }
        let fit: Fit? = await withCheckedContinuation { continuation in
            queue.async { continuation.resume(returning: measure(cg)) }
        }
        kept.setObject(Kept(fit), forKey: key as NSURL)
        return fit
    }

    private nonisolated static func measure(_ cg: CGImage) -> Fit? {
        let s = min(1, 400 / Double(max(cg.width, cg.height)))
        let w = max(1, Int((Double(cg.width) * s).rounded())), h = max(1, Int((Double(cg.height) * s).rounded()))
        guard let pixels = draw(cg, into: CGRect(x: 0, y: 0, width: w, height: h), width: w, height: h, opaque: false),
              let ink = RemediaLogoInk.measure(pixels: pixels, width: w, height: h),
              let layout = RemediaLogoLayout.fit(ink, pixels: CGSize(width: cg.width, height: cg.height)),
              let cropped = cg.cropping(to: layout.crop) else { return nil }
        // The picture's scale is what makes its size in points the layout's, so the view needs no size of its own.
        let image = UIImage(cgImage: cropped, scale: CGFloat(cropped.width) / layout.size.width, orientation: .up)
        return Fit(image: image, ink: ink)
    }

    /// `cg` drawn into `rect` of a `width` by `height` bitmap: RGBA, 8 bits, top row first.
    private nonisolated static func draw(_ cg: CGImage, into rect: CGRect, width: Int, height: Int, opaque: Bool) -> [UInt8]? {
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let drawn = pixels.withUnsafeMutableBytes { raw -> Bool in
            guard let ctx = CGContext(data: raw.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: (opaque ? CGImageAlphaInfo.noneSkipLast : CGImageAlphaInfo.premultipliedLast).rawValue) else { return false }
            ctx.interpolationQuality = .medium
            ctx.draw(cg, in: rect)
            return true
        }
        return drawn ? pixels : nil
    }

    /// How much black pale lettering `ink` needs over the part of `backdrop` that lies behind `region`, 0 when none.
    /// `region` is where the logo stands, as fractions of the screen; `screen` is the screen's size, since the
    /// backdrop fills it and is cut to its shape.
    private nonisolated static func darkening(ink: RemediaLogoInk, backdrop: CGImage, region: CGRect, screen: CGSize) -> Double {
        guard ink.luminance >= RemediaLogoContrast.pale else { return 0 }
        let image = RemediaLogoContrast.imageRegion(of: region, imageAspect: CGFloat(backdrop.width) / CGFloat(backdrop.height),
                                                    viewAspect: screen.width / screen.height)
        let pixelRect = CGRect(x: image.minX * CGFloat(backdrop.width), y: image.minY * CGFloat(backdrop.height),
                               width: image.width * CGFloat(backdrop.width), height: image.height * CGFloat(backdrop.height)).integral
            .intersection(CGRect(x: 0, y: 0, width: backdrop.width, height: backdrop.height))
        guard !pixelRect.isNull, pixelRect.width >= 1, pixelRect.height >= 1, let part = backdrop.cropping(to: pixelRect) else { return 0 }
        let w = 48, h = max(4, Int((48 * pixelRect.height / pixelRect.width).rounded()))
        guard let pixels = draw(part, into: CGRect(x: 0, y: 0, width: w, height: h), width: w, height: h, opaque: true) else { return 0 }
        let behind = RemediaLogoContrast.brightness(pixels: pixels, width: w, height: h) { p in
            RemediaHeroScrim.alpha(at: CGPoint(x: region.minX + p.x * region.width, y: region.minY + p.y * region.height))
        }
        return RemediaLogoContrast.darkening(letters: ink.luminance, behind: behind)
    }

    // MARK: - The slide's logo

    private let shade = ShadeView()
    private weak var logoView: UIImageView?
    private weak var slide: UIView?
    private var ink: RemediaLogoInk?
    private var backdrop: URL?
    private var asked: (backdrop: URL, region: CGRect)?
    /// The page is leaving: nothing is asked until the next title's logo is shown.
    private var retired = false
    private var task: Task<Void, Never>?

    /// The shade stands behind the slide, in the slide's own superview and not in the slide: the slide is
    /// snapshotted when a page slides out, and a snapshot is cut at the slide's bounds, which would show the shade's
    /// edge sliding away.
    func install(behind logoView: UIImageView, in slide: UIView) {
        self.logoView = logoView
        self.slide = slide
        shade.alpha = 0
    }

    /// The slide's lift as the page scrolls: the shade rises with the logo.
    func lift(_ transform: CGAffineTransform) {
        shade.transform = transform
        if transform.isIdentity { slide?.setNeedsLayout() }   // a layout met while lifted was skipped
    }

    /// The page is leaving: the shade goes with the old title.
    func retire() {
        task?.cancel()
        asked = nil
        retired = true
        RemediaMotion.animate(HeroPageMotion.outgoingFade, { self.shade.alpha = 0 })
    }

    /// The logo on screen (nil: none, so no shade) and the backdrop the hero shows behind it.
    func show(_ fit: Fit?, backdrop: URL?) {
        task?.cancel()
        asked = nil
        retired = false
        ink = fit?.ink
        self.backdrop = backdrop
        shade.alpha = 0
        slide?.setNeedsLayout()
    }

    /// The same logo is shown again (another episode of the show): its shade, retired with the page before, is asked for anew.
    func reuse(backdrop: URL?) {
        task?.cancel()
        asked = nil
        retired = false
        self.backdrop = backdrop
        slide?.setNeedsLayout()
    }

    /// Called as the slide lays out: puts the shade round the logo and asks what the backdrop behind it needs.
    func layout() {
        guard let logoView, let slide, let host = slide.superview else { return }
        if shade.superview !== host { host.insertSubview(shade, belowSubview: slide) }
        let rest = logoView.superview != nil && !logoView.isHidden && logoView.bounds.width > 1
        shade.isHidden = !rest || ink == nil
        guard rest, ink != nil else { return }
        if slide.transform.isIdentity {
            let rect = host.convert(logoView.bounds, from: logoView)
            shade.transform = .identity
            shade.frame = rect.insetBy(dx: -(rect.width * 0.3 + 70), dy: -(rect.height * 0.8 + 50))
        }
        guard !retired, let window = logoView.window, let backdrop, let ink, slide.transform.isIdentity, window.bounds.width > 0 else { return }
        let onScreen = logoView.convert(logoView.bounds, to: nil)
        let region = CGRect(x: onScreen.minX / window.bounds.width, y: onScreen.minY / window.bounds.height,
                            width: onScreen.width / window.bounds.width, height: onScreen.height / window.bounds.height)
        if let asked, asked.backdrop == backdrop, abs(asked.region.minX - region.minX) < 0.002, abs(asked.region.minY - region.minY) < 0.002,
           abs(asked.region.width - region.width) < 0.002, abs(asked.region.height - region.height) < 0.002 { return }
        asked = (backdrop, region)
        let screen = window.bounds.size
        task?.cancel()
        task = Task { [weak self] in
            // The hero's own backdrop is in the image cache by now; asking again shares its load.
            guard let image = await ImageCacheManager.shared.imageFullSize(for: backdrop), let cg = image.cgImage, !Task.isCancelled else {
                // A backdrop that did not come is asked for again at the next layout, unless this ask was let go.
                if !Task.isCancelled { self?.asked = nil }
                return
            }
            let strength: Double = await withCheckedContinuation { continuation in
                Self.queue.async { continuation.resume(returning: Self.darkening(ink: ink, backdrop: cg, region: region, screen: screen)) }
            }
            guard !Task.isCancelled, let self, self.asked?.backdrop == backdrop else { return }
            let target = CGFloat(strength)
            RemediaMotion.animate(RemediaMotion.settle, { self.shade.alpha = target })
        }
    }

    /// A soft black ellipse: full behind the lettering, nothing at its edge.
    private final class ShadeView: UIView {
        override class var layerClass: AnyClass { CAGradientLayer.self }
        override init(frame: CGRect) {
            super.init(frame: frame)
            isUserInteractionEnabled = false
            backgroundColor = .clear
            let g = layer as! CAGradientLayer   // swiftlint:disable:this force_cast
            g.type = .radial
            g.startPoint = CGPoint(x: 0.5, y: 0.5)
            g.endPoint = CGPoint(x: 1, y: 1)
            let alphas: [CGFloat] = [1, 1, 0.8, 0.5, 0.2, 0.06, 0]
            g.colors = alphas.map { UIColor.black.withAlphaComponent($0).cgColor }
            g.locations = [0, 0.35, 0.5, 0.68, 0.82, 0.92, 1]
        }
        required init?(coder: NSCoder) { fatalError() }
    }
}
