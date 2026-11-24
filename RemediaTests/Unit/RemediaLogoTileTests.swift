// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaLogoTileTests.swift
//  RemediaTests
//
//  In the Guide's channel column a logo keeps its own colours and stands on a tile chosen
//  from them: pearl behind dark ink, charcoal behind light ink, mid grey behind a logo of both, and
//  no tile round an opaque badge.
//

import os
import SwiftUI
import UIKit
import XCTest
@testable import Remedia

@MainActor
final class RemediaLogoTileTests: XCTestCase {

    /// A mark in the middle of a picture 100 by 100, and the whole of the picture.
    private let mark = CGRect(x: 20, y: 20, width: 60, height: 60)
    private let whole = CGRect(x: 0, y: 0, width: 100, height: 100)
    /// A picture ten times the copy a tile is chosen on, and a block of it in cells of ten points:
    /// a block of whole cells is read exactly, however the copy is made.
    private let cellSheet = CGSize(width: 240, height: 180)
    private func cells(_ x: Int, _ y: Int, _ width: Int, _ height: Int) -> CGRect {
        CGRect(x: x * 10, y: y * 10, width: width * 10, height: height * 10)
    }

    // MARK: - The choice

    func test_darkInkOnAClearGround_getsPearl() {
        XCTAssertEqual(tile([(mark, .black)]), .pearl)
        XCTAssertEqual(tile([(mark, UIColor(red: 0, green: 0, blue: 0.5, alpha: 1))]), .pearl, "navy")
        XCTAssertEqual(tile([(mark, UIColor(white: 0.25, alpha: 1))]), .pearl, "dark grey")
    }

    func test_lightInkOnAClearGround_getsCharcoal() {
        XCTAssertEqual(tile([(mark, .white)]), .charcoal)
        XCTAssertEqual(tile([(mark, .yellow)]), .charcoal)
        XCTAssertEqual(tile([(mark, UIColor(white: 0.75, alpha: 1))]), .charcoal, "light grey")
    }

    /// A picture with no clear ground is a badge: it has a ground of its own, whatever its colours,
    /// and no tile shows round it.
    func test_anOpaquePicture_isItsOwnGround_whateverItsColours() {
        XCTAssertEqual(tile([(mark, .black)]), .pearl, "premise: on a clear ground this ink gets a tile")
        XCTAssertEqual(tile([(whole, .black)]), .own)
        XCTAssertEqual(tile([(whole, .white)]), .own)
        XCTAssertEqual(tile([(whole, .red), (mark, .white)]), .own, "a red badge with light ink on it")
        XCTAssertEqual(tile([]), .own, "and a picture that shows nothing has nothing to stand on a tile")
    }

    /// A logo of dark ink and light ink that do not touch loses one of them on pearl and on charcoal
    /// alike: white words stand 1.5 to 1 on pearl, and black ones 1.3 to 1 on charcoal. It stands on
    /// the mid tile, where each of its inks reads.
    func test_aLogoOfDarkInkAndLightInk_standsOnTheMidTile_whereBothRead() throws {
        let navy = UIColor(red: 0, green: 0, blue: 0.5, alpha: 1)
        // White words beside a navy mark, mostly dark: of the two tiles pearl is the better, and the words are lost on it.
        XCTAssertEqual(tile([(cells(1, 4, 14, 10), navy), (cells(16, 4, 6, 10), .white)], size: cellSheet), .mid)
        // Black words beside a yellow frame, about half and half: charcoal is the better, and the words are lost on it.
        XCTAssertEqual(tile([(cells(2, 4, 6, 10), .black), (cells(9, 4, 7, 10), .yellow)], size: cellSheet), .mid)

        let mid = try XCTUnwrap(RemediaLogoTile.mid.colour, "the mid tile is a tile")
        let pearl = try XCTUnwrap(RemediaLogoTile.pearl.colour)
        let charcoal = try XCTUnwrap(RemediaLogoTile.charcoal.colour)
        XCTAssertLessThan(contrast(.white, pearl), 2, "premise: white ink is lost on pearl")
        XCTAssertLessThan(contrast(.black, charcoal), 2, "premise: and black ink on charcoal")
        let inks: [(String, UIColor)] = [("white", .white), ("navy", navy), ("black", .black), ("yellow", .yellow)]
        for (name, ink) in inks {
            XCTAssertGreaterThanOrEqual(contrast(ink, mid), 3, "\(name) ink on the mid tile")
        }
        XCTAssertEqual(contrast(.white, mid), contrast(.black, mid), accuracy: 0.2, "white ink and black ink read alike on it")
    }

