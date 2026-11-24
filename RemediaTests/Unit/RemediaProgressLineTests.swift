// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
import XCTest
import UIKit
@testable import Remedia

/// In Continue Watching an episode not started and an episode part watched could both
/// read "S1, E2 · 35m". The line under a card now names what the card does, and the card's
/// picture is shaded under the line where it is too bright for white letters.
///
/// No test here asks anything of a server or a network: a title is made up, a card's still is
/// drawn by the test, and its card is composed by the app's own compositor. Waits are by the clock.
@MainActor
final class RemediaProgressLineTests: XCTestCase {

    // MARK: - Titles

    private func title(_ kind: MediaKind, season: Int?, episode: Int?, runtime: TimeInterval?, position: TimeInterval) -> MediaItem {
        MediaItem(ref: MediaItemRef(providerID: "jellyfin:line", itemID: UUID().uuidString), kind: kind,
                  title: kind == .episode ? "An Episode" : "A Film", sortTitle: nil, overview: nil, year: nil,
                  runtime: runtime, parentRef: nil, grandparentRef: nil, seriesTitle: kind == .episode ? "A Show" : nil,
                  episodeNumber: episode, seasonNumber: season, childProgress: nil,
                  userState: MediaUserState(isPlayed: false, viewOffset: position, isFavorite: false, lastViewedAt: nil),
                  artwork: MediaArtwork(poster: nil, backdrop: nil, thumbnail: nil, logo: nil),
                  parentArtwork: nil, grandparentArtwork: nil)
    }

    /// Episode 2 of season 1, 45 minutes long, `watched` seconds in.
    private func episode(watched position: TimeInterval = 0, runtime: TimeInterval? = 45 * 60) -> MediaItem {
        title(.episode, season: 1, episode: 2, runtime: runtime, position: position)
    }

    /// A film an hour and 55 minutes long, `watched` seconds in.
    private func film(watched position: TimeInterval = 0, runtime: TimeInterval? = 115 * 60) -> MediaItem {
        title(.movie, season: nil, episode: nil, runtime: runtime, position: position)
    }

    /// The same title in the other shape the bar is handed (milliseconds, a type by name).
    private func metadata(of item: MediaItem) -> TitleMetadata {
        TitleMetadata(ratingKey: item.ref.itemID, type: item.kind == .episode ? "episode" : "movie", title: item.title,
                      duration: item.runtime.map { Int(($0 * 1000).rounded()) }, parentIndex: item.seasonNumber,
                      index: item.episodeNumber, viewOffset: Int((item.userState.viewOffset * 1000).rounded()))
    }

    /// The rule's line for a title.
    private func line(_ item: MediaItem, inContinueWatching: Bool) -> String {
        RemediaProgressLine.text(season: item.seasonNumber, episode: item.episodeNumber, runtime: item.runtime,
                                 position: item.userState.viewOffset, inContinueWatching: inContinueWatching)
    }

    // MARK: - Views

    private func views<T: UIView>(_ type: T.Type, in root: UIView) -> [T] {
        var found: [T] = []
        for view in root.subviews {
            if let view = view as? T { found.append(view) }
            found += views(type, in: view)
        }
        return found
    }

    /// The bar that holds the line of a card or a poster.
    private func infoBar(of cell: UIView) throws -> MediaProgressInfoBar {
        let kept = Mirror(reflecting: cell).children.compactMap { $0.value as? MediaProgressInfoBar }.first
        return try XCTUnwrap(views(MediaProgressInfoBar.self, in: cell).first ?? kept, "\(type(of: cell)) has no line")
    }

    /// What a bar's line says.
    private func said(by bar: MediaProgressInfoBar) -> String? { views(UILabel.self, in: bar).first?.text }

    /// Whether a bar shows its play glyph, which shows with its progress track.
    private func showsProgress(_ bar: MediaProgressInfoBar) -> Bool { views(UIImageView.self, in: bar).first?.isHidden == false }

    /// A wait by the clock until `arrived`, three seconds at most.
    private func eventually(_ arrived: () -> Bool) {
        let end = Date().addingTimeInterval(3)
        while !arrived(), Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
    }

