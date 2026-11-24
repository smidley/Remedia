// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2025-2026 Bain Gurley

//
//  DeepLinkHandlerDetailTests.swift
//  RemediaTests
//

import XCTest
@testable import Remedia

@MainActor
final class DeepLinkHandlerDetailTests: XCTestCase {

    // MARK: - RemediaLink: one builder, one parser

    func testEveryActionRoundTripsForEveryItemType() throws {
        // The link carries no type, so movie, episode, show and season keys all take the same path.
        let server = "jellyfin:srv"
        for action in [RemediaLink.Action.play, .detail] {
            for ratingKey in ["184065", "241748", "12974", "63657"] {
                for server in [server, nil] {
                    let link = RemediaLink(action, ratingKey: ratingKey, server: server)
                    let url = try XCTUnwrap(link.url)
                    XCTAssertEqual(RemediaLink(url: url), link, url.absoluteString)
                }
            }
        }
    }

    func testOffsetParsesMillisecondsAndRetainsGeneratedValue() throws {
        let generated = try XCTUnwrap(RemediaLink(.play, ratingKey: "1", startOffset: 83.25).url)
        let generatedItems = URLComponents(url: generated, resolvingAgainstBaseURL: false)?.queryItems
        XCTAssertEqual(generatedItems?.first(where: { $0.name == "offset" })?.value, "83250")
        XCTAssertEqual(RemediaLink(url: generated)?.startOffset, 83.25)
        XCTAssertEqual(RemediaLink(url: URL(string: "remedia://play?ratingKey=1&offset=823000")!)?.startOffset, 823)
        XCTAssertEqual(RemediaLink(url: URL(string: "remedia://play?ratingKey=1&offset=0")!)?.startOffset, 0)
        XCTAssertNil(RemediaLink(url: URL(string: "remedia://play?ratingKey=1")!)?.startOffset)
    }

    func testBuiltURLShape() {
        XCTAssertEqual(RemediaLink(.detail, ratingKey: "12345").url?.absoluteString,
                       "remedia://detail?ratingKey=12345")
        XCTAssertEqual(RemediaLink(.play, ratingKey: "1").url?.absoluteString, "remedia://play?ratingKey=1")
    }

    func testInvalidOffsetsKeepTheLinkAndDropTheOffset() {
        for value in ["", "-1", "1.5", "nan", "inf", "9223372036854775808", "not-a-number"] {
            let link = RemediaLink(url: URL(string: "remedia://play?ratingKey=1&offset=\(value)")!)
            XCTAssertEqual(link?.ratingKey, "1", value)
            XCTAssertNil(link?.startOffset, value)
        }
        XCTAssertNil(RemediaLink(.play, ratingKey: "1", startOffset: .infinity).startOffset)
        XCTAssertEqual(RemediaLink(.play, ratingKey: "1", startOffset: 1e300).url?.absoluteString,
                       "remedia://play?ratingKey=1")
    }

    func testOffsetOnlyAppliesToPlayLinks() {
        let detailURL = URL(string: "remedia://detail?ratingKey=1&offset=83250")!
        XCTAssertNil(RemediaLink(url: detailURL)?.startOffset)
        XCTAssertNil(RemediaLink(.detail, ratingKey: "1", startOffset: 83.25).startOffset)
        XCTAssertEqual(RemediaLink(url: URL(string: "remedia://detail?ratingKey=1&offset=not-a-number")!)?.action,
                       .detail)
    }

    func testPathFormMatchesQueryForm() throws {
        for action in ["play", "detail"] {
            let path = try XCTUnwrap(RemediaLink(url: XCTUnwrap(URL(string: "remedia://\(action)/1777"))))
            let query = try XCTUnwrap(RemediaLink(url: XCTUnwrap(URL(string: "remedia://\(action)?ratingKey=1777"))))
            XCTAssertEqual(path, query)
            XCTAssertEqual(path.ratingKey, "1777")
        }
        let trailing = RemediaLink(url: URL(string: "remedia://play/1777/")!)
        XCTAssertEqual(trailing?.ratingKey, "1777")
        let withServer = RemediaLink(url: URL(string: "remedia://detail/5?server=abc")!)
        XCTAssertEqual(withServer, RemediaLink(.detail, ratingKey: "5", server: "abc"))
    }