    /// The mid tile is for that logo only. A logo with a little of the other ink keeps the tile it
    /// had, and so does one whose inks read on that tile, and one that would lose as much on the mid
    /// tile.
    func test_aLittleOfTheOtherInk_orAsMuchLostOnTheMidTile_leavesTheTileAsItWas() {
        let navy = UIColor(red: 0, green: 0, blue: 0.5, alpha: 1)
        // A white logo with a thin dark outline round it, two points wide: about a twentieth of its ink.
        let block = cells(2, 2, 20, 14)
        XCTAssertEqual(tile([(block.insetBy(dx: -2, dy: -2), .black), (block, .white)], size: cellSheet), .charcoal,
                       "a thin dark outline")
        // A small accent of the other ink: about a fifteenth of the logo's ink.
        let (words, accent) = (cells(2, 5, 16, 8), cells(19, 5, 3, 3))
        XCTAssertEqual(tile([(words, .black), (accent, .white)], size: cellSheet), .pearl, "black words, a small white accent")
        XCTAssertEqual(tile([(words, .white), (accent, navy)], size: cellSheet), .charcoal, "white words, a small navy accent")
        // Red is neither dark nor light: it reads on pearl beside black words, and on charcoal beside white ones.
        let (most, rest) = (CGRect(x: 20, y: 20, width: 60, height: 40), CGRect(x: 20, y: 60, width: 60, height: 20))
        XCTAssertEqual(tile([(most, .black), (rest, .red)]), .pearl, "dark words beside a red mark")
        XCTAssertEqual(tile([(most, .red), (rest, .white)]), .charcoal, "light words beside a red mark")
        // Red, white and navy, a third each: charcoal loses the navy, and the mid tile would lose the red.
        let thirds: [(CGRect, UIColor)] = [(cells(1, 4, 7, 10), .red), (cells(9, 4, 7, 10), .white), (cells(17, 4, 7, 10), navy)]
        XCTAssertEqual(tile(thirds, size: cellSheet), .charcoal, "no tile reads all of it, so it keeps the one it had")
    }

    /// Ink is lost on a tile only where it stands on the tile. The letters inside a badge stand on
    /// the badge and are read against it, whatever the tile is: the badge keeps the tile it had.
    func test_lettersInsideABadge_standOnTheBadge_andLeaveItsTileAsItWas() {
        let navy = UIColor(red: 0, green: 0, blue: 0.5, alpha: 1)
        // A badge with a clear margin round it, and letters inside it that are a third of its ink.
        let (badge, letters) = (cells(1, 1, 22, 16), cells(4, 5, 16, 8))
        XCTAssertEqual(tile([(badge, navy), (letters, .white)], size: cellSheet), .pearl, "white letters in a navy badge")
        XCTAssertEqual(tile([(badge, .white), (letters, .black)], size: cellSheet), .charcoal, "black letters in a white badge")
        // The same two inks with the letters under the mark, on the tile: there they are lost.
        let (band, under) = (cells(1, 1, 22, 8), cells(4, 10, 16, 7))
        XCTAssertEqual(tile([(band, navy), (under, .white)], size: cellSheet), .mid, "premise: white letters under a navy mark")
        XCTAssertEqual(tile([(band, .white), (under, .black)], size: cellSheet), .mid, "premise: black letters under a white mark")
    }

    /// The choice is made on a small copy of the picture, where thin ink shows only faintly. It is
    /// still read by its own colour: faint white is white, not grey.
    func test_thinInk_isReadByItsOwnColour_notByHowFaintlyItShows() {
        let size = CGSize(width: 256, height: 256)
        let lines = stride(from: 8, to: 256, by: 16).flatMap { at -> [CGRect] in
            [CGRect(x: 0, y: CGFloat(at), width: 256, height: 2), CGRect(x: CGFloat(at), y: 0, width: 2, height: 256)]
        }
        XCTAssertEqual(tile(lines.map { ($0, .white) }, size: size), .charcoal, "a fine white grid")
        XCTAssertEqual(tile(lines.map { ($0, .black) }, size: size), .pearl, "a fine black grid")
    }

    // MARK: - Chosen once, off the main thread, and kept with the picture

    func test_aPicturesTile_isChosenOnce_offTheMainThread_andKeptWithThePicture() async throws {
        let chosen = watchChoices()
        let logo = picture([(mark, .black)])
        XCTAssertNil(RemediaLogoTile.kept(with: logo), "premise: nothing is chosen for a picture nobody has read")

        XCTAssertTrue(Thread.isMainThread, "the test asks from the main thread, as the Guide's column does")
        let back = await RemediaLogoTile.chosen(logo)

        XCTAssertTrue(back === logo, "the picture itself comes back")
        XCTAssertEqual(RemediaLogoTile.kept(with: logo), .pearl, "with its tile")
        XCTAssertEqual(chosen.withLock { $0.filter { $0.picture === logo }.map(\.onMain) }, [false],
                       "chosen once, and not on the main thread")

        _ = await RemediaLogoTile.chosen(logo)
        XCTAssertEqual(chosen.withLock { $0.filter { $0.picture === logo }.count }, 1, "kept with the picture: not chosen again")

        // The tile is the picture's own, not an address's: another picture of the same pixels is read for itself.
        let twin = picture([(mark, .black)])
        XCTAssertNil(RemediaLogoTile.kept(with: twin))
        _ = await RemediaLogoTile.chosen(twin)
        XCTAssertEqual(RemediaLogoTile.kept(with: twin), .pearl)
        let none = await RemediaLogoTile.chosen(nil)
        XCTAssertNil(none, "no picture, nothing to choose")
    }

