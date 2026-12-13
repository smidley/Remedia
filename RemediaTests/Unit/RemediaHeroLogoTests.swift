import QuartzCore
import UIKit
import XCTest
@testable import Remedia

/// The rules that size a hero logo by its visible lettering and deepen the backdrop behind pale lettering
/// (`RemediaHeroLogoRules.swift`), on synthetic pictures.
@MainActor
final class RemediaHeroLogoTests: XCTestCase {

    // MARK: - Synthetic pictures

    /// A transparent canvas with filled boxes: premultiplied RGBA, the way a drawn bitmap holds it.
    private struct Canvas {
        let width: Int, height: Int
        var pixels: [UInt8]
        init(_ width: Int, _ height: Int) { self.width = width; self.height = height; pixels = [UInt8](repeating: 0, count: width * height * 4) }
        mutating func fill(_ x: Int, _ y: Int, _ w: Int, _ h: Int, white: Double = 1, alpha: Double = 1) {
            for yy in y..<(y + h) { for xx in x..<(x + w) {
                let i = (yy * width + xx) * 4
                let v = UInt8((white * alpha * 255).rounded())
                pixels[i] = v; pixels[i + 1] = v; pixels[i + 2] = v; pixels[i + 3] = UInt8((alpha * 255).rounded())
            } }
        }
        /// Lettering: `strokes` bars of a given thickness spread over the box, so coverage is thin or bold.
        mutating func letters(_ x: Int, _ y: Int, _ w: Int, _ h: Int, thickness: Int, gap: Int? = nil, white: Double = 1) {
            var xx = x
            while xx + thickness <= x + w { fill(xx, y, thickness, h, white: white); xx += thickness + (gap ?? thickness * 2) }
            fill(x, y, w, 1, white: white); fill(x, y + h - 1, w, 1, white: white)   // keep the box's top and foot solid
            fill(x + w - thickness, y, thickness, h, white: white)
        }
        var ink: RemediaLogoInk? { RemediaLogoInk.measure(pixels: pixels, width: width, height: height) }
    }

    // MARK: - The lettering

    func test_ink_isTheBoxOfWhatShows_notOfThePicture() throws {
        var c = Canvas(400, 200)
        c.fill(100, 80, 200, 40)
        let ink = try XCTUnwrap(c.ink)
        XCTAssertEqual(ink.letters, CGRect(x: 0.25, y: 0.4, width: 0.5, height: 0.2))
        XCTAssertEqual(ink.luminance, 1, accuracy: 0.01)
    }

    func test_ink_aFaintShadow_isInTheExtent_notInTheLettering() throws {
        var c = Canvas(400, 200)
        c.fill(100, 80, 200, 40)
        c.fill(90, 70, 220, 62, white: 0, alpha: 0.12)        // a soft shadow around it, drawn first would be under; here beside
        c.fill(100, 80, 200, 40)
        let ink = try XCTUnwrap(c.ink)
        XCTAssertEqual(ink.letters.width, 0.5, accuracy: 0.003)
        XCTAssertGreaterThan(ink.extent.width, ink.letters.width + 0.02, "the shadow is cut with the picture, not sized")
    }

    func test_ink_nothingShowing_isNil() {
        XCTAssertNil(Canvas(64, 64).ink)
        var faint = Canvas(64, 64)
        faint.fill(0, 0, 64, 64, alpha: 0.03)
        XCTAssertNil(faint.ink)
    }

    func test_ink_coverage_isLowForThinScript_andHighForBoldType() throws {
        var thin = Canvas(600, 120), bold = Canvas(600, 120)
        thin.letters(0, 0, 600, 120, thickness: 3, gap: 21)
        bold.letters(0, 0, 600, 120, thickness: 24, gap: 8)
        let t = try XCTUnwrap(thin.ink).coverage, b = try XCTUnwrap(bold.ink).coverage
        XCTAssertLessThan(t, 0.3)
        XCTAssertGreaterThan(b, 0.6)
    }

