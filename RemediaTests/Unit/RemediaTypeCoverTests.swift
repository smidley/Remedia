// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import TVUIKit
import UIKit
import XCTest
@testable import Remedia

/// A film or a show with no poster wears a cover set in type: its title in large letters, its
/// year under them, on a muted colour of its backdrop, or on a neutral ground. It stands where the poster
/// tile's failure card stood. It is no artwork (the tile still says it has none, and it casts no light on
/// the shelf), and a poster that comes after all dissolves in over it.
///
/// No test here asks anything of a network or of a server. A picture is a file the test writes where the
/// image cache keeps what it has downloaded, under an address no loader can load: asked for, such an
/// address fails at once, and the image cache gives up after its three tries, some two seconds on. Waits
/// are by the clock. A unit test shows no picture: how a cover looks from the couch is walked.
@MainActor
final class RemediaTypeCoverTests: XCTestCase {

    private let orange = UIColor(red: 1, green: 0.5, blue: 0, alpha: 1)
    private let blue = UIColor(red: 0.1, green: 0.3, blue: 0.9, alpha: 1)
    /// What a cover takes from a backdrop that is all `orange`, and from one that is all `blue`.
    private var orangeGround: UIColor { RemediaTypeCover.ground(red: 1, green: 0.5, blue: 0) }
    private var blueGround: UIColor { RemediaTypeCover.ground(red: 0.1, green: 0.3, blue: 0.9) }

    // MARK: - What the tests show

    /// An address no loader can load, and no server could size.
    private func address(_ name: String) throws -> URL {
        try XCTUnwrap(URL(string: "remedia-test://pictures/\(name)-\(UUID().uuidString).png"))
    }

    /// A backdrop's address as a Jellyfin server names it: one a small copy can be asked of.
    private func backdropAddress() throws -> URL {
        try XCTUnwrap(URL(string: "remedia-test://pictures/Items/\(UUID().uuidString)/Images/Backdrop?tag=cover"))
    }

    /// The small copy of `backdrop` that a cover asks for.
    private func small(_ backdrop: URL) -> URL {
        ArtworkSizing.fitted(backdrop, maxPixel: RemediaTypeCover.sample)
    }

    /// Puts a picture of one colour where the image cache keeps what it has downloaded for `url`, and
    /// nowhere in memory: the cache finds it on disk and asks nobody for it.
    private func keep(_ colour: UIColor, for url: URL, size: CGSize = CGSize(width: 64, height: 36)) throws {
        let folder = try XCTUnwrap(FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first)
            .appendingPathComponent(ImageCacheManager.directoryName)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let picture = UIGraphicsImageRenderer(size: size, format: format).image { context in
            colour.setFill()
            context.fill(CGRect(origin: .zero, size: size))
        }
        let file = folder.appendingPathComponent(url.absoluteString.sha256Hash())
        try XCTUnwrap(picture.pngData()).write(to: file)
        addTeardownBlock { try? FileManager.default.removeItem(at: file) }
    }

    /// Has the image cache load what is kept for `url`, so that it holds it in memory.
    private func intoMemory(_ url: URL) async {
        let loaded = await ImageCacheManager.shared.image(for: url)
        XCTAssertNotNil(loaded, "premise: the picture was not loaded from where the test kept it")
    }

    /// A title of a made-up server. A film unless told otherwise, with no artwork unless given some.
    private func title(_ name: String, _ kind: MediaKind = .movie, year: Int? = nil, poster: URL? = nil,
                       backdrop: URL? = nil) -> MediaItem {
        MediaItem(ref: MediaItemRef(providerID: "jellyfin:covers", itemID: UUID().uuidString), kind: kind, title: name,
                  sortTitle: nil, overview: nil, year: year, runtime: 6000, parentRef: nil, grandparentRef: nil,
                  episodeNumber: nil, seasonNumber: nil, childProgress: nil,
                  userState: MediaUserState(isPlayed: false, viewOffset: 0, isFavorite: false, lastViewedAt: nil),
                  artwork: MediaArtwork(poster: poster, backdrop: backdrop, thumbnail: nil, logo: nil),
                  parentArtwork: nil, grandparentArtwork: nil)
    }

    /// A poster tile, as large as a library's list makes it. In no window until a test puts it in one.
    private func tile() -> PosterCell {
        let cell = PosterCell(frame: CGRect(origin: .zero, size: MediaRowMetrics.poster.frame))
        addTeardownBlock { @MainActor in cell.prepareForReuse() }   // stops whatever the tile still loads
        return cell
    }

    /// A window of the test's own on the simulator's screen: a view in no window asks for no backdrop,
    /// and UIKit attaches no animation to a view whose window is on no screen.
    private func shownWindow() async throws -> UIWindow {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        window.rootViewController = UIViewController()
        window.isHidden = false
        addTeardownBlock { @MainActor in window.isHidden = true }
        await eventually { window.layer.presentation() != nil }
        XCTAssertNotNil(window.layer.presentation(), "premise: the test's window is on the simulator's screen")
        return window
    }

    /// Puts `cell` on screen in `window`, away from its corner.
    private func show(_ cell: PosterCell, in window: UIWindow) throws {
        let page = try XCTUnwrap(window.rootViewController?.view)
        cell.frame.origin = CGPoint(x: 200, y: 200)
        page.addSubview(cell)
        XCTAssertNotNil(cell.window, "premise: the tile is on screen")
    }

    // MARK: - Reading a tile

    private func views<V: UIView>(_ type: V.Type, in root: UIView) -> [V] {
        root.subviews.flatMap { [$0 as? V].compactMap { $0 } + views(type, in: $0) }
    }

    /// The tile's cover set in type, up or not.
    private func typeCover(of cell: PosterCell, file: StaticString = #filePath, line: UInt = #line) throws -> RemediaTypeCover.View {
        try XCTUnwrap(views(RemediaTypeCover.View.self, in: cell).first, "the poster tile has no cover set in type",
                      file: file, line: line)
    }

    /// Whether `view` shows: neither it nor anything it lies in, up to `root`, is hidden.
    private func shows(_ view: UIView, in root: UIView) -> Bool {
        var next: UIView? = view
        while let here = next {
            if here.isHidden { return false }
            if here === root { return true }
            next = here.superview
        }
        return true
    }

    /// The glyph of the failure card, and whatever else the tile draws as a picture right on its poster.
    private func glyphs(beside cover: UIView) -> [UIView] {
        (cover.superview?.subviews ?? []).filter { $0 is UIImageView && !$0.isHidden }
    }