    // MARK: - In the Guide's channel column

    /// The column's box is dark, so a dark logo was turned white there. It is shown as it came, on
    /// pearl: behind the logo, clear of the channel's number, and inside the outline that the box of
    /// the channel playing in the corner wears.
    func test_aDarkLogo_isShownAsItCame_onPearl_clearOfTheNumber() async throws {
        let logo = try await served(png([(mark, .black)]))
        let box = madeBox(for: channel("Harbor News", number: 7, logo: logo.url))
        let image = try XCTUnwrap(views(in: box).compactMap { $0 as? UIImageView }.first, "the box's logo")
        XCTAssertNil(image.image, "premise: the logo has not come yet")

        await eventually { image.image != nil }
        let shown = try XCTUnwrap(image.image, "the logo came")
        XCTAssertTrue(shown === ImageCacheManager.shared.cachedImage(for: logo.url, quality: .logo),
                      "the picture as it came, not a copy of it turned white")

        let view = try XCTUnwrap(image as? RemediaChannelLogoView, "the logo's view is the one that lays a tile")
        XCTAssertEqual(view.tile, .pearl)
        XCTAssertFalse(view.backing.isHidden)
        XCTAssertEqual(view.backing.backgroundColor, RemediaLogoTile.pearl.colour)

        box.layoutIfNeeded()
        let panel = try XCTUnwrap(view.superview)
        XCTAssertTrue(view.backing.superview === panel, "in the box's own panel")
        XCTAssertLessThan(try XCTUnwrap(panel.subviews.firstIndex(of: view.backing)),
                          try XCTUnwrap(panel.subviews.firstIndex(of: view)), "behind the logo")
        // The tile is where the logo's place in the box is, and the picture is drawn inside it, clear of its edge.
        let place = CGRect(x: view.center.x - view.bounds.width / 2, y: view.center.y - view.bounds.height / 2,
                           width: view.bounds.width, height: view.bounds.height)
        XCTAssertGreaterThan(place.width, 0, "premise: the logo is laid out")
        XCTAssertEqual(view.backing.frame.minX, place.minX, accuracy: 0.51)
        XCTAssertEqual(view.backing.frame.maxX, place.maxX, accuracy: 0.51)
        XCTAssertEqual(view.backing.frame.minY, place.minY, accuracy: 0.51)
        XCTAssertEqual(view.backing.frame.maxY, place.maxY, accuracy: 0.51)
        XCTAssertEqual(view.transform.a, RemediaChannelLogoView.fit, accuracy: 0.001, "drawn smaller")
        XCTAssertEqual(view.transform.d, RemediaChannelLogoView.fit, accuracy: 0.001, "and not stretched")
        XCTAssertTrue(view.backing.frame.insetBy(dx: 2, dy: 2).contains(view.frame),
                      "the picture is inside its tile, clear of its edge: \(view.frame) in \(view.backing.frame)")
        // The number's line begins where the logo's place ends: what has to stay clear of the tile is its digits.
        let number = try XCTUnwrap(label("7", in: box), "the channel's number")
        XCTAssertFalse(number.isHidden)
        let digitsTop = number.frame.minY + number.font.ascender - number.font.capHeight
        XCTAssertLessThanOrEqual(view.backing.frame.maxY, digitsTop - 2,
                                 "the number is on the box, under the tile, which ends at \(view.backing.frame.maxY): the digits begin at \(digitsTop)")
        // The mark of the channel that plays is an outline three points wide, round the box.
        XCTAssertTrue(panel.bounds.insetBy(dx: 3, dy: 3).contains(view.backing.frame),
                      "inside the playing channel's outline: \(view.backing.frame) in \(panel.bounds)")
    }