    /// Puts `cell` on screen at its own size, in a window of its own on the app's scene.
    private func onScreen(_ cell: UIView) throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = cell.frame
        window.addSubview(cell)
        window.isHidden = false
        addTeardownBlock { @MainActor in window.isHidden = true }
        cell.layoutIfNeeded()
    }

    private typealias ShownCard = (cell: ContinueWatchingCell, bar: MediaProgressInfoBar, picture: UIView)

    /// A Continue Watching card on screen at its real size, showing `item`, with its line laid out.
    /// `picture` is what the line lies on: the card's content, as large as the card's artwork.
    private func shownCard(_ item: MediaItem) throws -> ShownCard {
        let cell = ContinueWatchingCell(frame: CGRect(origin: .zero, size: MediaRowMetrics.continueWatching.frame))
        addTeardownBlock { @MainActor in cell.prepareForReuse() }   // stops what the card still waits for
        cell.configure(item: item)
        try onScreen(cell)
        let bar = try infoBar(of: cell)
        let picture = try XCTUnwrap(bar.superview, "the line is on no card")
        eventually {
            cell.layoutIfNeeded()
            return picture.bounds.width > 0 && bar.bounds.width > 0
        }
        return (cell, bar, picture)
    }

    // MARK: - The line names what the card does

    /// The issue's three cards, side by side in Continue Watching: before, the first two could
    /// both read "S1, E2 · 35m".
    func test_theThreeCardsOfContinueWatching_eachSayWhatTheyDo() {
        XCTAssertEqual(line(episode(), inContinueWatching: true), "Next · S1, E2",
                       "an episode not started is the next one, and names no time")
        XCTAssertEqual(line(episode(watched: 10 * 60), inContinueWatching: true), "S1, E2 · 35m left",
                       "an episode part watched says what is left of it")
        XCTAssertEqual(line(film(watched: 80 * 60), inContinueWatching: true), "35m left", "and so does a film")
        XCTAssertEqual(line(film(watched: 20 * 60), inContinueWatching: true), "1h 35m left")
    }

    func test_withNoRunningTime_aNextEpisodeStillSaysNext_andATitleWithAPositionSaysWhatItDid() {
        XCTAssertEqual(line(episode(runtime: nil), inContinueWatching: true), "Next · S1, E2")
        XCTAssertEqual(line(episode(watched: 600, runtime: nil), inContinueWatching: true), "S1, E2",
                       "it has a position, so it is no next episode, and it has no time left to say")
        XCTAssertEqual(line(film(watched: 600, runtime: nil), inContinueWatching: true), "")
        XCTAssertEqual(line(film(runtime: nil), inContinueWatching: true), "")
    }

    /// Only the Continue Watching row says that an episode not started is the next one to watch.
    /// Anywhere else the line is what it was.
    func test_nextAndLeft_areSaidOnlyInContinueWatching() {
        XCTAssertEqual(line(episode(), inContinueWatching: false), "S1, E2 · 45m")
        XCTAssertEqual(line(episode(runtime: nil), inContinueWatching: false), "S1, E2")
        XCTAssertEqual(line(episode(watched: 10 * 60), inContinueWatching: false), "S1, E2 · 35m")
        XCTAssertEqual(line(film(watched: 80 * 60), inContinueWatching: false), "35m")
        // And in Continue Watching only an episode with its numbers is "next".
        XCTAssertEqual(line(film(), inContinueWatching: true), "1h 55m", "a film not started is no next episode")
        XCTAssertEqual(line(title(.episode, season: nil, episode: 2, runtime: 45 * 60, position: 0), inContinueWatching: true), "45m",
                       "an episode with no season number says what it did")
    }

    func test_whatTheLineSaidOfAnyOtherTitle_itStillSays() {
        XCTAssertEqual(line(episode(watched: 45 * 60), inContinueWatching: true), "S1, E2 · 45m",
                       "watched to its end, a title has nothing left: its running time, as before")
        XCTAssertEqual(line(episode(watched: 45 * 60 - 30), inContinueWatching: true), "S1, E2", "under a minute left names no time, as before")
        XCTAssertEqual(line(film(watched: 115 * 60 - 30), inContinueWatching: true), "")
        XCTAssertEqual(line(film(runtime: 2 * 3600), inContinueWatching: false), "2h 0m")
        XCTAssertEqual(line(film(runtime: 30), inContinueWatching: false), "", "a title under a minute long names no time")
    }

    // MARK: - The bar and its cells

    /// The bar is handed a title in two shapes. For one title both say one thing, and show or hide
    /// the progress track alike.
    func test_bothWaysOfHandingTheBarATitle_sayTheSame() {
        let titles = [episode(), episode(watched: 10 * 60), episode(runtime: nil), episode(watched: 600, runtime: nil),
                      episode(watched: 45 * 60), episode(watched: 45 * 60 - 30), film(), film(watched: 80 * 60),
                      film(watched: 600, runtime: nil), film(runtime: 2 * 3600)]
        let frame = CGRect(x: 0, y: 0, width: 378, height: 40)
        for inContinueWatching in [true, false] {
            for (index, item) in titles.enumerated() {
                let byItem = MediaProgressInfoBar(frame: frame), byMetadata = MediaProgressInfoBar(frame: frame)
                byItem.configure(item: item, inContinueWatching: inContinueWatching)
                byMetadata.configure(item: metadata(of: item), inContinueWatching: inContinueWatching)
                let which = "title \(index), in Continue Watching: \(inContinueWatching)"
                XCTAssertEqual(said(by: byMetadata), said(by: byItem), which)
                XCTAssertEqual(showsProgress(byMetadata), showsProgress(byItem), which)
                XCTAssertEqual(said(by: byItem), line(item, inContinueWatching: inContinueWatching), "and it is the rule's line: \(which)")
            }
        }
    }

    /// The card is a Continue Watching row's and no other's (`HomeViewController.shelfItemCell`),
    /// so it is the card that tells its line which row it is in.
    func test_aContinueWatchingCard_tellsItsLineWhichRowItIsIn() throws {
        let cell = ContinueWatchingCell(frame: CGRect(origin: .zero, size: MediaRowMetrics.continueWatching.frame))
        addTeardownBlock { @MainActor in cell.prepareForReuse() }
        let bar = try infoBar(of: cell)

        cell.configure(item: episode())
        XCTAssertEqual(said(by: bar), "Next · S1, E2")
        XCTAssertFalse(showsProgress(bar), "an episode not started has no progress to show")

        cell.configure(item: episode(watched: 10 * 60))
        XCTAssertEqual(said(by: bar), "S1, E2 · 35m left")
        XCTAssertTrue(showsProgress(bar), "the track is kept for a title part watched")

        cell.configure(item: film(watched: 80 * 60))
        XCTAssertEqual(said(by: bar), "35m left")
    }

    /// A poster shows its line only while its title is part watched, and its row is no Continue
    /// Watching row: it never says Next, and says what it did.
    func test_aPosterInProgress_saysWhatItDid_andOneNotStartedShowsNoLine() throws {
        let cell = PosterCell(frame: CGRect(origin: .zero, size: MediaRowMetrics.poster.frame))
        addTeardownBlock { @MainActor in cell.prepareForReuse() }
        let bar = try infoBar(of: cell)

        cell.configure(item: episode(watched: 10 * 60))
        XCTAssertFalse(bar.isHidden)
        XCTAssertEqual(said(by: bar), "S1, E2 · 35m")

        cell.configure(item: episode())
        XCTAssertTrue(bar.isHidden, "a poster of an episode not started has no line to say Next on")
    }

    // MARK: - A long line

    /// A line no card is wide enough for is cut at its end. It stays inside the card, and the
    /// glyph and the track before it keep their places and their sizes.
    func test_aLineTooLongForItsCard_isCutAtItsEnd_insideTheCard_withItsGlyphAndTrackWhole() throws {
        // No real title has numbers like these: they make a line longer than any card.
        let shown = try shownCard(title(.episode, season: 123_456_789, episode: 987_654_321, runtime: 14 * 3600, position: 3600))
        let bar = shown.bar, picture = shown.picture
        XCTAssertEqual(picture.bounds.width, MediaRowMetrics.continueWatching.art.width, accuracy: 0.5,
                       "premise: the card's picture is at its real width")
        let label = try XCTUnwrap(views(UILabel.self, in: bar).first), glyph = try XCTUnwrap(views(UIImageView.self, in: bar).first)
        let track = try XCTUnwrap(views(UIView.self, in: bar).first { $0.bounds.size == CGSize(width: 34, height: 6) },
                                  "the progress track is not 34 by 6")
        let glyphAt = glyph.convert(glyph.bounds, to: bar), trackAt = track.convert(track.bounds, to: bar)
        let lineAt = label.convert(label.bounds, to: bar)
        XCTAssertGreaterThan(label.intrinsicContentSize.width, lineAt.width, "premise: the line is longer than its room: \(label.text ?? "")")

        XCTAssertEqual(bar.convert(bar.bounds, to: picture).maxX, picture.bounds.maxX - MediaProgressInfoBar.leadingInset, accuracy: 0.5,
                       "the row ends at the card's inset")
        XCTAssertLessThanOrEqual(lineAt.maxX, bar.bounds.maxX + 0.5, "the line runs past the row's end: \(lineAt)")
        XCTAssertEqual(label.lineBreakMode, .byTruncatingTail, "the line is cut at its end")
        XCTAssertEqual(label.numberOfLines, 1)
        XCTAssertFalse(glyph.isHidden)
        XCTAssertEqual(glyphAt.minX, 0, accuracy: 0.5, "the glyph starts the row: \(glyphAt)")
        XCTAssertGreaterThanOrEqual(glyphAt.width, glyph.intrinsicContentSize.width - 0.5, "the glyph was squeezed: \(glyphAt)")
        XCTAssertEqual(trackAt.minX - glyphAt.maxX, 9, accuracy: 0.5, "the track is not where it was after the glyph: \(trackAt)")
        XCTAssertEqual(lineAt.minX - trackAt.maxX, 9, accuracy: 0.5, "the line is not where it was after the track: \(lineAt)")
        XCTAssertLessThan(label.contentCompressionResistancePriority(for: .horizontal).rawValue,
                          glyph.contentCompressionResistancePriority(for: .horizontal).rawValue,
                          "nothing says that the line is the one to give way, before the glyph does")
    }

    /// The lines a card writes, in the words of each language the app carries, fit the card whole:
    /// an episode of a two-digit season and episode with an hour or more left, a film, and the next
    /// episode. (Until a language has "Next" in its own words, its line is measured in English.)
    func test_inEveryLanguageTheAppCarries_aCardsLineFitsItsCard() throws {
        let resumed = try shownCard(episode(watched: 10 * 60)), next = try shownCard(episode())
        let besideTheTrack = try XCTUnwrap(views(UILabel.self, in: resumed.bar).first)
        let alone = try XCTUnwrap(views(UILabel.self, in: next.bar).first)
        let font = try XCTUnwrap(besideTheTrack.font)
        XCTAssertGreaterThan(besideTheTrack.bounds.width, 200, "premise: the line of a title part watched has the card's room after its track")
        XCTAssertGreaterThan(alone.bounds.width, besideTheTrack.bounds.width, "premise: a line with no track before it has more room")
        let languages = Bundle.main.localizations.filter { $0 != "Base" }
        XCTAssertGreaterThanOrEqual(languages.count, 8, "premise: the app carries its languages: \(languages)")
        for language in languages {
            let bundle = try XCTUnwrap(Bundle.main.path(forResource: language, ofType: "lproj").flatMap(Bundle.init(path:)), language)
            // English is the catalog's key: the built app holds no entry for most of it.
            func words(_ key: String, _ values: CVarArg...) -> String {
                let format = bundle.localizedString(forKey: key, value: key, table: nil)
                return values.isEmpty ? format : String(format: format, arguments: values)
            }
            let left = words("%@ left", words("%lldh %lldm", 1, 35))
            let written: [(String, CGFloat)] = [(words("S%lld, E%lld", 12, 24) + " · " + left, besideTheTrack.bounds.width),
                                                (left, besideTheTrack.bounds.width),
                                                (words("Next · S%lld, E%lld", 12, 24), alone.bounds.width)]
            for (text, room) in written {
                let needs = (text as NSString).size(withAttributes: [.font: font]).width
                XCTAssertLessThanOrEqual(needs, room + 0.5, "\(language): \"\(text)\" needs \(needs) pt and has \(room)")
            }
        }
    }

    // MARK: - The card's picture under the line

    private typealias Compositor = ContinueWatchingCardCompositor

    /// A 16:9 still drawn by `draw`, in a space 320 by 180 with its origin at the top left.
    private func still(_ draw: (CGContext) -> Void) throws -> CGImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        format.preferredRange = .standard
        let image = UIGraphicsImageRenderer(size: CGSize(width: 320, height: 180), format: format).image { draw($0.cgContext) }
        return try XCTUnwrap(image.cgImage)
    }

    /// A still of one grey all over, 0 for black to 1 for white.
    private func still(grey: CGFloat) throws -> CGImage {
        try still {
            $0.setFillColor(UIColor(white: grey, alpha: 1).cgColor)
            $0.fill(CGRect(x: 0, y: 0, width: 320, height: 180))
        }
    }

    /// The card the app's compositor makes of a still, at a Continue Watching card's real size,
    /// as an Apple TV 4K draws it.
    private func composed(_ picture: CGImage) throws -> UIImage {
        let geometry = Compositor.Geometry(cardWidth: MediaRowMetrics.continueWatching.art.width)
        let card = try XCTUnwrap(Compositor.render(still: picture, geometry: geometry, scale: 2))
        return UIImage(cgImage: card, scale: 2, orientation: .up)
    }

    /// The view a card shows its picture in, the size of the picture, showing it as the card does.
    private func pictureView(showing card: UIImage) -> RemediaCardPictureView {
        let view = RemediaCardPictureView(frame: CGRect(origin: .zero, size: card.size))
        view.contentMode = .scaleAspectFill
        view.clipsToBounds = true
        view.image = card
        view.layoutIfNeeded()
        return view
    }

    /// What a picture view shows: its picture, and over it whatever the view lays on it.
    private func drawn(_ view: UIImageView) throws -> CGImage {
        let picture = try XCTUnwrap(view.image)
        let format = UIGraphicsImageRendererFormat()
        format.scale = picture.scale
        format.opaque = true
        format.preferredRange = .standard
        let image = UIGraphicsImageRenderer(bounds: view.bounds, format: format).image { context in
            picture.draw(in: view.bounds)
            for laid in view.subviews where !laid.isHidden {
                context.cgContext.saveGState()
                context.cgContext.translateBy(x: laid.frame.minX, y: laid.frame.minY)
                laid.layer.render(in: context.cgContext)
                context.cgContext.restoreGState()
            }
        }
        return try XCTUnwrap(image.cgImage)
    }

    /// How far white letters stand above a ground of `luminance`: 1 to 1 on white, 21 to 1 on black.
    private func contrast(ofWhiteOn luminance: Double) -> Double { 1.05 / (luminance + 0.05) }

    /// The luminance of the brightest stretch of `picture` under the line. `size` is the picture's, in points.
    private func luminanceUnderTheLine(of picture: CGImage, size: CGSize) throws -> Double {
        try XCTUnwrap(RemediaCardShade.luminance(under: RemediaCardShade.strip(of: size), of: picture), "nothing was measured under the line")
    }

    /// How far white letters stand above the brightest stretch of `picture` under the line.
    private func contrastUnderTheLine(of picture: CGImage, size: CGSize) throws -> Double {
        try contrast(ofWhiteOn: luminanceUnderTheLine(of: picture, size: size))
    }

    /// sRGB's curve, written out here a second time: a grey's luminance, and the grey of a luminance.
    private func luminance(ofGrey grey: Double) -> Double { grey <= 0.04045 ? grey / 12.92 : pow((grey + 0.055) / 1.055, 2.4) }
    private func grey(ofLuminance luminance: Double) -> Double { luminance <= 0.0031308 ? luminance * 12.92 : 1.055 * pow(luminance, 1 / 2.4) - 0.055 }

    /// What is measured is what the line is read on: the strip is where a card's line is.
    func test_theStripThatIsMeasured_isWhereACardsLineIs() throws {
        let shown = try shownCard(episode(watched: 10 * 60))
        let size = shown.picture.bounds.size, unit = RemediaCardShade.strip(of: size)
        let strip = CGRect(x: unit.minX * size.width, y: unit.minY * size.height, width: unit.width * size.width, height: unit.height * size.height)
        let parts = views(UIView.self, in: shown.bar).filter { $0 is UILabel || $0 is UIImageView }
        XCTAssertEqual(parts.count, 2, "premise: the row's glyph and its line")
        for part in parts {
            let at = part.convert(part.bounds, to: shown.picture)
            XCTAssertTrue(strip.insetBy(dx: -0.5, dy: -0.5).contains(at), "\(type(of: part)) at \(at) is not on the strip that is measured, \(strip)")
        }
        XCTAssertEqual(shown.bar.convert(shown.bar.bounds, to: shown.picture).midY, strip.midY, accuracy: 0.5)
    }

    /// The measurement the issue asks for ("Give the focused card enough contrast to read the
    /// line against bright artwork"): a card composed of an all-white still by the app's own
    /// compositor, and how far the line's white letters stand above what is under them. As the
    /// compositor makes it, that is 1.3 to 1. As the card shows it, it is what is asked of text.
    func test_underABrightStill_theCardsPictureLetsAWhiteLineRead() throws {
        let card = try composed(still(grey: 1))
        let bare = try contrastUnderTheLine(of: XCTUnwrap(card.cgImage), size: card.size)
        XCTAssertEqual(bare, 1.32, accuracy: 0.05,
                       "premise: on the card the compositor makes of an all-white still, white letters stand about 1.3 to 1 under the line")

        let shown = try contrastUnderTheLine(of: drawn(pictureView(showing: card)), size: card.size)

        XCTAssertGreaterThanOrEqual(shown, RemediaCardShade.contrast - 0.1,
                                    "under the line of an all-white still's card, white letters stand \(shown) to 1: they cannot be read")
        XCTAssertLessThanOrEqual(shown, RemediaCardShade.contrast + 0.2, "the picture is darker under the line than the line needs: \(shown) to 1")
    }

    /// The shade is as much as a still needs and no more: a still half as bright gets less.
    func test_theShadeUnderTheLine_isAsMuchAsEachStillNeeds() throws {
        for level in [0.6, 0.8, 1.0] as [CGFloat] {
            let card = try composed(still(grey: level))
            let bare = try contrastUnderTheLine(of: XCTUnwrap(card.cgImage), size: card.size)
            XCTAssertLessThan(bare, RemediaCardShade.contrast - 0.5, "premise: a still of grey \(level) is too bright under the line: \(bare) to 1")
            let shown = try contrastUnderTheLine(of: drawn(pictureView(showing: card)), size: card.size)
            XCTAssertEqual(shown, RemediaCardShade.contrast, accuracy: 0.15, "a still of grey \(level)")
        }
    }

    /// A card whose line already reads keeps its look: nothing is laid over its picture.
    func test_aStillTheLineAlreadyReadsOn_isShownAsTheCompositorMadeIt() throws {
        // White above, and black where the line is: the measure is of the picture under the line, not of the still.
        let brightAbove = try still {
            $0.setFillColor(UIColor.white.cgColor)
            $0.fill(CGRect(x: 0, y: 0, width: 320, height: 180))
            $0.setFillColor(UIColor.black.cgColor)
            $0.fill(CGRect(x: 0, y: 100, width: 320, height: 80))
        }
        let stills = try [("black", still(grey: 0)), ("dark grey", still(grey: 0.2)), ("mid grey", still(grey: 0.45)),
                          ("white above the line's place", brightAbove)]
        for (name, picture) in stills {
            let card = try composed(picture)
            let bare = try luminanceUnderTheLine(of: XCTUnwrap(card.cgImage), size: card.size)
            XCTAssertGreaterThanOrEqual(contrast(ofWhiteOn: bare), RemediaCardShade.contrast,
                                        "premise: on a \(name) still's card the line already reads: \(contrast(ofWhiteOn: bare)) to 1")
            let view = pictureView(showing: card)
            XCTAssertTrue(view.subviews.allSatisfy(\.isHidden), "something is laid over a \(name) still's card")
            let shown = try luminanceUnderTheLine(of: drawn(view), size: card.size)
            XCTAssertEqual(shown, bare, accuracy: 0.004, "a \(name) still's card is not shown as it was made")
        }
    }

    /// The shade is under the line, and fades in over one line's height above it. The picture
    /// above that is as the compositor made it.
    func test_theShade_leavesThePictureAboveTheLineAsItWas() throws {
        let card = try composed(still(grey: 1)), bare = try XCTUnwrap(card.cgImage)
        let shown = try drawn(pictureView(showing: card))
        // The upper part of the still, and the last of it before the shade begins (215.5 pt down the card's 279).
        for part in [CGRect(x: 0.1, y: 0.1, width: 0.8, height: 0.5), CGRect(x: 0.1, y: 0.70, width: 0.8, height: 0.06)] {
            let was = try XCTUnwrap(RemediaCardShade.luminance(under: part, of: bare))
            let now = try XCTUnwrap(RemediaCardShade.luminance(under: part, of: shown))
            XCTAssertEqual(now, was, accuracy: 0.004, "the picture is changed above the line, at \(part)")
        }
        let was = try luminanceUnderTheLine(of: bare, size: card.size), now = try luminanceUnderTheLine(of: shown, size: card.size)
        XCTAssertLessThan(now, was - 0.3, "and under the line it is darker")
    }

    /// The line's letters can stand on any part of its strip, so the brightest part decides: a
    /// still that is white under the line's first letters alone is shaded for them.
    func test_aStillBrightUnderOnlyPartOfTheLine_isShadedForThatPart() throws {
        let partly = try still {
            $0.setFillColor(UIColor.black.cgColor)
            $0.fill(CGRect(x: 0, y: 0, width: 320, height: 180))
            $0.setFillColor(UIColor.white.cgColor)
            $0.fill(CGRect(x: 0, y: 100, width: 90, height: 80))
        }
        let card = try composed(partly)
        let bare = try contrastUnderTheLine(of: XCTUnwrap(card.cgImage), size: card.size)
        XCTAssertLessThan(bare, 1.5, "premise: the brightest stretch under the line is nearly white: \(bare) to 1")

        let shown = try contrastUnderTheLine(of: drawn(pictureView(showing: card)), size: card.size)

        XCTAssertEqual(shown, RemediaCardShade.contrast, accuracy: 0.15)
    }

    /// None where white letters already stand clear; else just enough black for them to.
    func test_theShade_isNoneWhereWhiteLettersStandClear_andElseJustEnough() {
        let clear = 1.05 / RemediaCardShade.contrast - 0.05   // the luminance white stands `contrast` to 1 on
        XCTAssertEqual(RemediaCardShade.alpha(underLuminance: 0), 0)
        XCTAssertEqual(RemediaCardShade.alpha(underLuminance: clear), 0, accuracy: 0.0001)
        for ground in [0.25, 0.5, 0.75, 1.0] {
            let black = RemediaCardShade.alpha(underLuminance: ground)
            XCTAssertGreaterThan(black, 0, "a ground of luminance \(ground) is left as it is")
            XCTAssertLessThan(black, 1)
            // A grey of that luminance under that much black is where white stands `contrast` to 1.
            let shaded = luminance(ofGrey: grey(ofLuminance: ground) * (1 - black))
            XCTAssertEqual(contrast(ofWhiteOn: shaded), RemediaCardShade.contrast, accuracy: 0.01, "a ground of luminance \(ground)")
        }
    }

    /// The card's picture is the view that shades itself: with a plain image view the card shows
    /// the compositor's picture as it is. In the card the shade covers the picture whether the
    /// picture came before the card was laid out, as one kept in memory does, or after. And a card
    /// handed on to a darker title, or to none, keeps no shade of the title before.
    func test_inACard_theShadeCoversItsPicture_andDoesNotOutliveIt() throws {
        let bright = try composed(still(grey: 1)), dark = try composed(still(grey: 0.2))
        for early in [true, false] {
            let cell = ContinueWatchingCell(frame: CGRect(origin: .zero, size: MediaRowMetrics.continueWatching.frame))
            addTeardownBlock { @MainActor in cell.prepareForReuse() }
            let picture = try XCTUnwrap(Mirror(reflecting: cell).children.compactMap { $0.value as? RemediaCardPictureView }.first,
                                        "the card's picture is not the view that shades itself under the line")
            let when = early ? "before the card was laid out" : "after the card was laid out"
            if early { picture.image = bright }
            try onScreen(cell)
            eventually {
                cell.layoutIfNeeded()
                return picture.bounds.width > 0
            }
            if !early { picture.image = bright }
            cell.layoutIfNeeded()
            XCTAssertEqual(picture.bounds.size, bright.size, "premise: the card shows its picture at the picture's own size")
            XCTAssertEqual(picture.subviews.filter { !$0.isHidden }.map(\.frame), [picture.bounds],
                           "a bright picture that came \(when) is not covered by its shade")

            picture.image = dark
            XCTAssertTrue(picture.subviews.allSatisfy(\.isHidden), "a darker title's picture keeps the shade of the one before")
            picture.image = bright
            XCTAssertFalse(picture.subviews.allSatisfy(\.isHidden), "and a bright one after it has none")
            cell.prepareForReuse()
            XCTAssertNil(picture.image, "premise: a card handed on has no picture")
            XCTAssertTrue(picture.subviews.allSatisfy(\.isHidden), "a card handed on keeps the shade of the title before")
        }
    }
}