    func test_ink_luminance_tellsPaleFromDarkLettering() throws {
        var pale = Canvas(100, 50), dark = Canvas(100, 50)
        pale.fill(10, 10, 80, 30, white: 1)
        dark.fill(10, 10, 80, 30, white: 0.1)
        XCTAssertGreaterThan(try XCTUnwrap(pale.ink).luminance, 0.9)
        XCTAssertLessThan(try XCTUnwrap(dark.ink).luminance, 0.05)
    }

    func test_ink_ofHalfTransparentLettering_isJudgedByItsColour_notItsAlpha() throws {
        var c = Canvas(100, 50)
        c.fill(10, 10, 80, 30, white: 1, alpha: 0.6)
        XCTAssertGreaterThan(try XCTUnwrap(c.ink).luminance, 0.9)
    }

    // MARK: - The size

    private func layout(_ canvas: Canvas) throws -> RemediaLogoLayout {
        try XCTUnwrap(RemediaLogoLayout.fit(try XCTUnwrap(canvas.ink), pixels: CGSize(width: canvas.width, height: canvas.height)))
    }

    /// The visible lettering's size on screen, which is what the viewer judges.
    private func lettering(_ canvas: Canvas) throws -> CGSize {
        let ink = try XCTUnwrap(canvas.ink)
        let l = try layout(canvas)
        let scale = l.size.width / l.crop.width
        return CGSize(width: ink.letters.width * CGFloat(canvas.width) * scale, height: ink.letters.height * CGFloat(canvas.height) * scale)
    }

    func test_aWideWordmark_andAStackedLogo_getComparableSize() throws {
        var wide = Canvas(1600, 200), stacked = Canvas(700, 600)
        wide.letters(0, 60, 1600, 80, thickness: 8)        // 20:1
        stacked.letters(100, 100, 480, 400, thickness: 40) // 1.2:1
        let w = try lettering(wide), s = try lettering(stacked)
        let wideArea = w.width * w.height, stackedArea = s.width * s.height
        XCTAssertLessThan(max(wideArea, stackedArea) / min(wideArea, stackedArea), 2.2)
        XCTAssertGreaterThan(w.width, s.width * 1.5, "a wide wordmark is allowed to be wide")
    }

    func test_transparentMargins_doNotMakeALogoSmaller() throws {
        var tight = Canvas(500, 150), margins = Canvas(1500, 1000)
        tight.letters(0, 0, 500, 150, thickness: 20)
        margins.letters(500, 425, 500, 150, thickness: 20)
        let a = try lettering(tight), b = try lettering(margins)
        XCTAssertEqual(a.width, b.width, accuracy: 1)
        XCTAssertEqual(a.height, b.height, accuracy: 1)
        let l = try layout(margins)
        XCTAssertLessThan(l.crop.width, 600, "the margins are cut away, so the lettering stands on the text's margin")
    }

    func test_aLogo_keepsItsProportions() throws {
        var c = Canvas(900, 300)
        c.letters(50, 80, 700, 140, thickness: 14)
        let l = try layout(c)
        XCTAssertEqual(l.size.width / l.size.height, l.crop.width / l.crop.height, accuracy: 0.001)
    }

    func test_aLogo_neverPassesTheHeroFrame() throws {
        var tall = Canvas(300, 900), wide = Canvas(3000, 60)
        tall.letters(0, 0, 300, 900, thickness: 30)
        wide.letters(0, 0, 3000, 60, thickness: 6)
        for canvas in [tall, wide] {
            let l = try layout(canvas)
            XCTAssertLessThanOrEqual(l.size.width, RemediaLogoLayout.hero.maxWidth + 0.5)
            XCTAssertLessThanOrEqual(l.size.height, RemediaLogoLayout.hero.maxHeight + 0.5)
        }
    }