    /// Light ink stands on charcoal, and a logo of dark ink and light ink on the mid tile. An opaque
    /// badge is its own ground: no tile shows round it.
    func test_aLightLogo_standsOnCharcoal_oneOfBothInks_onTheMidTile_andAnOpaqueBadge_onNoTile() async throws {
        let light = try await served(png([(mark, .white)]))
        let both = try await served(png([(CGRect(x: 10, y: 30, width: 35, height: 40), .black),
                                         (CGRect(x: 55, y: 30, width: 35, height: 40), .white)]))
        let badge = try await served(png([(whole, .red), (mark, .white)]))
        // Each box is kept for the test: a box that has gone takes no logo.
        let (northfield, lumen, kite) = (madeBox(for: channel("Northfield", number: 8, logo: light.url)),
                                         madeBox(for: channel("Lumen", number: 9, logo: both.url)),
                                         madeBox(for: channel("Kite", logo: badge.url)))
        let (lightView, bothView, badgeView) = try (logoView(in: northfield), logoView(in: lumen), logoView(in: kite))

        await eventually { lightView.image != nil && bothView.image != nil && badgeView.image != nil }
        XCTAssertNotNil(lightView.image, "premise: the light logo came")
        XCTAssertEqual(lightView.tile, .charcoal)
        XCTAssertFalse(lightView.backing.isHidden)
        XCTAssertEqual(lightView.backing.backgroundColor, RemediaLogoTile.charcoal.colour)
        XCTAssertEqual(lightView.transform.a, RemediaChannelLogoView.fit, accuracy: 0.001, "drawn inside its tile")

        XCTAssertNotNil(bothView.image, "premise: the logo of dark ink and light ink came")
        XCTAssertEqual(bothView.tile, .mid)
        XCTAssertFalse(bothView.backing.isHidden)
        XCTAssertEqual(bothView.backing.backgroundColor, RemediaLogoTile.mid.colour)
        XCTAssertEqual(bothView.transform.a, RemediaChannelLogoView.fit, accuracy: 0.001, "drawn inside its tile")

        XCTAssertNotNil(badgeView.image, "premise: the badge came")
        XCTAssertEqual(badgeView.tile, .own)
        XCTAssertTrue(badgeView.backing.isHidden, "no tile round a badge")
        XCTAssertEqual(badgeView.transform, .identity, "and a badge is as large as it was")
        withExtendedLifetime((northfield, lumen, kite)) {}
    }

    /// The grid hands a box on to another channel as it scrolls. The box drops its tile at once, has
    /// none while the next logo is on its way, and then that logo's own: never the one of the channel
    /// before. A logo the image cache still holds has its tile with it, and a channel with no logo,
    /// or with one that is no picture, has its name and no tile.
    func test_aBoxHandedOn_dropsItsTileAtOnce_andTakesTheNextLogosOwn() async throws {
        let chosen = watchChoices()
        let dark = try await served(png([(mark, .black)]))
        let light = try await served(png([(mark, .white)]), held: true)
        let broken = try await served(Data("no picture".utf8))
        let box = madeBox(for: channel("Harbor News", number: 7, logo: dark.url))
        let view = try logoView(in: box)
        await eventually { view.tile == .pearl }
        XCTAssertEqual(view.tile, .pearl, "premise: the first channel's dark logo stands on pearl")
        let first = try XCTUnwrap(view.image)

        box.prepareForReuse()
        box.configure(channel("Northfield", number: 8, logo: light.url), transparent: true)
        XCTAssertNil(view.tile, "dropped at once")
        XCTAssertTrue(view.backing.isHidden)
        try await Task.sleep(for: .milliseconds(500))   // the next logo is held back
        XCTAssertNil(view.image, "premise: the next logo has not come")
        XCTAssertTrue(view.backing.isHidden, "no tile while it is on its way")

        light.server.release()
        await eventually { view.tile == .charcoal }
        XCTAssertEqual(view.tile, .charcoal, "the next logo's own")
        XCTAssertEqual(view.backing.backgroundColor, RemediaLogoTile.charcoal.colour)
        XCTAssertFalse(view.backing.isHidden)

        // Back to the first channel, whose picture the image cache holds with its tile: both are there in the same pass.
        box.prepareForReuse()
        XCTAssertNil(view.tile, "dropped at once")
        box.configure(channel("Harbor News", number: 7, logo: dark.url), transparent: true)
        XCTAssertTrue(view.image === first, "the image cache's own picture, with no wait")
        XCTAssertEqual(view.tile, .pearl, "and its tile with it")
        try await Task.sleep(for: .milliseconds(500))   // the load that still runs under it
        XCTAssertTrue(view.image === first)
        XCTAssertEqual(view.tile, .pearl)
        XCTAssertEqual(chosen.withLock { $0.filter { $0.picture === first }.count }, 1, "not chosen a second time")

        // A logo that is no picture identifies nothing: the channel's name, and no tile.
        box.prepareForReuse()
        box.configure(channel("Kite", logo: broken.url), transparent: true)
        let kite = try XCTUnwrap(label("Kite", in: box), "the channel's name")
        await eventually { !kite.isHidden }
        XCTAssertFalse(kite.isHidden, "premise: the load ended with no picture")
        XCTAssertNil(view.image)
        XCTAssertNil(view.tile)
        XCTAssertTrue(view.backing.isHidden)

        // And a channel with no logo at all.
        box.prepareForReuse()
        box.configure(channel("Lumen", logo: nil), transparent: true)
        XCTAssertFalse(try XCTUnwrap(label("Lumen", in: box)).isHidden)
        XCTAssertNil(view.tile)
        XCTAssertTrue(view.backing.isHidden)
        XCTAssertEqual(view.transform, .identity, "and the logo's place is its own size again")
    }