    /// Whether a dissolve is under way in `view`.
    private func dissolving(_ view: UIView) -> Bool {
        (view.layer.animationKeys() ?? []).contains { view.layer.animation(forKey: $0) is CATransition }
    }

    /// The load a poster has in flight: its `imageLoadTask`.
    private func keptLoad(of poster: PosterCell) throws -> Task<Void, Never> {
        let kept = Mirror(reflecting: poster).children.first { $0.label == "imageLoadTask" }?.value as? Task<Void, Never>
        return try XCTUnwrap(kept, "a poster that is loading keeps no load as `imageLoadTask`: keptLoad(of:) has to follow PosterCell")
    }

    // MARK: - Colours

    /// A colour's parts, 0 to 1.
    private func parts(_ colour: UIColor?) -> (red: CGFloat, green: CGFloat, blue: CGFloat) {
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        colour?.getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        return (red, green, blue)
    }

    private func hsb(_ colour: UIColor) -> (hue: CGFloat, saturation: CGFloat, brightness: CGFloat) {
        var hue: CGFloat = 0, saturation: CGFloat = 0, brightness: CGFloat = 0, alpha: CGFloat = 0
        colour.getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha)
        return (hue, saturation, brightness)
    }

    /// The luminance of a colour, 0 for black to 1 for white (sRGB's curve).
    private func luminance(_ red: CGFloat, _ green: CGFloat, _ blue: CGFloat) -> Double {
        func linear(_ part: CGFloat) -> Double {
            let value = Double(part)
            return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
    }

    /// How far letters of `ink`, a white that may be see-through, stand above `ground`: 1 to 21.
    private func contrast(of ink: UIColor, on ground: UIColor) -> Double {
        var white: CGFloat = 0, alpha: CGFloat = 0
        ink.getWhite(&white, alpha: &alpha)
        let under = parts(ground)
        func over(_ part: CGFloat) -> CGFloat { white * alpha + part * (1 - alpha) }
        let letters = luminance(over(under.red), over(under.green), over(under.blue))
        let base = luminance(under.red, under.green, under.blue)
        return (max(letters, base) + 0.05) / (min(letters, base) + 0.05)
    }

    private func assertGround(of cover: UIView, is wanted: UIColor, _ message: String,
                              file: StaticString = #filePath, line: UInt = #line) {
        let shown = parts(cover.backgroundColor), want = parts(wanted)
        XCTAssertEqual(shown.red, want.red, accuracy: 0.04, "red: \(message)", file: file, line: line)
        XCTAssertEqual(shown.green, want.green, accuracy: 0.04, "green: \(message)", file: file, line: line)
        XCTAssertEqual(shown.blue, want.blue, accuracy: 0.04, "blue: \(message)", file: file, line: line)
    }

    // MARK: - Waiting

    /// A wait by the clock.
    private func pause(_ seconds: Double) async {
        await withCheckedContinuation { (waited: CheckedContinuation<Void, Never>) in
            DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { waited.resume() }
        }
    }

    private func eventually(within seconds: Double = 5, _ arrived: () -> Bool) async {
        let end = Date().addingTimeInterval(seconds)
        while !arrived(), Date() < end { await pause(0.02) }
    }

    // MARK: - Which titles, and what a cover says

    func test_aFilmAndAShow_haveACover_andNoOtherKindHasOne() throws {
        let backdrop = try backdropAddress()

        XCTAssertEqual(RemediaTypeCover.words(for: title("The Lantern", .movie, year: 1998, backdrop: backdrop)),
                       RemediaTypeCover.Words(title: "The Lantern", year: "1998", backdrop: backdrop))
        XCTAssertEqual(RemediaTypeCover.words(for: title("Harbor Lights", .show, year: 2011)),
                       RemediaTypeCover.Words(title: "Harbor Lights", year: "2011", backdrop: nil))
        for kind in [MediaKind.season, .episode, .collection, .playlist, .person, .unknown] {
            XCTAssertNil(RemediaTypeCover.words(for: title("A Name", kind, year: 2001)), "\(kind) keeps the failure card")
        }
    }

    func test_aCoverSaysNoYear_whereThereIsNone_andATitleWithNoNameHasNoCover() {
        XCTAssertEqual(RemediaTypeCover.words(for: title("The Lantern"))?.title, "The Lantern")
        XCTAssertNil(RemediaTypeCover.words(for: title("The Lantern"))?.year, "no year, none said")
        XCTAssertNil(RemediaTypeCover.words(for: title("The Lantern", year: 0))?.year, "a year of 0 is no year")
        XCTAssertEqual(RemediaTypeCover.words(for: title("  Up \n", year: 2009))?.title, "Up")
        XCTAssertNil(RemediaTypeCover.words(for: title("   ", year: 2009)), "a title with no name has nothing to set in type")
    }

    // MARK: - The ground

    func test_theGround_keepsItsBackdropsHue_andIsMuted() {
        let warm = parts(RemediaTypeCover.ground(red: 0.9, green: 0.55, blue: 0.1))
        XCTAssertGreaterThan(warm.red, warm.blue, "a warm backdrop gives a warm ground")
        let cold = parts(RemediaTypeCover.ground(red: 0.1, green: 0.3, blue: 0.9))
        XCTAssertGreaterThan(cold.blue, cold.red, "a blue backdrop a blue one")

        XCTAssertLessThanOrEqual(hsb(RemediaTypeCover.ground(red: 1, green: 0, blue: 0)).saturation,
                                 RemediaTypeCover.saturationCap + 0.001, "a vivid backdrop is muted")
        let band = RemediaTypeCover.brightness
        for grey in [CGFloat(0), 0.1, 0.5, 1] {
            let brightness = hsb(RemediaTypeCover.ground(red: grey, green: grey, blue: grey)).brightness
            XCTAssertGreaterThanOrEqual(brightness, band.lowerBound - 0.001, "a dark backdrop's ground still stands off the page")
            XCTAssertLessThanOrEqual(brightness, band.upperBound + 0.001, "a pale backdrop's ground is no pale one")
        }
        XCTAssertLessThan(band.lowerBound, band.upperBound)
        XCTAssertGreaterThan(band.lowerBound, 0.12, "lighter than the tile's loading card, which is 0.12 white")
    }

    /// A cover stays readable from the couch: white letters stand 4.5 to 1 above any ground a
    /// backdrop can give, and above the neutral one; and so do the year's, which are a step back.
    func test_whiteLetters_standOnEveryGround_andSoDoTheYears() {
        let steps: [CGFloat] = [0, 0.25, 0.5, 0.75, 1]
        var grounds = [RemediaTypeCover.neutral]
        for red in steps { for green in steps { for blue in steps {
            grounds.append(RemediaTypeCover.ground(red: red, green: green, blue: blue))
        } } }
        XCTAssertEqual(grounds.count, 126)

        let titles = grounds.map { contrast(of: .white, on: $0) }.min() ?? 0
        let years = grounds.map { contrast(of: RemediaTypeCover.yearInk, on: $0) }.min() ?? 0

        XCTAssertGreaterThanOrEqual(titles, 4.5, "the title's letters, on the ground they stand least on")
        XCTAssertGreaterThanOrEqual(years, 4.5, "the year's letters, on the ground they stand least on")
    }

    func test_aPicturesGround_isItsAverageColour_muted() throws {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let size = CGSize(width: 320, height: 180)
        let halves = UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor.black.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            UIColor.white.setFill()
            context.fill(CGRect(x: 0, y: 0, width: size.width / 2, height: size.height))
        }
        let average = try XCTUnwrap(RemediaPosterGlow.average(of: halves), "a picture's average colour could not be read")
        XCTAssertEqual(average.red, 0.5, accuracy: 0.06, "half black and half white is grey")
        XCTAssertEqual(average.green, 0.5, accuracy: 0.06)
        XCTAssertEqual(average.blue, 0.5, accuracy: 0.06)

        let wide = UIGraphicsImageRenderer(size: size, format: format).image { context in
            self.orange.setFill()
            context.fill(CGRect(origin: .zero, size: size))
        }
        let ground = parts(try XCTUnwrap(RemediaTypeCover.ground(of: wide), "an orange backdrop gave no ground"))
        let wanted = parts(orangeGround)
        XCTAssertEqual(ground.red, wanted.red, accuracy: 0.04)
        XCTAssertEqual(ground.green, wanted.green, accuracy: 0.04)
        XCTAssertEqual(ground.blue, wanted.blue, accuracy: 0.04)
        XCTAssertGreaterThan(ground.red, ground.blue, "premise: the wanted ground is an orange one")
    }

    // MARK: - The tile

    func test_aFilmWithNoPoster_wearsItsTitleAndItsYear_whereTheFailureCardStood() throws {
        let cell = tile()

        cell.configure(item: title("The Lantern", year: 1998))

        let cover = try typeCover(of: cell)
        XCTAssertEqual(cover.titleShown, "The Lantern")
        XCTAssertEqual(cover.yearShown, "1998")
        XCTAssertEqual(cell.failureTitleShown, "The Lantern", "the tile still says what it shows in a poster's place")
        let saying = views(UILabel.self, in: cell).filter { $0.text == "The Lantern" && shows($0, in: cell) }
        XCTAssertEqual(saying.count, 1, "the title is set once: the failure card's small title does not show with it")
        XCTAssertEqual(saying.first?.isDescendant(of: cover), true)
        XCTAssertEqual(glyphs(beside: cover).count, 0, "nor the failure card's glyph")
        XCTAssertFalse(cell.previewArtworkLoaded, "a cover set in type is no artwork: the tile still says it has none")
    }

    func test_aShowWithNoPoster_wearsACover_andAnEpisodeKeepsTheFailureCard() throws {
        let cell = tile()

        cell.configure(item: title("Harbor Lights", .show, year: 2011))
        let cover = try typeCover(of: cell)
        XCTAssertEqual(cover.titleShown, "Harbor Lights")
        XCTAssertEqual(cover.yearShown, "2011")

        cell.configure(item: title("Pilot", .episode))
        XCTAssertNil(cover.titleShown, "an episode's tile has no cover set in type")
        XCTAssertTrue(cover.isHidden)
        XCTAssertEqual(cell.failureTitleShown, "Pilot", "it keeps the failure card, which names it")
        XCTAssertEqual(glyphs(beside: cover).count, 1, "with the card's glyph")
    }

    func test_aTitleWithNoYear_wearsItsNameAlone() throws {
        let cell = tile()

        cell.configure(item: title("The Lantern"))

        let cover = try typeCover(of: cell)
        XCTAssertEqual(cover.titleShown, "The Lantern")
        XCTAssertNil(cover.yearShown)
        let lines = views(UILabel.self, in: cover).filter { !$0.isHidden }
        XCTAssertEqual(lines.map(\.text), ["The Lantern"], "no line is kept for a year there is none of")
    }

    /// Most tiles never wear a cover: its letters are made the first time one is put up, and not with the
    /// tile. A stored label is not in the cover's views until then either, so the cover's own stored
    /// properties are read too.
    func test_aCoversLetters_areMadeWhenACoverIsFirstPutUp_andNotWithTheTile() throws {
        let cell = tile()
        let cover = try typeCover(of: cell)
        let poster = try address("poster")   // nobody has it: it is asked for, for some two seconds
        cell.configure(item: title("The Lantern", year: 1998, poster: poster))   // its poster is on its way: no cover

        XCTAssertNil(cover.titleShown, "premise: a title whose poster is on its way wears no cover")
        XCTAssertTrue(views(UILabel.self, in: cover).isEmpty, "a tile that has worn no cover has a cover's letters laid out")
        XCTAssertFalse(Mirror(reflecting: cover).children.contains { $0.value is UILabel },
                       "a tile that has worn no cover keeps a cover's letters all the same")

        cell.configure(item: title("Harbor Lights", .show, year: 2011))   // no poster: its cover goes up
        XCTAssertEqual(cover.titleShown, "Harbor Lights")
        XCTAssertEqual(views(UILabel.self, in: cover).count, 2, "the title's letters and the year's")
    }

    func test_aPosterWhoseRequestFails_leavesTheCover() async throws {
        let cell = tile()
        let poster = try address("poster")   // nobody has it

        cell.configure(item: title("The Lantern", year: 1998, poster: poster))

        let cover = try typeCover(of: cell)
        XCTAssertNil(cover.titleShown, "while the poster is first asked for, the tile is its loading card")
        await eventually(within: 15) { cover.titleShown != nil }
        XCTAssertEqual(cover.titleShown, "The Lantern", "a poster whose request failed leaves the cover set in type")
        XCTAssertEqual(cover.yearShown, "1998")
        XCTAssertFalse(cell.previewArtworkLoaded)
    }

    /// The light under a focused poster is a real cover's: a cover set in type casts none.
    func test_aCoverSetInType_castsNoLightOnTheShelf() async throws {
        let cell = tile()
        cell.configure(item: title("The Lantern", year: 1998))
        XCTAssertEqual(try typeCover(of: cell).titleShown, "The Lantern")

        cell.remediaFocusChanged(true)
        await pause(RemediaMotion.quick + RemediaMotion.settle + 0.25)

        XCTAssertFalse(cell.remediaGlowShows)
    }

    // MARK: - Where it lies, and a long title

    func test_theCover_fillsThePostersRectangle_underEverythingElseTheTileShows() async throws {
        let window = try await shownWindow()
        let cell = tile()
        try show(cell, in: window)
        cell.configure(item: title("The Lantern", year: 1998))
        cell.layoutIfNeeded()
        await pause(0.1)
        cell.layoutIfNeeded()

        let cover = try typeCover(of: cell)
        let art = try XCTUnwrap(views(TVPosterView.self, in: cell).first).imageView
        let coverBox = cover.convert(cover.bounds, to: cell), artBox = art.convert(art.bounds, to: cell)
        XCTAssertGreaterThan(artBox.width, 200, "premise: the poster's picture is laid out")
        XCTAssertGreaterThan(artBox.height, 300, "premise: the poster's picture is laid out")
        XCTAssertEqual(coverBox.minX, artBox.minX, accuracy: 0.5, "the same rectangle as the poster's picture")
        XCTAssertEqual(coverBox.minY, artBox.minY, accuracy: 0.5)
        XCTAssertEqual(coverBox.width, artBox.width, accuracy: 0.5)
        XCTAssertEqual(coverBox.height, artBox.height, accuracy: 0.5)
        // Over the glass card alone: the spinner, the progress line and the badges are all drawn over it.
        let siblings = try XCTUnwrap(cover.superview).subviews
        XCTAssertEqual(siblings.firstIndex(of: cover), 1, "right over the tile's glass card, and under all else it shows")
        XCTAssertFalse(cover.isUserInteractionEnabled)
        XCTAssertFalse(cover.isAccessibilityElement)
        XCTAssertTrue(cover.accessibilityElementsHidden, "the tile's own label says the title")
    }

    /// A long title wraps and is cut cleanly, and nothing overflows.
    func test_aLongTitle_wrapsAndIsCut_insideTheCover_withItsYearUnderIt() async throws {
        let long = "The Remarkably Long and Winding Tale of a Lighthouse Keeper Who Counted Every Wave That Reached the "
            + "Northern Shore and Wrote Each One Down in a Ledger Nobody Would Ever Read"
        let window = try await shownWindow()
        let cell = tile()
        try show(cell, in: window)
        cell.configure(item: title(long, year: 1975))
        cell.layoutIfNeeded()
        await pause(0.1)
        cell.layoutIfNeeded()

        let cover = try typeCover(of: cell)
        let name = try XCTUnwrap(views(UILabel.self, in: cover).first { $0.text == long }, "the title's letters")
        let year = try XCTUnwrap(views(UILabel.self, in: cover).first { $0.text == "1975" }, "the year's letters")
        let nameBox = name.convert(name.bounds, to: cover), yearBox = year.convert(year.bounds, to: cover)
        XCTAssertGreaterThan(cover.bounds.width, 200, "premise: the cover is laid out")
        XCTAssertGreaterThanOrEqual(name.font.pointSize, 30, "large type")
        XCTAssertGreaterThan(name.font.pointSize, year.font.pointSize, "the year is the smaller line")

        XCTAssertGreaterThan(nameBox.height, name.font.lineHeight * 1.5, "a long title wraps")
        XCTAssertGreaterThan(name.numberOfLines, 1)
        XCTAssertLessThanOrEqual(nameBox.height, CGFloat(name.numberOfLines) * name.font.lineHeight + 1,
                                 "and takes no more lines than it is given")
        XCTAssertEqual(name.lineBreakMode, .byTruncatingTail, "what does not fit is cut at its end")
        let whole = (long as NSString).boundingRect(with: CGSize(width: nameBox.width, height: .greatestFiniteMagnitude),
                                                     options: [.usesLineFragmentOrigin], attributes: [.font: name.font as Any],
                                                     context: nil).height
        XCTAssertGreaterThan(whole, nameBox.height + 1, "premise: this title is longer than a cover has room for")

        let room = cover.bounds.insetBy(dx: 10, dy: 10)
        XCTAssertTrue(room.contains(nameBox), "the title's letters \(nameBox) stay inside the cover \(cover.bounds)")
        XCTAssertTrue(room.contains(yearBox), "the year's letters \(yearBox) stay inside the cover \(cover.bounds)")
        XCTAssertGreaterThanOrEqual(yearBox.minY, nameBox.maxY, "the year is under the title")
        XCTAssertTrue(cover.clipsToBounds, "and nothing could be drawn past the cover's edge")
    }

    // MARK: - A title of one long word

    /// The line a poster tile's cover has for its letters, as a tile is laid out in a test run: the poster
    /// view rests its picture 259 points wide there, a point short of the grid's 260, and the letters
    /// stand in from both sides. The tile's own test, below, holds it as its premise.
    private let coverLine: CGFloat = 227

    /// How wide `word` is set in the title's own font at `size`, in whole points.
    private func width(of word: String, at size: CGFloat) -> CGFloat {
        (word as NSString).size(withAttributes: [.font: RemediaTypeCover.titleFont(size)]).width.rounded(.up)
    }

    /// A cover has to stay readable: a title of one long word was broken wherever its line ended
    /// ("Counterclockw" over "ise"). The title's type shrinks just as far as its longest word needs.
    func test_aTitlesType_isFullWhereEveryWordFits_andShrinksJustAsFarAsItsLongestWordNeeds() {
        let line = coverLine
        XCTAssertEqual(RemediaTypeCover.titleSize(of: "The Lantern", onALineOf: line), 32)
        XCTAssertEqual(RemediaTypeCover.titleSize(of: "The Long Way Round the Lake and Back Again by Morning", onALineOf: line), 32,
                       "a long title of short words wraps between its words: its type stays")

        let word = "Counterclockwise"
        XCTAssertGreaterThan(width(of: word, at: 32), line, "premise: at the full size this word is wider than a cover's line")
        let size = RemediaTypeCover.titleSize(of: word, onALineOf: line)
        let widths = stride(from: CGFloat(32), through: 24, by: -1).map { "\(Int($0)) pt: \(Int(width(of: word, at: $0)))" }
        XCTAssertLessThan(size, 32, "a word wider than its line keeps the full size: on a line of \(line) it is as wide as \(widths)")
        XCTAssertGreaterThanOrEqual(size, 24)
        XCTAssertEqual(size, size.rounded(), "a whole size")
        XCTAssertLessThanOrEqual(width(of: word, at: size), line, "at its size the word fits its line: it is set on one")
        XCTAssertGreaterThan(width(of: word, at: size + 1), line, "and it is set no smaller than it has to be")
        XCTAssertEqual(RemediaTypeCover.titleSize(of: "The \(word) Year", onALineOf: line), size,
                       "the longest word decides, wherever it stands")
    }

    /// The type is never under 24 pt: a word that would need less keeps the smallest size, and is broken as before.
    func test_aWordThatWouldNeedLessThanTheSmallestType_keepsTheSmallest() {
        let word = "Counterrevolutionaries"
        XCTAssertGreaterThan(width(of: word, at: 24), coverLine, "premise: even at the smallest size this word is wider than a cover's line")
        XCTAssertEqual(RemediaTypeCover.titleSize(of: word, onALineOf: coverLine), 24)
        XCTAssertEqual(RemediaTypeCover.titleSize(of: "Counterclockwise", onALineOf: 60), 24, "nor on a line far too narrow for it")
    }

    /// The edge of the rule, on a label: a word exactly as wide as its line, in whole points, is not set
    /// smaller, and the label still sets it on one line. On a cover 260 points wide, a point wider than a
    /// test run's, "Counterclockwise" at 27 points is that case.
    func test_aWordExactlyAsWideAsItsLine_keepsItsSize_andStandsOnOneLine() throws {
        let word = "Counterclockwise"
        let line = width(of: word, at: 28)
        XCTAssertEqual(RemediaTypeCover.titleSize(of: word, onALineOf: line), 28)
        XCTAssertEqual(RemediaTypeCover.titleSize(of: word, onALineOf: line - 1), 27, "a point less of line, and it is a size smaller")

        let cover = RemediaTypeCover.View(frame: CGRect(x: 0, y: 0, width: line + 2 * RemediaTypeCover.side, height: 390))
        cover.words = RemediaTypeCover.Words(title: word, year: nil, backdrop: nil)
        cover.show()
        cover.layoutIfNeeded()

        let name = try XCTUnwrap(views(UILabel.self, in: cover).first { $0.text == word }, "the title's letters")
        XCTAssertEqual(name.bounds.width, line, accuracy: 0.01, "premise: the letters' line is as wide as the word")
        XCTAssertEqual(name.font.pointSize, 28)
        XCTAssertLessThan(name.bounds.height, name.font.lineHeight * 1.5, "a word exactly as wide as its line is broken all the same")
    }

    /// On a real tile: the label wears the size its own line asks for, the word stands on one line, and
    /// the tile's next title is at the full size again.
    func test_aTileWhoseTitleIsOneLongWord_setsItSmaller_onOneLine_andItsNextTitleAtTheFullSizeAgain() async throws {
        let window = try await shownWindow()
        let cell = tile()
        try show(cell, in: window)
        cell.configure(item: title("Counterclockwise", year: 2004))
        cell.layoutIfNeeded()
        await pause(0.1)
        cell.layoutIfNeeded()

        let cover = try typeCover(of: cell)
        let name = try XCTUnwrap(views(UILabel.self, in: cover).first { $0.text == "Counterclockwise" }, "the title's letters")
        let year = try XCTUnwrap(views(UILabel.self, in: cover).first { $0.text == "2004" }, "the year's letters")
        XCTAssertEqual(name.bounds.width, coverLine, accuracy: 0.5,
                       "premise: the line a poster tile's cover has for its letters; the cover is \(cover.bounds)")
        let size = RemediaTypeCover.titleSize(of: "Counterclockwise", onALineOf: name.bounds.width)
        XCTAssertLessThan(size, 32, "premise: on a cover's line this word asks for smaller type")
        XCTAssertEqual(name.font.pointSize, size, "the label wears the size its line asks for")
        XCTAssertLessThan(name.bounds.height, name.font.lineHeight * 1.5, "and the word stands on one line: no part of it is under the rest")
        XCTAssertEqual(year.font.pointSize, 24, "the year's size stays")

        cell.prepareForReuse()
        cell.configure(item: title("Harbor Lights", .show))   // a tile handed on: every word of this title fits
        cell.layoutIfNeeded()
        XCTAssertEqual(cover.titleShown, "Harbor Lights")
        XCTAssertEqual(name.font.pointSize, 32, "a tile handed on keeps the smaller type of the title before")

        cell.configure(item: title("Counterclockwise", year: 2004))   // and the long word again, in place
        cell.layoutIfNeeded()
        XCTAssertEqual(name.font.pointSize, size, "given the long word again, the tile sets it smaller again")
    }

    // MARK: - A tile handed on

    /// Scrolled quickly past mixed artwork, a reused tile shows its own title and colour.
    func test_aTileHandedOn_wearsItsNextTitlesCover_atOnce_inThatTitlesColour() async throws {
        let backdrop = try backdropAddress()
        try keep(orange, for: small(backdrop))
        await intoMemory(small(backdrop))   // the image cache holds the small copy, as after an earlier visit
        let first = title("The Lantern", year: 1998, backdrop: backdrop), second = title("Harbor Lights", .show)
        let cell = tile()

        cell.configure(item: first)
        let cover = try typeCover(of: cell)
        XCTAssertEqual(cover.titleShown, "The Lantern")
        assertGround(of: cover, is: orangeGround, "the first title's colour, in the pass that put its cover up")

        cell.prepareForReuse()
        XCTAssertNil(cover.titleShown, "a tile handed on wears no cover of the title before")
        cell.configure(item: second)
        XCTAssertEqual(cover.titleShown, "Harbor Lights")
        XCTAssertNil(cover.yearShown, "nor its year")
        assertGround(of: cover, is: RemediaTypeCover.neutral, "nor its colour: the next title has no backdrop")

        cell.configure(item: first)   // and the first again in place, with no prepareForReuse between
        XCTAssertEqual(cover.titleShown, "The Lantern")
        XCTAssertEqual(cover.yearShown, "1998")
        assertGround(of: cover, is: orangeGround, "its own colour again, in the same pass")
    }

    func test_aTileGivenATitleWhosePosterIsOnItsWay_dropsTheCoverOfTheTitleBefore() throws {
        let cell = tile()
        cell.configure(item: title("The Lantern", year: 1998))
        let cover = try typeCover(of: cell)
        XCTAssertEqual(cover.titleShown, "The Lantern")

        let poster = try address("poster")   // nobody has it: it is asked for, for some two seconds
        cell.configure(item: title("Harbor Lights", .show, poster: poster))   // the next title, in place

        XCTAssertNil(cover.titleShown, "the cover of the title before stands over the next title's loading card")
        XCTAssertNil(cell.failureTitleShown)
    }

    func test_aSlotWhosePageHasNotLoaded_wearsNoCover() throws {
        let cell = tile()
        cell.configure(item: title("The Lantern", year: 1998))
        let cover = try typeCover(of: cell)
        XCTAssertEqual(cover.titleShown, "The Lantern")

        cell.configurePlaceholder()

        XCTAssertNil(cover.titleShown, "a blank slot of a library's list still wears the cover of the title it showed")
    }

    // MARK: - The colour

    func test_theGround_isTakenAtOnce_fromABackdropAnotherScreenHasInMemory() async throws {
        let backdrop = try backdropAddress()
        // The copy a card asks for, which is the image cache's own size for a tile: on disk, then in memory.
        let cards = ArtworkSizing.fitted(backdrop, maxPixel: Int(ImageQuality.thumb.maxPixelSize))
        XCTAssertNotEqual(cards, small(backdrop), "premise: a card's copy is not the small one a cover asks for")
        try keep(blue, for: cards, size: CGSize(width: 320, height: 180))
        // The small copy is on disk too, in another colour: asked for, it would be loaded, and seen below.
        try keep(orange, for: small(backdrop))
        await intoMemory(backdrop)   // as a card that shows the backdrop leaves it
        XCTAssertNotNil(ImageCacheManager.shared.cachedImage(for: backdrop), "premise: the backdrop is in memory")
        XCTAssertNil(ImageCacheManager.shared.cachedImage(for: small(backdrop)), "premise: its small copy is not")
        let cell = tile()

        cell.configure(item: title("The Lantern", backdrop: backdrop))

        let cover = try typeCover(of: cell)
        assertGround(of: cover, is: blueGround, "the backdrop is in memory: the cover has its colour at once, in no window")

        let window = try await shownWindow()
        try show(cell, in: window)   // on screen, where a cover that has no colour asks for the small copy,
        await pause(0.5)             // which a load would have read from disk long before this

        XCTAssertNil(ImageCacheManager.shared.cachedImage(for: small(backdrop)),
                     "a cover that had its colour from memory asked for the small copy all the same")
        assertGround(of: cover, is: blueGround, "and it keeps the colour it took")
    }

    /// A picture is averaged on the main thread, so the ground it gives is kept with its backdrop's address:
    /// a tile given the same title again reads no picture again. Here the image cache comes to hold a second
    /// copy of the backdrop, in another colour, which a cover that read a picture again would take.
    func test_theGround_isReadFromAPictureOnce_forABackdrop_andAgainForAnother() async throws {
        let backdrop = try backdropAddress(), other = try backdropAddress()
        let cards = ArtworkSizing.fitted(backdrop, maxPixel: Int(ImageQuality.thumb.maxPixelSize))
        try keep(blue, for: cards, size: CGSize(width: 320, height: 180))
        try keep(orange, for: small(backdrop))
        try keep(orange, for: small(other))
        await intoMemory(backdrop)       // a card's copy of the first backdrop, blue
        await intoMemory(small(other))   // the small copy of the other, orange
        let lantern = title("The Lantern", backdrop: backdrop)
        let cell = tile()

        cell.configure(item: lantern)
        let cover = try typeCover(of: cell)
        assertGround(of: cover, is: blueGround, "premise: the ground is read from the copy in memory")

        await intoMemory(small(backdrop))   // now the image cache holds the copy a cover reads first, orange
        XCTAssertNotNil(ImageCacheManager.shared.cachedImage(for: small(backdrop)), "premise: the small copy is in memory")
        cell.prepareForReuse()
        cell.configure(item: lantern)       // the tile comes back with the same title
        XCTAssertEqual(cover.titleShown, "The Lantern")
        assertGround(of: cover, is: blueGround, "a picture was read again for a backdrop whose ground the cover had")

        cell.configure(item: title("Harbor Lights", .show, backdrop: other))   // another backdrop: another ground
        XCTAssertEqual(cover.titleShown, "Harbor Lights")
        assertGround(of: cover, is: orangeGround, "another backdrop's cover wears the ground kept for the one before")
    }

    func test_aCoverOnScreen_asksForASmallCopyOfItsBackdrop_andOneInNoWindowAsksForNothing() async throws {
        let backdrop = try backdropAddress()
        XCTAssertNotEqual(small(backdrop), backdrop, "premise: a small copy of this backdrop can be asked for")
        try keep(orange, for: small(backdrop))   // on disk, as the server's answer would leave it
        // The larger copies are on disk too, a tile's and the whole backdrop: asked for, either would be
        // loaded, and seen below.
        let larger = ArtworkSizing.fitted(backdrop, maxPixel: Int(ImageQuality.thumb.maxPixelSize))
        XCTAssertNotEqual(larger, small(backdrop), "premise: a tile's copy is not the small one a cover asks for")
        try keep(blue, for: larger, size: CGSize(width: 320, height: 180))
        try keep(blue, for: backdrop, size: CGSize(width: 640, height: 360))
        let cell = tile()

        cell.configure(item: title("The Lantern", backdrop: backdrop))
        let cover = try typeCover(of: cell)
        XCTAssertEqual(cover.titleShown, "The Lantern")
        await pause(0.5)   // a load would have read the small copy from disk long before this
        XCTAssertNil(ImageCacheManager.shared.cachedImage(for: small(backdrop)), "a tile in no window asked for its backdrop")
        assertGround(of: cover, is: RemediaTypeCover.neutral, "it is neutral until it has a colour")

        let window = try await shownWindow()
        try show(cell, in: window)   // the tile comes on screen
        await eventually { self.parts(cover.backgroundColor).red > 0.25 }

        assertGround(of: cover, is: orangeGround, "the small copy's colour, muted")
        XCTAssertNotNil(ImageCacheManager.shared.cachedImage(for: small(backdrop)), "the small copy was asked for")
        await pause(0.5)   // a load of a larger copy would have read it from disk long before this
        XCTAssertNil(ImageCacheManager.shared.cachedImage(for: backdrop), "a tile's copy of the backdrop was loaded for a cover's colour")
        XCTAssertNil(ImageCacheManager.shared.cachedImage(for: backdrop, quality: .full),
                     "the whole backdrop was loaded for a cover's colour")
        assertGround(of: cover, is: orangeGround, "and the ground is still the small copy's")
    }

    func test_aBackdropTheServerCannotSize_isNotFetchedForItsColour() async throws {
        let backdrop = try address("backdrop")
        XCTAssertEqual(small(backdrop), backdrop, "premise: no small copy of this backdrop can be asked for")
        try keep(blue, for: backdrop, size: CGSize(width: 320, height: 180))   // on disk: a load of it would find it
        let window = try await shownWindow()
        let cell = tile()
        try show(cell, in: window)

        cell.configure(item: title("The Lantern", backdrop: backdrop))
        let cover = try typeCover(of: cell)
        XCTAssertEqual(cover.titleShown, "The Lantern")
        await pause(0.5)   // a load would have read it from disk long before this

        XCTAssertNil(ImageCacheManager.shared.cachedImage(for: backdrop), "a whole backdrop was loaded for a cover's colour")
        XCTAssertNil(ImageCacheManager.shared.cachedImage(for: backdrop, quality: .full), "a whole backdrop was loaded, at its full size")
        assertGround(of: cover, is: RemediaTypeCover.neutral, "the cover stays neutral")
    }

    func test_aColourThatLandsLate_isNotPutOnTheNextTitlesCover() async throws {
        let backdrop = try backdropAddress()
        try keep(orange, for: small(backdrop))
        let window = try await shownWindow()
        let cell = tile()
        try show(cell, in: window)

        cell.configure(item: title("The Lantern", backdrop: backdrop))   // its small copy is asked for,
        cell.prepareForReuse()                                           // and the tile is handed on before it has come
        cell.configure(item: title("Harbor Lights", .show))
        let cover = try typeCover(of: cell)
        await pause(0.6)   // the copy would have been read from disk long before this, had nobody stopped it

        XCTAssertEqual(cover.titleShown, "Harbor Lights")
        assertGround(of: cover, is: RemediaTypeCover.neutral, "the colour of the title before landed on this title's cover")
    }

    // MARK: - The poster comes after all

    func test_aCoverStaysAsItIs_whileItsTitlesPosterIsAskedFor() async throws {
        let cell = tile()
        cell.configure(item: title("The Lantern", year: 1998))
        let cover = try typeCover(of: cell)
        XCTAssertEqual(cover.titleShown, "The Lantern")
        let spinner = try XCTUnwrap(views(UIActivityIndicatorView.self, in: cell).first, "the loading card's spinner")

        // The same title again, as a page drawn again gives it, now with a poster to ask for. Nobody has it.
        let poster = try address("poster")
        cell.configure(item: title("The Lantern", year: 1998, poster: poster))
        let request = try keptLoad(of: cell)

        XCTAssertEqual(cover.titleShown, "The Lantern", "the cover gave way to the loading card while its poster was asked for")
        await pause(0.5)   // the loading card's spinner comes 0.15 s into a load
        XCTAssertEqual(cover.titleShown, "The Lantern")
        XCTAssertFalse(spinner.isAnimating, "the loading card's spinner turns over the cover")
        await request.value   // the request has failed
        XCTAssertEqual(cover.titleShown, "The Lantern", "and it is still the tile's cover once the request has failed")
        XCTAssertEqual(cover.yearShown, "1998")
    }

    func test_aPosterThatComesLater_takesTheCoversPlace() async throws {
        let poster = try address("poster")
        let cell = tile()
        cell.configure(item: title("The Lantern", year: 1998))
        let cover = try typeCover(of: cell)
        XCTAssertEqual(cover.titleShown, "The Lantern")

        try keep(orange, for: poster, size: CGSize(width: 260, height: 390))   // the server has a poster for it now
        cell.configure(item: title("The Lantern", year: 1998, poster: poster))
        XCTAssertEqual(cover.titleShown, "The Lantern", "the cover stays until the poster is there")
        await eventually { cell.previewArtworkLoaded }

        XCTAssertTrue(cell.previewArtworkLoaded, "the poster was not loaded from where the test kept it")
        XCTAssertNil(cover.titleShown, "the cover is still up, over the poster")
        XCTAssertNil(cell.failureTitleShown)
    }

    /// A real poster that arrives later dissolves into the same rectangle, and nothing of the tile or the
    /// grid moves. The poster is in memory here, so it is painted in the pass that gives it: what is read
    /// right after is read in that pass, with the dissolve under way whatever the clock.
    func test_thePosterDissolvesIn_overTheCover_andNothingOfTheTileMoves() async throws {
        let wasReduced = RemediaMotion.isReduced
        addTeardownBlock { @MainActor in RemediaMotion.isReduced = wasReduced }
        RemediaMotion.isReduced = { false }
        let poster = try address("poster")
        try keep(orange, for: poster, size: CGSize(width: 260, height: 390))
        let window = try await shownWindow()
        let cell = tile()
        try show(cell, in: window)
        // A dissolve shows among its view's animations: or what follows would say nothing.
        let probe = UIView(frame: CGRect(x: 0, y: 0, width: 10, height: 10))
        window.rootViewController?.view.addSubview(probe)
        RemediaMotion.swap(in: probe) { probe.backgroundColor = .red }
        XCTAssertTrue(dissolving(probe), "premise: a dissolve shows among the animations of the view it is in")
        probe.removeFromSuperview()

        cell.configure(item: title("The Lantern", year: 1998))
        cell.layoutIfNeeded()
        await pause(0.1)
        cell.layoutIfNeeded()
        let cover = try typeCover(of: cell)
        XCTAssertEqual(cover.titleShown, "The Lantern")
        let overlay = try XCTUnwrap(cover.superview)
        let art = try XCTUnwrap(views(TVPosterView.self, in: cell).first)
        XCTAssertFalse(dissolving(overlay), "premise: the cover was put up with no dissolve")
        let before = [art.frame, overlay.frame, cover.frame, cell.frame]
        await intoMemory(poster)   // the poster has been fetched: it is in memory

        cell.configure(item: title("The Lantern", year: 1998, poster: poster))

        XCTAssertTrue(cell.previewArtworkLoaded, "premise: a poster in memory is painted in the pass that gives it")
        XCTAssertNil(cover.titleShown, "the cover has given way")
        XCTAssertTrue(dissolving(overlay), "the cover dissolves away over the poster: nothing dissolves where it lay")
        cell.layoutIfNeeded()
        XCTAssertEqual([art.frame, overlay.frame, cover.frame, cell.frame], before, "the poster, the tile and what lies on it are where they were")
    }

    /// With Reduce Motion the poster is swapped in directly, with no dissolve.
    func test_withReduceMotion_thePosterIsSimplyThere() async throws {
        let wasReduced = RemediaMotion.isReduced
        addTeardownBlock { @MainActor in RemediaMotion.isReduced = wasReduced }
        RemediaMotion.isReduced = { true }
        let poster = try address("poster")
        try keep(orange, for: poster, size: CGSize(width: 260, height: 390))
        let window = try await shownWindow()
        let cell = tile()
        try show(cell, in: window)
        cell.configure(item: title("The Lantern", year: 1998))
        let cover = try typeCover(of: cell)
        XCTAssertEqual(cover.titleShown, "The Lantern")
        let overlay = try XCTUnwrap(cover.superview)
        await intoMemory(poster)

        cell.configure(item: title("The Lantern", year: 1998, poster: poster))

        XCTAssertTrue(cell.previewArtworkLoaded, "premise: a poster in memory is painted in the pass that gives it")
        XCTAssertNil(cover.titleShown, "the cover has given way")
        XCTAssertFalse(dissolving(overlay), "with no motion")
    }

    /// A tile given another title in the middle of that dissolve shows nothing of the cover before: the
    /// dissolve's picture of it would fade over the next title for the rest of its time. The next title
    /// is given in place, as a library's list gives a slot its next one. A tile handed on is no test of
    /// the cover: a dissolve the cover never began was gone too once the tile was prepared for reuse
    /// (seen on the bench), and by reading nothing in the tile's own reset takes one off, so UIKit does.
    func test_aTileGivenAnotherTitleInMidDissolve_keepsNothingOfTheCoverBefore() async throws {
        let wasReduced = RemediaMotion.isReduced
        addTeardownBlock { @MainActor in RemediaMotion.isReduced = wasReduced }
        RemediaMotion.isReduced = { false }
        let poster = try address("poster")
        try keep(orange, for: poster, size: CGSize(width: 260, height: 390))
        let window = try await shownWindow()
        let cell = tile()
        try show(cell, in: window)
        cell.configure(item: title("The Lantern", year: 1998))
        let cover = try typeCover(of: cell)
        let overlay = try XCTUnwrap(cover.superview)
        await intoMemory(poster)
        cell.configure(item: title("The Lantern", year: 1998, poster: poster))
        XCTAssertTrue(dissolving(overlay), "premise: the cover is dissolving away over its poster")

        cell.configure(item: title("Harbor Lights", .show))   // the next title, in place

        XCTAssertFalse(dissolving(overlay), "the dissolve of the cover before goes on over the next title")
        XCTAssertEqual(cover.titleShown, "Harbor Lights")
    }

    /// The tile's other views lie in the view a cover lies in, and a change of theirs may dissolve there. A
    /// tile given another title stops the dissolve its own cover began, and no other. The dissolve here is
    /// begun by the test, as another change to the tile would begin one, and what follows is read in the
    /// same pass: it is under way whatever the clock.
    func test_aTileGivenAnotherTitle_stopsNoDissolveItsCoverNeverBegan() async throws {
        let wasReduced = RemediaMotion.isReduced
        addTeardownBlock { @MainActor in RemediaMotion.isReduced = wasReduced }
        RemediaMotion.isReduced = { false }
        let window = try await shownWindow()
        let cell = tile()
        try show(cell, in: window)
        cell.configure(item: title("The Lantern", year: 1998))
        let cover = try typeCover(of: cell)
        XCTAssertEqual(cover.titleShown, "The Lantern")
        let overlay = try XCTUnwrap(cover.superview)
        XCTAssertFalse(dissolving(overlay), "premise: the cover was put up with no dissolve")
        RemediaMotion.swap(in: overlay) { }   // a dissolve that is no cover's
        XCTAssertTrue(dissolving(overlay), "premise: a dissolve is under way where the cover lies")

        cell.configure(item: title("Night Ferry"))   // another title in place: the cover of the one before comes down
        XCTAssertEqual(cover.titleShown, "Night Ferry")
        XCTAssertTrue(dissolving(overlay), "a tile given another title stopped a dissolve its cover never began")
    }

    /// Nor a dissolve that began where the cover lay once the cover's own was over: the poster came a while
    /// ago, and the tile is given another title in the middle of a dissolve that is not its cover's.
    func test_aTileGivenAnotherTitle_leavesADissolveThatBeganOnceItsCoversWasOver() async throws {
        let wasReduced = RemediaMotion.isReduced
        addTeardownBlock { @MainActor in RemediaMotion.isReduced = wasReduced }
        RemediaMotion.isReduced = { false }
        let poster = try address("poster")
        try keep(orange, for: poster, size: CGSize(width: 260, height: 390))
        let window = try await shownWindow()
        let cell = tile()
        try show(cell, in: window)
        cell.configure(item: title("The Lantern", year: 1998))
        let cover = try typeCover(of: cell)
        let overlay = try XCTUnwrap(cover.superview)
        await intoMemory(poster)
        cell.configure(item: title("The Lantern", year: 1998, poster: poster))
        XCTAssertTrue(dissolving(overlay), "premise: the cover is dissolving away over its poster")
        await eventually { !self.dissolving(overlay) }
        XCTAssertFalse(dissolving(overlay), "premise: the cover's dissolve is over")
        RemediaMotion.swap(in: overlay) { }   // a dissolve that is no cover's begins in the same view
        XCTAssertTrue(dissolving(overlay), "premise: a dissolve is under way where the cover lay")

        cell.configure(item: title("Harbor Lights", .show))   // the next title, in place

        XCTAssertTrue(dissolving(overlay), "a tile given another title stopped a dissolve that was not its cover's")
        XCTAssertEqual(cover.titleShown, "Harbor Lights")
    }
}