    func test_delicateLettering_getsALittleMoreSize_thanBoldLettering() throws {
        var thin = Canvas(600, 150), bold = Canvas(600, 150)
        thin.letters(0, 0, 600, 150, thickness: 3, gap: 21)
        bold.letters(0, 0, 600, 150, thickness: 30, gap: 10)
        let t = try lettering(thin), b = try lettering(bold)
        XCTAssertGreaterThan(t.width, b.width)
        XCTAssertLessThan(t.width / b.width, 1.6, "a little, never a different logo")
    }

    func test_theCrop_keepsEverythingThatShows() throws {
        var c = Canvas(400, 200)
        c.fill(100, 80, 200, 40)
        c.fill(92, 74, 216, 56, white: 0, alpha: 0.1)
        c.fill(100, 80, 200, 40)
        let l = try layout(c)
        XCTAssertLessThanOrEqual(l.crop.minX, 92)
        XCTAssertGreaterThanOrEqual(l.crop.maxX, 308)
    }

    func test_aSoftShadow_doesNotPushTheCropPastTheFrame() throws {
        var c = Canvas(1800, 400)
        c.fill(100, 150, 1600, 100, white: 1)               // lettering as wide as the frame allows
        c.fill(40, 100, 1720, 200, white: 0, alpha: 0.1)    // a soft shadow round it
        c.fill(100, 150, 1600, 100, white: 1)
        let l = try layout(c)
        XCTAssertLessThanOrEqual(l.size.width, RemediaLogoLayout.hero.maxWidth + 0.5, "what is shown is the crop")
        XCTAssertLessThanOrEqual(l.size.height, RemediaLogoLayout.hero.maxHeight + 0.5)
    }

    func test_aPictureWithNoLettering_hasNoLayout() {
        let ink = RemediaLogoInk(letters: .zero, extent: .zero, coverage: 0, luminance: 0)
        XCTAssertNil(RemediaLogoLayout.fit(ink, pixels: CGSize(width: 100, height: 100)))
    }

    // MARK: - The contrast

    func test_paleLettering_overABrightBackdrop_getsBlack() {
        let a = RemediaLogoContrast.darkening(letters: 0.95, behind: 0.8)
        XCTAssertGreaterThan(a, 0.2)
        XCTAssertLessThanOrEqual(a, RemediaLogoContrast.most)
    }

    func test_paleLettering_overADarkBackdrop_getsNone() {
        XCTAssertEqual(RemediaLogoContrast.darkening(letters: 0.95, behind: 0.02), 0)
        XCTAssertEqual(RemediaLogoContrast.darkening(letters: 0.95, behind: 0.15), 0, "already above the ratio")
    }

    func test_darkLettering_getsNone_whateverIsBehindIt() {
        XCTAssertEqual(RemediaLogoContrast.darkening(letters: 0.05, behind: 0.9), 0)
        XCTAssertEqual(RemediaLogoContrast.darkening(letters: 0.2, behind: 0.9), 0)
    }

    func test_theBlack_bringsTheLetteringUpToTheTarget() {
        let letters = 0.9, behind = 0.4
        let a = RemediaLogoContrast.darkening(letters: letters, behind: behind)
        XCTAssertLessThan(a, RemediaLogoContrast.most, "a case the cap does not bind")
        let seen = behind * pow(1 - a, RemediaLogoContrast.blendExponent)
        XCTAssertEqual((letters + 0.05) / (seen + 0.05), RemediaLogoContrast.target, accuracy: 0.01)
    }

    func test_theBlack_neverPassesTheCap() {
        XCTAssertEqual(RemediaLogoContrast.darkening(letters: 1, behind: 0.99), RemediaLogoContrast.most)
    }

    func test_theBlack_growsWithTheBrightness() {
        let mid = RemediaLogoContrast.darkening(letters: 0.9, behind: 0.45)
        let high = RemediaLogoContrast.darkening(letters: 0.9, behind: 0.7)
        XCTAssertGreaterThan(high, mid)
    }