    // MARK: - A logo held in memory

    /// A guide change draws the Guide again: the grid takes every box back and configures it anew.
    /// And a box that scrolls on is handed to another channel. A logo the image cache holds in
    /// memory, its tile chosen, is there in that same pass with its tile: nothing blinks.
    func test_aLogoHeldInMemory_withItsTileChosen_isShownInTheSamePass() async throws {
        let chosen = watchChoices()
        let dark = try await served(png([(mark, .black)]))
        let light = try await served(png([(mark, .white)]))
        let harbor = channel("Harbor News", number: 7, logo: dark.url)
        let northfield = channel("Northfield", number: 8, logo: light.url)
        // Two rows of the Guide: each brings its logo into memory.
        let (box, other) = (madeBox(for: harbor), madeBox(for: northfield))
        let (view, otherView) = try (logoView(in: box), logoView(in: other))
        await eventually { view.tile == .pearl && otherView.tile == .charcoal }
        let first = try XCTUnwrap(view.image, "premise: the first row's logo came")
        let second = try XCTUnwrap(otherView.image, "premise: and the second row's")
        XCTAssertTrue(ImageCacheManager.shared.cachedImage(for: dark.url, quality: .logo) === first, "premise: held in memory")
        XCTAssertTrue(ImageCacheManager.shared.cachedImage(for: light.url, quality: .logo) === second, "premise: held in memory")

        // Drawn again: the grid takes the box back and configures it for the channel it had.
        box.prepareForReuse()
        XCTAssertNil(view.image, "premise: a box that is taken back shows nothing")
        box.configure(harbor, transparent: true)
        XCTAssertTrue(view.image === first, "its logo is there in the same pass")
        XCTAssertEqual(view.tile, .pearl, "with its tile")
        XCTAssertFalse(view.backing.isHidden)
        XCTAssertEqual(view.backing.backgroundColor, RemediaLogoTile.pearl.colour)

        // Handed on to another channel whose logo is in memory: that channel's own, in the same pass.
        box.prepareForReuse()
        box.configure(northfield, transparent: true)
        XCTAssertTrue(view.image === second, "the next channel's logo is there in the same pass")
        XCTAssertEqual(view.tile, .charcoal, "with its own tile")
        XCTAssertFalse(view.backing.isHidden)
        XCTAssertEqual(view.backing.backgroundColor, RemediaLogoTile.charcoal.colour)

        // The load that still runs under it changes nothing, and chooses nothing again.
        let stayed = await stays { view.image === second && view.tile == .charcoal && !view.backing.isHidden }
        XCTAssertTrue(stayed, "as it was, half a second on")
        XCTAssertEqual(chosen.withLock { $0.filter { $0.picture === first || $0.picture === second }.count }, 2,
                       "each picture's tile was chosen once")
        withExtendedLifetime(other) {}
    }

    /// A picture can be in memory with no tile chosen for it: another screen read it. The box then
    /// waits for the choice, as it does for a logo that is on its way, so that no logo is shown first
    /// and given its tile after.
    func test_aLogoHeldInMemory_withNoTileChosen_waitsForItsTile() async throws {
        let dark = try await served(png([(mark, .black)]))
        let read = await ImageCacheManager.shared.image(for: dark.url, quality: .logo)
        let held = try XCTUnwrap(read, "premise: the picture is read, as another screen reads it")
        XCTAssertTrue(ImageCacheManager.shared.cachedImage(for: dark.url, quality: .logo) === held, "premise: and is held in memory")
        XCTAssertNil(RemediaLogoTile.kept(with: held), "premise: with no tile chosen for it")

        let box = madeBox(for: channel("Harbor News", number: 7, logo: dark.url))
        let view = try logoView(in: box)
        XCTAssertNil(view.image, "not shown without its tile")
        await eventually { view.image != nil }
        XCTAssertTrue(view.image === held, "the picture that was held")
        XCTAssertEqual(view.tile, .pearl, "it comes with its tile")
        XCTAssertFalse(view.backing.isHidden)
    }

    // MARK: - A box handed on while its logo is on its way

