// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import XCTest
@testable import Remedia

/// A focused poster casts a faint oval of its cover's colour under its bottom edge,
/// once focus has rested, and drops it at once when focus leaves.
@MainActor
final class RemediaPosterGlowTests: XCTestCase {

    // MARK: - The colour

    private func components(_ colour: UIColor) -> (h: CGFloat, s: CGFloat, b: CGFloat, r: CGFloat, bl: CGFloat) {
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        var r: CGFloat = 0, g: CGFloat = 0, bl: CGFloat = 0
        colour.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        colour.getRed(&r, green: &g, blue: &bl, alpha: &a)
        return (h, s, b, r, bl)
    }

    func test_aWarmCover_castsAmber_andABlueOne_blue() {
        let warm = components(RemediaPosterGlow.tone(red: 0.9, green: 0.55, blue: 0.1))
        XCTAssertGreaterThan(warm.r, warm.bl, "a warm cover casts a warm light")
        let blue = components(RemediaPosterGlow.tone(red: 0.1, green: 0.3, blue: 0.9))
        XCTAssertGreaterThan(blue.bl, blue.r, "a blue cover casts a blue light")
    }

    func test_aPureColour_isToned_andWhiteIsNeverBright() {
        let red = components(RemediaPosterGlow.tone(red: 1, green: 0, blue: 0))
        XCTAssertLessThanOrEqual(red.s, RemediaPosterGlow.saturationCap + 0.001, "the light is low in saturation")
        let white = components(RemediaPosterGlow.tone(red: 1, green: 1, blue: 1))
        XCTAssertLessThanOrEqual(white.b, RemediaPosterGlow.brightnessCap + 0.001, "a pale cover casts no bright white")
        let black = components(RemediaPosterGlow.tone(red: 0, green: 0, blue: 0))
        XCTAssertEqual(black.b, 0, accuracy: 0.001, "a dark cover casts almost nothing")
    }

