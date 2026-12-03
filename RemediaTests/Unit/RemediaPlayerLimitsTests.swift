// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaPlayerLimitsTests.swift
//  RemediaTests
//
//  What the player takes from outside is held to sizes it can carry: a content filter's list and
//  a title's subtitle file, a server's trickplay numbers and sheets, and the fonts a subtitle
//  file carries into libass.
//

import ImageIO
import UniformTypeIdentifiers
import XCTest
@testable import Remedia

@MainActor
final class RemediaPlayerLimitsTests: XCTestCase {

    override func tearDown() {
        MockURLProtocol.reset()
        super.tearDown()
    }

    // MARK: - Content filter downloads

    private func mockSession() -> URLSessionConfiguration {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockURLProtocol.self]
        return config
    }

    func test_aFilterListOrSubtitleFile_overTheLimit_isNotRead() async {
        let url = URL(string: "https://lists.example.com/film.edl")!
        MockURLProtocol.mockData(url: url, data: Data(repeating: 0x41, count: 4096), contentType: "text/plain")
        guard case .failed = await ContentFilterSources.fetchText(url, limit: 1024, configuration: mockSession()) else {
            return XCTFail("a body over the limit is not read")
        }
    }

    func test_aFilterListOrSubtitleFile_underTheLimit_isRead() async {
        let url = URL(string: "https://lists.example.com/film.edl")!
        MockURLProtocol.mockData(url: url, data: Data("1.0\t2.0\t1\n".utf8), contentType: "text/plain")
        guard case .body(let text) = await ContentFilterSources.fetchText(url, limit: 1024, configuration: mockSession()) else {
            return XCTFail("a small body is read")
        }
        XCTAssertEqual(text, "1.0\t2.0\t1\n")
    }

    func test_aMissingFilterList_isStillMissing() async {
        let url = URL(string: "https://lists.example.com/none.edl")!
        MockURLProtocol.mockData(url: url, data: Data(), statusCode: 404, contentType: "text/plain")
        guard case .missing = await ContentFilterSources.fetchText(url, limit: 1024, configuration: mockSession()) else {
            return XCTFail("a 404 is still a missing file")
        }
    }

    // MARK: - Trickplay numbers

    private func info(width: Int = 320, height: Int = 180, tileWidth: Int = 10, tileHeight: Int = 10,
                      count: Int = 500, interval: Int = 10_000) -> JFTrickplayInfo {
        JFTrickplayInfo(width: width, height: height, tileWidth: tileWidth, tileHeight: tileHeight,
                        thumbnailCount: count, interval: interval)
    }

    func test_trickplay_asAServerCutsIt_isUsable() {
        XCTAssertTrue(info().isUsable)
        XCTAssertTrue(info(width: 1920, height: 1080, tileWidth: 4, tileHeight: 4).isUsable)
    }

    func test_trickplay_withNumbersNoServerCuts_isNotUsable() {
        XCTAssertFalse(info(width: .max).isUsable)
        XCTAssertFalse(info(height: .max).isUsable)
        XCTAssertFalse(info(tileWidth: .max, tileHeight: .max).isUsable, "tiles a sheet that overflows")
        XCTAssertFalse(info(tileWidth: 1 << 32, tileHeight: 1 << 32).isUsable)
        XCTAssertFalse(info(width: 4096, tileWidth: 100).isUsable, "a sheet wider than any picture is drawn")
        XCTAssertFalse(info(width: 4096, height: 4096, tileWidth: 4, tileHeight: 4).isUsable,
                       "a sheet of more pixels than a sheet is decoded at")
        XCTAssertFalse(info(count: .max).isUsable)
        XCTAssertFalse(info(interval: .max).isUsable)
    }

    func test_trickplay_locate_takesAnyTime() {
        let spot = info()
        for seconds in [Double.nan, .infinity, -.infinity, 1e300, -1e300, Double(Int.max)] {
            let place = spot.locate(seconds)
            XCTAssertGreaterThanOrEqual(place.sheet, 0)
            XCTAssertLessThan(place.sheet, 5)
        }
        XCTAssertEqual(spot.locate(.infinity).sheet, 4, "past the end is the last picture")
    }

    // MARK: - Trickplay sheets

    nonisolated private static func jpeg(width: Int, height: Int) -> Data {
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        context.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let data = NSMutableData()
        let destination = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(destination, context.makeImage()!, nil)
        CGImageDestinationFinalize(destination)
        return data as Data
    }

    func test_aSheetLargerThanTheServerSaid_isNotDecoded() async {
        // 3 x 2 tiles of 4 x 3 px: a sheet is 12 x 6.
        let small = JFTrickplayInfo(width: 4, height: 3, tileWidth: 3, tileHeight: 2, thumbnailCount: 6, interval: 10_000)
        let sheets = RemediaTrickplaySheets(info: small) { _ in Self.jpeg(width: 1200, height: 600) }
        let picture = await sheets.image(at: 5)
        XCTAssertNil(picture)
    }

    func test_aSheetAsTheServerSaid_isCropped() async {
        let small = JFTrickplayInfo(width: 4, height: 3, tileWidth: 3, tileHeight: 2, thumbnailCount: 6, interval: 10_000)
        let sheets = RemediaTrickplaySheets(info: small) { _ in Self.jpeg(width: 12, height: 6) }
        let picture = await sheets.image(at: 5)
        XCTAssertEqual(picture?.width, 4)
        XCTAssertEqual(picture?.height, 3)
    }

    // MARK: - Fonts for libass

    private func font(_ name: String, bytes: Int) -> LibassRenderer.Font {
        LibassRenderer.Font(name: name, data: Data(count: bytes))
    }

    func test_fonts_asAFileCarriesThem_areAllHandedOn() {
        let fonts = (0..<40).map { font("f\($0).ttf", bytes: 2 << 20) }
        XCTAssertEqual(LibassRenderer.capped(fonts).map(\.name), fonts.map(\.name))
    }

    func test_fonts_pastTheCount_areLeftOut() {
        let fonts = (0..<(LibassRenderer.fontCount + 50)).map { font("f\($0).ttf", bytes: 16) }
        let kept = LibassRenderer.capped(fonts)
        XCTAssertEqual(kept.count, LibassRenderer.fontCount)
        XCTAssertEqual(kept.first?.name, "f0.ttf", "in the file's order")
    }

    func test_fonts_pastTheBytes_areLeftOut_andSmallerOnesAfterStillCome() {
        // Fonts as large as one may be, up to 10 bytes short of the total.
        let one = LibassRenderer.oneFontBytes
        let count = LibassRenderer.fontBytes / one
        var fonts = (0..<count).map { font("big\($0).ttf", bytes: $0 == count - 1 ? one - 10 : one) }
        fonts += [font("next.ttf", bytes: 100), font("small.ttf", bytes: 10)]
        let kept = LibassRenderer.capped(fonts).map(\.name)
        XCTAssertEqual(kept, fonts.prefix(count).map(\.name) + ["small.ttf"])
    }

    func test_aFontLargerThanOneFontMayBe_isLeftOut() {
        let huge = font("huge.ttf", bytes: LibassRenderer.oneFontBytes + 1)
        XCTAssertTrue(LibassRenderer.capped([huge]).isEmpty)
    }
}