    /// A box is handed on while its logo is still on its way. Another row waits for the same logo,
    /// so the download goes on, and the picture does come to the load the box began for the channel
    /// before. It is not shown: the box keeps the logo and the tile of the channel it has now.
    func test_aLogoThatComesAfterItsBoxWasHandedOn_isNotShown() async throws {
        let dark = try await served(png([(mark, .black)]), held: true)
        let light = try await served(png([(mark, .white)]))
        let box = madeBox(for: channel("Harbor News", number: 7, logo: dark.url))
        let twin = madeBox(for: channel("Harbor News HD", number: 8, logo: dark.url))
        let (view, twinView) = try (logoView(in: box), logoView(in: twin))
        await eventually { dark.server.asked > 0 }
        XCTAssertEqual(dark.server.asked, 1, "premise: the logo is being downloaded")
        try await Task.sleep(for: .milliseconds(300))   // both rows wait for that one download by now
        XCTAssertNil(view.image, "premise: and is held back")

        box.prepareForReuse()
        box.configure(channel("Northfield", number: 9, logo: light.url), transparent: true)
        await eventually { view.tile == .charcoal }
        let second = try XCTUnwrap(view.image, "premise: the next channel's logo came")
        XCTAssertEqual(view.tile, .charcoal, "premise: with its tile")

        dark.server.release()
        await eventually { twinView.tile == .pearl }
        XCTAssertEqual(twinView.tile, .pearl, "premise: the first logo came, to the row that still shows its channel")
        let stayed = await stays { view.image === second && view.tile == .charcoal }
        XCTAssertTrue(stayed, "the box shows the channel it has now, and never the one before")
        XCTAssertEqual(dark.server.asked, 1, "premise: by the one download that the box's own load waited for too")
        withExtendedLifetime(twin) {}
    }

    /// The same while a tile is being chosen. The picture has come, the box is handed on before the
    /// choice is back, and neither the picture nor its tile is shown on the box.
    func test_aTileChosenAfterItsBoxWasHandedOn_isNotShown() async throws {
        let dark = try await served(png([(mark, .black)]))
        let light = try await served(png([(mark, .white)]))
        // The first choice that is made is kept from coming back until the test lets it go.
        let gate = DispatchSemaphore(value: 0)
        let waiting = OSAllocatedUnfairLock<UIImage?>(initialState: nil)
        RemediaLogoTile.whenChosen.withLock {
            $0 = { picture in
                let isFirst = waiting.withLock { held -> Bool in
                    guard held == nil else { return false }
                    held = picture
                    return true
                }
                if isFirst { _ = gate.wait(timeout: .now() + .seconds(8)) }
            }
        }
        addTeardownBlock { RemediaLogoTile.whenChosen.withLock { $0 = nil } }
        addTeardownBlock { _ = gate.signal() }

        let box = madeBox(for: channel("Harbor News", number: 7, logo: dark.url))
        let view = try logoView(in: box)
        await eventually { waiting.withLock { $0 != nil } }
        let first = try XCTUnwrap(waiting.withLock { $0 }, "premise: the first logo came, and its tile is being chosen")
        XCTAssertTrue(ImageCacheManager.shared.cachedImage(for: dark.url, quality: .logo) === first, "premise: it is the first channel's logo")
        XCTAssertNil(view.image, "premise: nothing is shown before the choice is back")

        box.prepareForReuse()
        box.configure(channel("Northfield", number: 8, logo: light.url), transparent: true)
        await eventually { view.tile == .charcoal }
        let second = try XCTUnwrap(view.image, "premise: the next channel's logo came")
        XCTAssertEqual(view.tile, .charcoal, "premise: with its tile")

        _ = gate.signal()   // the first choice comes back, to a box that has been handed on
        let stayed = await stays { view.image === second && view.tile == .charcoal }
        XCTAssertTrue(stayed, "the box shows the channel it has now, and never the one before")
        XCTAssertEqual(RemediaLogoTile.kept(with: first), .pearl, "premise: the first logo's tile was chosen")
    }