    func testQueryWinsOverPath() {
        XCTAssertEqual(RemediaLink(url: URL(string: "remedia://play/1?ratingKey=2")!)?.ratingKey, "2")
    }

    func testBadLinksAreRejected() {
        for s in ["remedia://play", "remedia://play/", "remedia://play?ratingKey=", "remedia://play/1/2",
                  "remedia://bogus/1", "other://play/1", "remedia:///1777"] {
            XCTAssertNil(RemediaLink(url: URL(string: s)!), s)
        }
    }

    func testServerWithReservedCharactersRoundTrips() throws {
        let link = RemediaLink(.play, ratingKey: "7", server: "https://h:32400/?a=b&c=d e")
        XCTAssertEqual(RemediaLink(url: try XCTUnwrap(link.url)), link)
    }

    func testParserRejectsWhatItCannotResolve() {
        for bad in ["http://play?ratingKey=1", "remedia://open?ratingKey=1",
                    "remedia://play", "remedia://play?ratingKey=", "remedia://detail?server=x"] {
            XCTAssertNil(RemediaLink(url: URL(string: bad)!), bad)
        }
    }

    // MARK: - Hold until ready

    private let server = "jellyfin:srv"

    /// A title of the server, as it answers for `id`.
    private func detail(_ id: String) -> MediaItemDetail {
        MediaItemDetail(item: JellyfinFixtures.mediaItem(id, providerID: server), tagline: nil, genres: [], studios: [],
                        cast: [], directors: [], writers: [], chapters: [], mediaSources: [], trailerURL: nil,
                        contentRating: nil, nextEpisode: nil, collections: [])
    }

    /// A handler whose server has `titles`, or none of its titles when `fails`.
    private func makeHandler(titles: [String] = ["1", "2", "3", "4", "5", "8", "9"],
                             fails: Bool = false) -> (DeepLinkHandler, StubMediaProvider) {
        let stub = StubMediaProvider(id: server, kind: .jellyfin)
        let details = Dictionary(uniqueKeysWithValues: titles.map { ($0, detail($0)) })
        stub.detailResultFor = { ref in
            guard !fails, let found = details[ref.itemID] else { throw MediaProviderError.notFound }
            return found
        }
        let handler = DeepLinkHandler()
        handler.provider = { [server] id in id == server ? stub : nil }
        return (handler, stub)
    }

    func testExplicitStartOffsetSurvivesHeldLinkDelivery() async {
        for startOffset in [83.25, 0] {
            let (handler, _) = makeHandler()
            let link = RemediaLink(.play, ratingKey: "9", server: server, startOffset: startOffset)
            XCTAssertNil(handler.handle(link))
            XCTAssertEqual(handler.heldLink, link)

            handler.isShellReady = true
            for _ in 0..<100 where handler.pendingProviderLink == nil { await Task.yield() }
            XCTAssertEqual(handler.pendingProviderLink?.item.ref.itemID, "9")
            XCTAssertEqual(handler.pendingProviderLink?.action, .play)
            XCTAssertEqual(handler.pendingProviderLink?.startOffset, startOffset)
            XCTAssertNil(handler.heldLink)
        }
    }

    func testKeyThatCouldReshapeTheServerPathIsDropped() {
        let (handler, _) = makeHandler()
        for key in ["../../:/scrobble?key=1", "5/children", "5%2F", "5&x=1"] {
            XCTAssertNil(handler.handle(RemediaLink(.detail, ratingKey: key, server: server)))
            XCTAssertNil(handler.heldLink, key)
        }
    }