    /// A cover mostly orange, with a dark band at its foot as a billing block, casts orange:
    /// the light is the whole cover's, not its lower part's.
    func test_theColour_isTheWholeCovers_notItsDarkFoot() throws {
        let size = CGSize(width: 200, height: 300)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let cover = UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor.orange.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            UIColor(white: 0.05, alpha: 1).setFill()
            context.fill(CGRect(x: 0, y: size.height * 0.8, width: size.width, height: size.height * 0.2))
        }
        let colour = components(try XCTUnwrap(RemediaPosterGlow.colour(of: cover)))
        XCTAssertGreaterThan(colour.r, colour.bl, "the cover is orange")
        XCTAssertGreaterThan(colour.b, 0.5, "its dark foot does not darken the light to nothing")
    }

    // MARK: - The glow

    private func rest() async throws {
        try await Task.sleep(for: .seconds(RemediaMotion.quick + RemediaMotion.settle + 0.25))
    }

    func test_theGlow_comesOnlyOnceFocusRests_andGoesAtOnce() async throws {
        let glow = RemediaPosterGlow.View()
        glow.show(.orange)
        XCTAssertFalse(glow.isShowing, "nothing shows before focus has rested")
        try await rest()
        XCTAssertTrue(glow.isShowing)
        glow.hide()
        XCTAssertFalse(glow.isShowing)
        XCTAssertEqual(glow.alpha, 0, "it goes at once")
    }

    /// A sweep along a row: focus passes a cover before it has rested, and it leaves no light behind.
    func test_aCoverFocusOnlyPasses_neverGlows() async throws {
        let glow = RemediaPosterGlow.View()
        glow.show(.orange)
        try await Task.sleep(for: .seconds(RemediaMotion.quick / 3))
        glow.hide()
        try await rest()
        XCTAssertFalse(glow.isShowing)
        XCTAssertEqual(glow.alpha, 0)
    }

    func test_noColour_noGlow() async throws {
        let glow = RemediaPosterGlow.View()
        glow.show(nil)
        try await rest()
        XCTAssertFalse(glow.isShowing)
    }

    // MARK: - The poster

    private func address() throws -> URL {
        try XCTUnwrap(URL(string: "remedia-test://pictures/glow-\(UUID().uuidString).png"))
    }

    /// Puts a cover where the image cache keeps what it has downloaded for `url`: found on disk, asked of nobody.
    private func keepCover(for url: URL) throws {
        let folder = try XCTUnwrap(FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first)
            .appendingPathComponent(ImageCacheManager.directoryName)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let cover = UIGraphicsImageRenderer(size: CGSize(width: 260, height: 390), format: format).image { context in
            UIColor.orange.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 260, height: 390))
        }
        let file = folder.appendingPathComponent(url.absoluteString.sha256Hash())
        try XCTUnwrap(cover.pngData()).write(to: file)
        addTeardownBlock { try? FileManager.default.removeItem(at: file) }
    }

    private func movie(poster: URL?) -> MediaItem {
        MediaItem(
            ref: MediaItemRef(providerID: "jellyfin:srv", itemID: "m"), kind: .movie, title: "A Film",
            sortTitle: nil, overview: nil, year: nil, runtime: nil, parentRef: nil, grandparentRef: nil,
            episodeNumber: nil, seasonNumber: nil, childProgress: nil,
            userState: MediaUserState(isPlayed: false, viewOffset: 0, isFavorite: false, lastViewedAt: nil),
            artwork: MediaArtwork(poster: poster, backdrop: nil, thumbnail: nil, logo: nil),
            parentArtwork: nil, grandparentArtwork: nil, editionTitle: nil)
    }

    private func poster(with url: URL?) async throws -> PosterCell {
        let cell = PosterCell(frame: CGRect(x: 0, y: 0, width: 280, height: 440))
        addTeardownBlock { @MainActor in cell.prepareForReuse() }
        cell.configure(item: movie(poster: url))
        guard url != nil else { return cell }
        let deadline = Date().addingTimeInterval(5)
        while !cell.previewArtworkLoaded, Date() < deadline { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertTrue(cell.previewArtworkLoaded, "the cover was not drawn")
        return cell
    }

    func test_aFocusedPosterWithItsCover_glowsOnceFocusRests_andAHandedOnOneDoesNot() async throws {
        let url = try address()
        try keepCover(for: url)
        let cell = try await poster(with: url)
        cell.remediaFocusChanged(true)
        try await rest()
        XCTAssertTrue(cell.remediaGlowShows, "a focused cover casts its light once focus rests")
        cell.remediaFocusChanged(false)
        XCTAssertFalse(cell.remediaGlowShows, "the light goes with focus, at once")
        cell.remediaFocusChanged(true)
        try await rest()
        cell.prepareForReuse()
        XCTAssertFalse(cell.remediaGlowShows, "a cell handed on carries no light of the title before")
    }

    /// Focus came while the cover was still loading: the light comes once the cover lands.
    func test_aCoverThatLandsInFocus_castsItsLight() async throws {
        let url = try address()
        try keepCover(for: url)
        let cell = PosterCell(frame: CGRect(x: 0, y: 0, width: 280, height: 440))
        addTeardownBlock { @MainActor in cell.prepareForReuse() }
        cell.configure(item: movie(poster: url))
        XCTAssertFalse(cell.previewArtworkLoaded, "the cover is read from disk, so it lands a moment later")
        cell.remediaFocusChanged(true)
        let deadline = Date().addingTimeInterval(5)
        while !cell.previewArtworkLoaded, Date() < deadline { try await Task.sleep(for: .milliseconds(20)) }
        try await rest()
        XCTAssertTrue(cell.remediaGlowShows, "a cover that lands while it has focus casts its light")
    }

    /// A library slot that has not loaded is a placeholder card, and is flipped to its title in place
    /// while it has focus: its cover's light comes once the cover lands.
    func test_aFocusedPlaceholderSlot_glowsOnceItsTitlesCoverLands() async throws {
        let url = try address()
        try keepCover(for: url)
        let cell = PosterCell(frame: CGRect(x: 0, y: 0, width: 280, height: 440))
        addTeardownBlock { @MainActor in cell.prepareForReuse() }
        cell.configurePlaceholder()
        cell.remediaFocusChanged(true)
        cell.configurePlaceholder()
        cell.configure(item: movie(poster: url))
        let deadline = Date().addingTimeInterval(5)
        while !cell.previewArtworkLoaded, Date() < deadline { try await Task.sleep(for: .milliseconds(20)) }
        try await rest()
        XCTAssertTrue(cell.remediaGlowShows, "the slot still has focus, and its cover is there")
    }

    /// A focused cell given another title in place: no light of the title before over the loading card.
    func test_aFocusedPosterGivenAnotherTitle_dropsItsLightWhileTheNewCoverLoads() async throws {
        let first = try address()
        try keepCover(for: first)
        let cell = try await poster(with: first)
        cell.remediaFocusChanged(true)
        try await rest()
        XCTAssertTrue(cell.remediaGlowShows)
        cell.configure(item: movie(poster: try address()))   // nobody has it: it loads, then fails
        XCTAssertFalse(cell.remediaGlowShows, "no light over the loading card")
        try await rest()
        XCTAssertFalse(cell.remediaGlowShows, "nor once the rest is over")
    }

    /// A cell handed on is not in focus: the next title's cover, when it lands, casts nothing.
    func test_aCellHandedOn_forgetsItsFocus() async throws {
        let first = try address()
        try keepCover(for: first)
        let cell = try await poster(with: first)
        cell.remediaFocusChanged(true)
        cell.prepareForReuse()
        let next = try address()
        try keepCover(for: next)
        cell.configure(item: movie(poster: next))
        let deadline = Date().addingTimeInterval(5)
        while !cell.previewArtworkLoaded, Date() < deadline { try await Task.sleep(for: .milliseconds(20)) }
        try await rest()
        XCTAssertFalse(cell.remediaGlowShows, "a cover that lands on a cell with no focus casts nothing")
    }

    func test_aPosterWithNoCover_castsNothing() async throws {
        let cell = try await poster(with: nil)
        cell.remediaFocusChanged(true)
        try await rest()
        XCTAssertFalse(cell.remediaGlowShows)
    }
}