    /// The Guide's own grid, scrolled and drawn again: every box on screen has its own channel's tile,
    /// or none while its logo is on its way, and never the tile of the channel the box had before.
    func test_theGuideScrolledAndDrawnAgain_givesEachBoxItsOwnChannelsTile() async throws {
        let dark = try await served(png([(mark, .black)]))
        let light = try await served(png([(mark, .white)]))
        let badge = try await served(png([(whole, .red), (mark, .white)]))
        let tiles: [URL: RemediaLogoTile] = [dark.url: .pearl, light.url: .charcoal, badge.url: .own]
        let logos: [URL?] = [dark.url, light.url, badge.url, nil]
        let lineup = (0..<24).map { channel("Channel \($0)", number: ChannelNumber(major: 100 + $0), logo: logos[$0 % 4]) }
        let grid = try await gridOnScreen(lineup)

        /// The boxes on screen, each with the channel it is for.
        func boxes() -> [(box: ChannelColumnView, channel: UnifiedChannel)] {
            grid.indexPathsForVisibleSupplementaryElements(ofKind: EPGLayout.kindChannel).compactMap { path in
                guard let box = grid.supplementaryView(forElementKind: EPGLayout.kindChannel, at: path) as? ChannelColumnView,
                      lineup.indices.contains(path.section) else { return nil }
                return (box: box, channel: lineup[path.section])
            }
        }
        /// Each box on screen that is not as its channel wants it. A box whose logo is on its way has
        /// no tile, which is as it should be at once and is not once the Guide has settled.
        func wrong(settled: Bool) -> [String] {
            boxes().compactMap { box, channel in
                guard let logo = views(in: box).compactMap({ $0 as? RemediaChannelLogoView }).first else {
                    return "\(channel.name): its logo is not the view that lays a tile"
                }
                let own = channel.logoURL.flatMap { tiles[$0] }
                let onItsWay = logo.image == nil && channel.logoURL != nil
                if logo.tile == own, !(settled && onItsWay) { return nil }
                if logo.tile == nil, !settled { return nil }
                return "\(channel.name) has \(String(describing: logo.tile)), and its own is \(String(describing: own))"
            }
        }
        /// Which channels each box has been for.
        var handed: [ObjectIdentifier: Set<String>] = [:]
        func note() {
            for (box, channel) in boxes() { handed[ObjectIdentifier(box), default: []].insert(channel.id) }
        }

        await eventually { boxes().count >= 4 && wrong(settled: true).isEmpty }
        XCTAssertGreaterThanOrEqual(boxes().count, 4, "premise: the column's boxes are on screen")
        XCTAssertEqual(boxes().first?.box.bounds.size, boxSize, "premise: a box of the grid is the size these tests make one at")
        XCTAssertEqual(wrong(settled: true), [], "at rest")
        note()

        let rest = grid.contentOffset
        let end = grid.contentSize.height + grid.contentInset.bottom - grid.bounds.height
        XCTAssertGreaterThan(end, rest.y + 1000, "premise: the lineup is much longer than the screen")
        for y in [end / 2, end, rest.y, end] {   // down, to the end, back to the top, and to the end again
            grid.setContentOffset(CGPoint(x: rest.x, y: y), animated: false)
            grid.layoutIfNeeded()
            XCTAssertEqual(wrong(settled: false), [], "at once, scrolled to \(y)")
            await eventually { wrong(settled: true).isEmpty }
            XCTAssertEqual(wrong(settled: true), [], "scrolled to \(y)")
            note()
        }
        XCTAssertTrue(handed.values.contains { $0.count > 1 }, "premise: a box was handed on from one channel to another")

        grid.reloadData()
        grid.layoutIfNeeded()
        XCTAssertGreaterThanOrEqual(boxes().count, 4, "premise: the column's boxes are on screen again")
        XCTAssertEqual(wrong(settled: false), [], "at once, drawn again")
        await eventually { wrong(settled: true).isEmpty }
        XCTAssertEqual(wrong(settled: true), [], "drawn again")

        // Every logo on screen is held in memory now, its tile chosen. A guide change draws the Guide
        // again, and each logo is there in that same pass with its tile: nothing blinks.
        grid.reloadData()
        grid.layoutIfNeeded()
        XCTAssertGreaterThanOrEqual(boxes().count, 4, "premise: the column's boxes are on screen once more")
        XCTAssertEqual(wrong(settled: true), [], "drawn again with its logos in memory: each in the same pass, with its tile")
    }

    // MARK: - What the tests read