    func testOnlyALinkThatNamesAKnownServerKindIsKept() {
        let (handler, _) = makeHandler()
        XCTAssertEqual(handler.providerID(of: RemediaLink(.detail, ratingKey: "1", server: server)), server)
        XCTAssertNil(handler.providerID(of: RemediaLink(.detail, ratingKey: "1", server: "unknown:srv")))
        XCTAssertNil(handler.providerID(of: RemediaLink(.detail, ratingKey: "1")))

        handler.handle(RemediaLink(.detail, ratingKey: "1", server: server))
        XCTAssertEqual(handler.heldLink?.ratingKey, "1")
        handler.dropHeldLink()
        handler.handle(RemediaLink(.detail, ratingKey: "2", server: "unknown:srv"))
        XCTAssertNil(handler.heldLink)
        handler.handle(RemediaLink(.detail, ratingKey: "2"))
        XCTAssertNil(handler.heldLink, "a link that names no server is dropped")
    }

    func testLinkBeforeShellReadyIsHeldThenDelivered() async {
        let (handler, _) = makeHandler()
        XCTAssertNil(handler.handle(RemediaLink(.detail, ratingKey: "5", server: server)))
        XCTAssertEqual(handler.heldLink?.ratingKey, "5")
        XCTAssertNil(handler.pendingProviderLink)

        handler.isShellReady = true   // didSet delivers
        XCTAssertNil(handler.heldLink)
        for _ in 0..<100 where handler.pendingProviderLink == nil { await Task.yield() }
        XCTAssertEqual(handler.pendingProviderLink?.item.ref.itemID, "5")
        XCTAssertEqual(handler.pendingProviderLink?.action, .detail)
        XCTAssertNil(handler.pendingProviderLink?.startOffset)
    }

    func testNewerLinkReplacesHeldOne() async {
        let (handler, _) = makeHandler()
        handler.handle(RemediaLink(.play, ratingKey: "1", server: server))
        handler.handle(RemediaLink(.detail, ratingKey: "2", server: server))
        handler.isShellReady = true
        for _ in 0..<100 where handler.pendingProviderLink == nil { await Task.yield() }
        XCTAssertEqual(handler.pendingProviderLink?.item.ref.itemID, "2")
        XCTAssertEqual(handler.pendingProviderLink?.action, .detail)
    }

    func testProfilePromptDuringFetchHoldsLinkForTheNextProfile() async {
        let (handler, stub) = makeHandler()
        var asked = 0
        handler.provider = { [unowned handler, server] id in
            asked += 1
            if asked == 1 { handler.isShellReady = false }   // Who's Watching came up while the title was fetched
            return id == server ? stub : nil
        }
        handler.isShellReady = true
        await handler.handle(RemediaLink(.detail, ratingKey: "3", server: server))?.value
        XCTAssertNil(handler.pendingProviderLink, "must not open under the profile being left")
        XCTAssertEqual(handler.heldLink?.ratingKey, "3")

        handler.isShellReady = true
        for _ in 0..<100 where handler.pendingProviderLink == nil { await Task.yield() }
        XCTAssertEqual(handler.pendingProviderLink?.item.ref.itemID, "3")
    }

    func testSignOutDropsTheHeldLink() async {
        let (handler, _) = makeHandler()
        handler.handle(RemediaLink(.play, ratingKey: "8", server: server))   // held until the shell is ready
        handler.dropHeldLink()
        handler.isShellReady = true
        for _ in 0..<20 { await Task.yield() }
        XCTAssertNil(handler.pendingProviderLink)
    }

    func testAFetchThatFailsDropsTheLink() async {
        let (handler, _) = makeHandler(fails: true)
        handler.isShellReady = true
        await handler.handle(RemediaLink(.play, ratingKey: "4", server: server))?.value
        XCTAssertNil(handler.pendingProviderLink)
        XCTAssertNil(handler.heldLink)
    }
}