    func test_brightness_isTheBrightPlaces_notTheMean() {
        // A third bright, two thirds dark: the mean is dark, the bright places decide.
        var px = [UInt8](repeating: 0, count: 30 * 4)
        for i in 0..<30 { px[i * 4 + 3] = 255; if i < 10 { px[i * 4] = 255; px[i * 4 + 1] = 255; px[i * 4 + 2] = 255 } }
        let b = RemediaLogoContrast.brightness(pixels: px, width: 30, height: 1)
        XCTAssertGreaterThan(b, 0.9)
    }

    func test_brightness_countsTheScrimOverIt() {
        let px = [UInt8](repeating: 255, count: 16 * 4)
        let bare = RemediaLogoContrast.brightness(pixels: px, width: 4, height: 4)
        let seen = RemediaLogoContrast.brightness(pixels: px, width: 4, height: 4) { _ in 0.5 }
        XCTAssertEqual(seen, bare * pow(0.5, RemediaLogoContrast.blendExponent), accuracy: 0.001, "black over encoded colour leaves less than half the light")
    }

    func test_aRegionOfTheScreen_isFoundInAPictureCutToFillIt() {
        let region = CGRect(x: 0.1, y: 0.5, width: 0.2, height: 0.1)
        XCTAssertEqual(RemediaLogoContrast.imageRegion(of: region, imageAspect: 16 / 9, viewAspect: 16 / 9), region)
        // A square picture across a 16:9 screen loses its top and bottom: the screen's centre line stays the centre.
        let square = RemediaLogoContrast.imageRegion(of: region, imageAspect: 1, viewAspect: 16 / 9)
        XCTAssertEqual(square.minX, 0.1, accuracy: 0.0001)
        XCTAssertEqual(square.height, 0.1 * (9.0 / 16.0), accuracy: 0.0001)
        XCTAssertEqual(square.minY, 0.5, accuracy: 0.0001)
        // A panorama loses its sides.
        let wide = RemediaLogoContrast.imageRegion(of: CGRect(x: 0, y: 0, width: 1, height: 1), imageAspect: 32 / 9, viewAspect: 16 / 9)
        XCTAssertEqual(wide.width, 0.5, accuracy: 0.0001)
        XCTAssertEqual(wide.minX, 0.25, accuracy: 0.0001)
    }

    // MARK: - The scrim

    /// The model has to say what the hero's own gradient layers draw, or the contrast is worked out on another picture.
    func test_theScrimModel_matchesWhatTheGradientLayersDraw() throws {
        let size = CGSize(width: 192, height: 108)
        let root = CALayer()
        root.frame = CGRect(origin: .zero, size: size)
        root.backgroundColor = UIColor.white.cgColor
        for layer in RemediaHeroScrim.layers {
            let g = CAGradientLayer()
            g.type = layer.radial ? .radial : .axial
            g.colors = layer.alphas.map { UIColor.black.withAlphaComponent($0).cgColor }
            g.locations = layer.locations?.map { NSNumber(value: $0) }
            g.startPoint = layer.start
            g.endPoint = layer.end
            g.frame = root.bounds
            root.addSublayer(g)
        }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let image = UIGraphicsImageRenderer(size: size, format: format).image { root.render(in: $0.cgContext) }
        let cg = try XCTUnwrap(image.cgImage)
        var px = [UInt8](repeating: 0, count: 192 * 108 * 4)
        let ctx = try XCTUnwrap(CGContext(data: &px, width: 192, height: 108, bitsPerComponent: 8, bytesPerRow: 192 * 4,
                                          space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: 192, height: 108))
        var worst = 0.0
        for gy in 0..<9 { for gx in 0..<9 {
            let x = Int(Double(gx) / 8 * 191), y = Int(Double(gy) / 8 * 107)
            let drawn = 1 - Double(px[(y * 192 + x) * 4]) / 255
            let modelled = RemediaHeroScrim.alpha(at: CGPoint(x: (Double(x) + 0.5) / 192, y: (Double(y) + 0.5) / 108))
            worst = max(worst, abs(drawn - modelled))
        } }
        XCTAssertLessThan(worst, 0.03, "the model is off by \(worst) somewhere")
    }