    private func renderer(_ size: CGSize) -> UIGraphicsImageRenderer {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format)
    }

    /// A picture with `inks` filled on a clear ground.
    private func picture(_ inks: [(CGRect, UIColor)], size: CGSize = CGSize(width: 100, height: 100)) -> UIImage {
        renderer(size).image { context in
            for (rect, colour) in inks {
                colour.setFill()
                context.fill(rect)
            }
        }
    }

    /// The same as a file a channel's logo address serves.
    private func png(_ inks: [(CGRect, UIColor)]) -> Data {
        renderer(CGSize(width: 100, height: 100)).pngData { context in
            for (rect, colour) in inks {
                colour.setFill()
                context.fill(rect)
            }
        }
    }

    /// The tile the rule chooses for a picture of `inks`.
    private func tile(_ inks: [(CGRect, UIColor)], size: CGSize = CGSize(width: 100, height: 100)) -> RemediaLogoTile? {
        picture(inks, size: size).cgImage.map(RemediaLogoTile.tile(for:))
    }

    /// How well `ink` reads on `ground`: (lighter + 0.05) / (darker + 0.05) of their two luminances,
    /// worked out here and not by the app's own arithmetic.
    private func contrast(_ ink: UIColor, _ ground: UIColor) -> Double {
        func luminance(_ colour: UIColor) -> Double {
            var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0
            _ = colour.getRed(&red, green: &green, blue: &blue, alpha: nil)
            func light(_ part: CGFloat) -> Double {
                part <= 0.04045 ? Double(part) / 12.92 : pow((Double(part) + 0.055) / 1.055, 2.4)
            }
            return 0.2126 * light(red) + 0.7152 * light(green) + 0.0722 * light(blue)
        }
        let (one, other) = (luminance(ink), luminance(ground))
        return (max(one, other) + 0.05) / (min(one, other) + 0.05)
    }

    /// Hears, on the thread that chose it, each picture a tile is chosen for until the test ends.
    private func watchChoices() -> OSAllocatedUnfairLock<[(picture: UIImage, onMain: Bool)]> {
        let chosen = OSAllocatedUnfairLock<[(picture: UIImage, onMain: Bool)]>(initialState: [])
        RemediaLogoTile.whenChosen.withLock { $0 = { picture in chosen.withLock { $0.append((picture, Thread.isMainThread)) } } }
        addTeardownBlock { RemediaLogoTile.whenChosen.withLock { $0 = nil } }
        return chosen
    }

    /// A stand-in on this Mac's loopback address that sends `file` under an address of its own: as
    /// it is asked, or with `held` not before it is released.
    private func served(_ file: Data, held: Bool = false) async throws -> (url: URL, server: HeldPictures) {
        let server = try HeldPictures(picture: file)
        addTeardownBlock { server.release() }
        if !held { server.release() }
        let address = try await server.address()
        return (try XCTUnwrap(URL(string: address)), server)
    }

    private func channel(_ name: String, number: ChannelNumber? = nil, logo: URL?) -> UnifiedChannel {
        UnifiedChannel(id: name, sourceType: .genericM3U, sourceId: "made-up", channelNumber: number, name: name, logoURL: logo)
    }

    /// The size the grid gives a box of its channel column: a row's height, less the gap above it and below it.
    private var boxSize: CGSize {
        CGSize(width: EPGTheme.channelColumnWidth, height: EPGTheme.rowHeight - EPGTheme.cellSpacing * 2)
    }

    /// A box of the Guide's channel column for `channel`, made and laid out at that size.
    private func madeBox(for channel: UnifiedChannel) -> ChannelColumnView {
        let box = ChannelColumnView(frame: CGRect(origin: .zero, size: boxSize))
        box.configure(channel, transparent: true)
        box.layoutIfNeeded()
        return box
    }

    /// The Guide's grid on screen with `lineup`, as the Guide's page hands it over: see-through, under
    /// the header and the pills, its guide arriving after its channels, one programme for each channel.
    /// Its window is shown and is not made key: nothing here is about focus.
    private func gridOnScreen(_ lineup: [UnifiedChannel]) async throws -> UICollectionView {
        let start = Date(timeIntervalSince1970: 1_794_000_600)
        func guide(_ programmes: [String: [UnifiedProgram]], written: Int) -> EPGGuide {
            EPGGuide(channels: lineup, programsByChannel: programmes, timelineStart: start, totalMinutes: 720,
                     now: start.addingTimeInterval(600), categoryTitles: [], selectedCategory: nil, onCategorySelect: { _ in },
                     onFocus: { _, _ in }, onSelect: { _, _ in }, topInset: EPGTheme.infoBarHeight + EPGTheme.categoryBarHeight,
                     remediaGuideWritten: written)
        }
        let page = UIHostingController(rootView: guide([:], written: 1))
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        window.rootViewController = page
        window.isHidden = false
        addTeardownBlock { @MainActor in window.isHidden = true }
        func found() -> UICollectionView? {
            views(in: page.view).compactMap { $0 as? UICollectionView }.first { $0.delegate is EPGGuide.Coordinator }
        }
        await eventually { found()?.numberOfSections == lineup.count }
        let grid = try XCTUnwrap(found(), "premise: the Guide's grid is on screen")
        let programmes = Dictionary(uniqueKeysWithValues: lineup.map { row in
            (row.id, [UnifiedProgram(id: row.id, channelId: row.id, title: "On now", startTime: start,
                                     endTime: start.addingTimeInterval(12 * 3600))])
        })
        page.rootView = guide(programmes, written: 2)
        await eventually { grid.numberOfSections == lineup.count && grid.numberOfItems(inSection: 0) == 1 }
        grid.layoutIfNeeded()
        XCTAssertEqual(grid.numberOfSections, lineup.count, "premise: the Guide lists its channels")
        XCTAssertEqual(grid.numberOfItems(inSection: 0), 1, "premise: and its guide has come")
        return grid
    }

    private func views(in view: UIView) -> [UIView] { [view] + view.subviews.flatMap(views(in:)) }

    private func logoView(in box: ChannelColumnView) throws -> RemediaChannelLogoView {
        try XCTUnwrap(views(in: box).compactMap { $0 as? RemediaChannelLogoView }.first, "the box's logo is the view that lays a tile")
    }

    private func label(_ text: String, in box: UIView) -> UILabel? {
        views(in: box).compactMap { $0 as? UILabel }.first { $0.text == text }
    }

    /// Waits by the clock, eight seconds at most, for `arrived`.
    private func eventually(_ arrived: () -> Bool) async {
        let deadline = ContinuousClock.now + .seconds(8)
        while !arrived(), ContinuousClock.now < deadline { try? await Task.sleep(for: .milliseconds(10)) }
    }

    /// Whether `holds` is so for half a second by the clock, asked every ten milliseconds, and at its end.
    private func stays(_ holds: () -> Bool) async -> Bool {
        let deadline = ContinuousClock.now + .milliseconds(500)
        var stayed = true
        while ContinuousClock.now < deadline {
            if !holds() { stayed = false }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return stayed && holds()
    }
}