    func test_theScrim_isDarkestAtTheFarCorner_andClearNearTheTopOfTheArt() {
        XCTAssertGreaterThan(RemediaHeroScrim.alpha(at: CGPoint(x: 1, y: 1)), 0.5)
        XCTAssertLessThan(RemediaHeroScrim.alpha(at: CGPoint(x: 0.7, y: 0.05)), 0.05)
    }

    // MARK: - On screen

    /// A drawn logo: white lettering in a box inside a transparent picture.
    private func drawnLogo(picture: CGSize, letters: CGRect) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        return UIGraphicsImageRenderer(size: picture, format: format).image { ctx in
            UIColor.white.setFill()
            ctx.fill(letters)
        }
    }

    func test_aLogo_isCutAndSized_beforeItShows() async throws {
        let image = drawnLogo(picture: CGSize(width: 900, height: 600), letters: CGRect(x: 300, y: 250, width: 300, height: 100))
        let found = await RemediaHeroLogo.fit(image, key: URL(string: "https://example.invalid/logo-a-\(UUID())")!)
        let fit = try XCTUnwrap(found)
        // The margins are cut away: the picture is the lettering and a hair, shown at a size of its own.
        XCTAssertLessThan(fit.image.size.width, 450)
        XCTAssertEqual(fit.image.size.width / fit.image.size.height, 3, accuracy: 0.3)
        XCTAssertLessThanOrEqual(fit.image.size.height, RemediaLogoLayout.hero.maxHeight + 0.5)
        XCTAssertGreaterThan(fit.ink.luminance, 0.9)
    }

    func test_aLogoMeasuredBefore_isNotMeasuredAgain() async throws {
        let key = URL(string: "https://example.invalid/logo-b-\(UUID())")!
        let one = await RemediaHeroLogo.fit(drawnLogo(picture: CGSize(width: 400, height: 200), letters: CGRect(x: 50, y: 50, width: 300, height: 100)), key: key)
        let first = try XCTUnwrap(one)
        // A different picture under the same address is not looked at: the address is the key.
        let two = await RemediaHeroLogo.fit(drawnLogo(picture: CGSize(width: 400, height: 200), letters: CGRect(x: 0, y: 0, width: 400, height: 200)), key: key)
        let again = try XCTUnwrap(two)
        XCTAssertEqual(first.image.size, again.image.size)
    }

    func test_aPictureWithNothingOnIt_isShownAsItIs() async {
        let blank = drawnLogo(picture: CGSize(width: 200, height: 100), letters: .zero)
        let fit = await RemediaHeroLogo.fit(blank, key: URL(string: "https://example.invalid/logo-c-\(UUID())")!)
        XCTAssertNil(fit)
    }

    func test_theHeroBackdrop_drawsTheScrimTheContrastRuleReads() {
        let backdrop = HeroBackdropView(frame: CGRect(x: 0, y: 0, width: 1920, height: 1080))
        let drawn = (backdrop.layer.sublayers ?? []).compactMap { $0 as? CAGradientLayer }
        for scrim in RemediaHeroScrim.layers {
            let match = drawn.first { $0.type == (scrim.radial ? .radial : .axial) && $0.colors?.count == scrim.alphas.count && $0.startPoint == scrim.start }
            XCTAssertNotNil(match, "a scrim layer of the model is not drawn")
            let alphas = (match?.colors as? [CGColor])?.map { Double($0.alpha) } ?? []
            for (a, b) in zip(alphas, scrim.alphas) { XCTAssertEqual(a, b, accuracy: 0.001) }
        }
    }
}
