// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import XCTest
@testable import Remedia

/// Saved data as the builds up to 20 write it, read back by today's code. Every read of these is
/// a `try?`, so a renamed field or key signs people out, forgets a PIN or empties a list with no
/// word from the compiler: this file is what says so. Each value is read back and checked, and
/// written again to the same keys. The JSON is the shape the app writes, with made-up values.
@MainActor
final class RemediaSavedDataTests: XCTestCase {

    private let server = "jellyfin:a1b2c3d4e5f60718"

    // MARK: - The Jellyfin sign-in and the saved users

    private let account = """
    {"serverURL":"http://192.168.1.100:8096","serverID":"a1b2c3d4e5f60718","serverName":"Home Server",
     "userID":"0f1e2d3c4b5a6978","userName":"alex"}
    """

    func test_theJellyfinSignIn_asSaved_isReadBack() throws {
        let read = try sameKeys(JellyfinSession.Account.self, account)
        XCTAssertEqual(read.serverURL, URL(string: "http://192.168.1.100:8096"))
        XCTAssertEqual(read.serverID, "a1b2c3d4e5f60718")
        XCTAssertEqual(read.serverName, "Home Server")
        XCTAssertEqual(read.userID, "0f1e2d3c4b5a6978")
        XCTAssertEqual(read.userName, "alex")
        XCTAssertEqual(read.providerID, server)
        XCTAssertEqual(JellyfinSession.accountKey, "jellyfinAccount")
    }

    func test_theSavedUsers_theirPicturesAndLimits_asSaved_areReadBack() throws {
        let profiles = """
        [{"account":\(account),"pictureTag":"c0ffee11","picture":"0001-space-alien","sentPictureTag":"c0ffee11",
          "limits":{"blockUnrated":[],"blockedTags":[],"allowedTags":[],"allLibraries":true,"hasSchedule":false,
                    "isAdministrator":true,"isRead":true}},
         {"account":{"serverURL":"http://192.168.1.100:8096","serverID":"a1b2c3d4e5f60718","serverName":"Home Server",
                     "userID":"8a7b6c5d4e3f2a1b","userName":"mia"},
          "unsentPicture":{"name":"0012-sea-turtle","replacing":"beef0042"},
          "limits":{"maxScore":13,"maxSubScore":0,"blockUnrated":["Movie","Series"],"blockedTags":["horror"],
                    "allowedTags":["family"],"allLibraries":false,"hasSchedule":true,"isAdministrator":false,"isRead":true}}]
        """
        let read = try sameKeys([RemediaProfiles.Profile].self, profiles)
        XCTAssertEqual(read.map(\.id), ["0f1e2d3c4b5a6978", "8a7b6c5d4e3f2a1b"])
        XCTAssertEqual(read[0].picture, "0001-space-alien")
        XCTAssertEqual(read[0].pictureTag, "c0ffee11")
        XCTAssertEqual(read[0].sentPictureTag, "c0ffee11")
        XCTAssertEqual(read[0].limits.isAdministrator, true)
        XCTAssertEqual(read[0].limits.standing, .free)
        XCTAssertEqual(read[1].account.userName, "mia")
        XCTAssertEqual(read[1].unsentPicture?.name, "0012-sea-turtle")
        XCTAssertEqual(read[1].unsentPicture?.replacing, "beef0042")
        XCTAssertEqual(read[1].limits.maxScore, 13)
        XCTAssertEqual(read[1].limits.maxSubScore, 0)
        XCTAssertEqual(read[1].limits.blockUnrated, ["Movie", "Series"])
        XCTAssertEqual(read[1].limits.blockedTags, ["horror"])
        XCTAssertEqual(read[1].limits.allowedTags, ["family"])
        XCTAssertEqual(read[1].limits.allLibraries, false)
        XCTAssertEqual(read[1].limits.hasSchedule, true)
        XCTAssertEqual(read[1].limits.standing, .limited)
        XCTAssertEqual(RemediaProfiles.key, "remediaProfiles")
        XCTAssertEqual(RemediaProfiles.startKey, "remediaProfilesStartUser")
        XCTAssertEqual(RemediaProfiles.scopeKey, "remediaProfilesScopeUser")
    }

    // MARK: - Live TV, a pinned playlist, Seerr

    func test_theLiveTVSources_asSaved_areReadBack() throws {
        let sources = """
        [{"id":"m3u-9f2c41d0","type":"m3u","name":"Made-up Channels"},
         {"id":"xtream-5b1e","type":"xtream","name":"Panel","baseURL":"http://192.168.1.100:8080",
          "username":"viewer","channelProfile":"2","canRecord":false}]
        """
        let read = try sameKeys([LiveTVDataStore.SourceConfiguration].self, sources)
        XCTAssertEqual(read.map(\.id), ["m3u-9f2c41d0", "xtream-5b1e"])
        XCTAssertEqual(read.map(\.type), ["m3u", "xtream"])
        XCTAssertEqual(read[0].name, "Made-up Channels")
        XCTAssertNil(read[0].m3uURL)
        XCTAssertEqual(read[1].baseURL, "http://192.168.1.100:8080")
        XCTAssertEqual(read[1].username, "viewer")
        XCTAssertEqual(read[1].channelProfile, "2")
        XCTAssertEqual(read[1].canRecord, false)
        XCTAssertEqual(LiveTVDataStore.shared.sourcesKey, "liveTVSourceConfigurations")
    }

    func test_aPinnedPlaylist_asSaved_isReadBack() throws {
        let pins = """
        [{"providerID":"jellyfin:a1b2c3d4e5f60718","playlistID":"77aa88bb","title":"Sunday Films"}]
        """
        let read = try sameKeys([HomePlaylistPins.Pin].self, pins)
        XCTAssertEqual(read.first?.providerID, server)
        XCTAssertEqual(read.first?.playlistID, "77aa88bb")
        XCTAssertEqual(read.first?.title, "Sunday Films")
    }

    func test_theSeerrConnection_asSaved_isReadBack() throws {
        let seerr = """
        {"serverURL":"http://192.168.1.100:5055","userName":"alex","jellyfinProviderID":"jellyfin:a1b2c3d4e5f60718",
         "jellyfinUserID":"0f1e2d3c4b5a6978","permissions":32}
        """
        let read = try sameKeys(RemediaSeerr.Account.self, seerr)
        XCTAssertEqual(read.serverURL, URL(string: "http://192.168.1.100:5055"))
        XCTAssertEqual(read.userName, "alex")
        XCTAssertEqual(read.jellyfinProviderID, server)
        XCTAssertEqual(read.jellyfinUserID, "0f1e2d3c4b5a6978")
        XCTAssertEqual(read.permissions, 32)
        XCTAssertEqual(RemediaSeerr.accountKey, "remediaSeerrAccount")
        XCTAssertEqual(RemediaSeerr.addressKey, "remediaSeerrAddress")
        XCTAssertEqual(RemediaSeerr.cookiesKey, "remedia.seerr.cookies")
    }

    // MARK: - What iCloud carries from another Apple TV

    func test_whatICloudCarries_fromAnotherAppleTVsBuild_isReadBack() throws {
        let signIn = #"{"account":\#(account),"token":"made-up-token"}"#
        let body = try XCTUnwrap(SyncBodies.decode(MediaServerSyncBody<JellyfinSession.Account>.self, Data(signIn.utf8)))
        XCTAssertEqual(body.account.userID, "0f1e2d3c4b5a6978")
        XCTAssertEqual(body.token, "made-up-token")
        XCTAssertEqual(try canonical(SyncBodies.encode(body)), try canonical(Data(signIn.utf8)))

        let source = """
        {"type":"xtream","name":"Panel","baseURL":"http://192.168.1.100:8080","username":"viewer",
         "secret":"made-up-password","m3uURL":"http://192.168.1.100:8080/get.php","epgURL":"http://192.168.1.100:8080/xmltv.php"}
        """
        let live = try XCTUnwrap(SyncBodies.decode(LiveTVSyncBody.self, Data(source.utf8)))
        XCTAssertEqual(live.type, "xtream")
        XCTAssertEqual(live.secret, "made-up-password")
        XCTAssertEqual(live.epgURL, "http://192.168.1.100:8080/xmltv.php")
        XCTAssertEqual(try canonical(SyncBodies.encode(live)), try canonical(Data(source.utf8)))
    }

    // MARK: - Top Shelf and Home's kept copy

    func test_topShelfsItems_asTheAppHandsThemToTheExtension_areReadBack() throws {
        let items = """
        [{"compositeFileName":"card-e1-3f9a.jpeg","imageURL":"http://192.168.1.100:8096/Items/s1/Images/Primary",
          "lastWatched":"2026-11-15T20:30:00Z","logoImageURL":"","progress":0.4,"ratingKey":"e1",
          "serverIdentifier":"jellyfin:a1b2c3d4e5f60718","subtitle":"Harbor Lights","title":"The Long Walk",
          "type":"episode","wideImageURL":"http://192.168.1.100:8096/Items/s1/Images/Backdrop"}]
        """
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = .sortedKeys
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let read = try sameKeys([TopShelfItem].self, items, encoder: encoder, decoder: decoder)
        XCTAssertEqual(read.first?.ratingKey, "e1")
        XCTAssertEqual(read.first?.serverIdentifier, server)
        XCTAssertEqual(read.first?.compositeFileName, "card-e1-3f9a.jpeg")
        XCTAssertEqual(read.first?.subtitle, "Harbor Lights")
        XCTAssertEqual(read.first?.progress, 0.4)
        XCTAssertEqual(read.first?.lastWatched, ISO8601DateFormatter().date(from: "2026-11-15T20:30:00Z"))
    }

    func test_homesKeptCopy_asWritten_isReadBack() throws {
        let item = """
        {"ref":{"providerID":"jellyfin:a1b2c3d4e5f60718","itemID":"e1"},"kind":"episode","title":"The Long Walk",
         "year":2025,"runtime":1500,"parentRef":{"providerID":"jellyfin:a1b2c3d4e5f60718","itemID":"s1s2"},
         "grandparentRef":{"providerID":"jellyfin:a1b2c3d4e5f60718","itemID":"s1"},"seriesTitle":"Harbor Lights",
         "episodeNumber":3,"seasonNumber":2,
         "userState":{"isPlayed":false,"viewOffset":600,"isFavorite":false,"lastViewedAt":785000000},
         "artwork":{"poster":"http://192.168.1.100:8096/Items/e1/Images/Primary",
                    "backdrop":"http://192.168.1.100:8096/Items/s1/Images/Backdrop"},
         "grandparentArtwork":{"logo":"http://192.168.1.100:8096/Items/s1/Images/Logo"},
         "genres":["Drama"],"externalIDs":{"tmdb":"40021","tvdb":"88123"},"identity":["tmdb:40021"],"addedAt":784000000}
        """
        let kept = """
        {"rows":[{"id":"continueWatching","title":"Continue Watching","isContinueWatching":true,"items":[\(item)]},
                 {"id":"recent.lib1","title":"Recently Added in Films","isContinueWatching":false,
                  "hubIdentifier":"recentlyAdded","totalSize":24,"libraryKey":"jellyfin:a1b2c3d4e5f60718/lib1","items":[]}],
         "libraries":[{"id":"lib1","providerID":"jellyfin:a1b2c3d4e5f60718","title":"Films","kind":{"movies":{}},
                       "browsesByFolder":false,"isPinnedToHome":true},
                      {"id":"lib2","providerID":"jellyfin:a1b2c3d4e5f60718","title":"Shows","kind":{"shows":{}},
                       "browsesByFolder":true,"isPinnedToHome":true}]}
        """
        let read = try sameKeys(RemediaHomeKeep.Kept.self, kept)
        XCTAssertEqual(read.rows.map(\.id), ["continueWatching", "recent.lib1"])
        XCTAssertEqual(read.rows[0].isContinueWatching, true)
        XCTAssertEqual(read.rows[1].libraryKey, "jellyfin:a1b2c3d4e5f60718/lib1")
        XCTAssertEqual(read.rows[1].totalSize, 24)
        let episode = try XCTUnwrap(read.rows.first?.items.first)
        XCTAssertEqual(episode.ref, MediaItemRef(providerID: server, itemID: "e1"))
        XCTAssertEqual(episode.kind, .episode)
        XCTAssertEqual(episode.seriesTitle, "Harbor Lights")
        XCTAssertEqual(episode.grandparentRef?.itemID, "s1")
        XCTAssertEqual(episode.userState.viewOffset, 600)
        XCTAssertEqual(episode.userState.lastViewedAt, Date(timeIntervalSinceReferenceDate: 785_000_000))
        XCTAssertEqual(episode.grandparentArtwork?.logo, URL(string: "http://192.168.1.100:8096/Items/s1/Images/Logo"))
        XCTAssertEqual(episode.externalIDs, ["tmdb": "40021", "tvdb": "88123"])
        XCTAssertEqual(episode.addedAt, Date(timeIntervalSinceReferenceDate: 784_000_000))
        XCTAssertEqual(read.mediaLibraries.map(\.title), ["Films", "Shows"])
        XCTAssertEqual(read.mediaLibraries.map(\.kind), [.movies, .shows])
        XCTAssertEqual(read.mediaLibraries.map(\.browsesByFolder), [false, true])
    }

    // MARK: - Links, and the id the server knows this Apple TV by

    func test_aLink_keepsItsQueryNames() throws {
        let link = try XCTUnwrap(RemediaLink(url: XCTUnwrap(URL(string: "remedia://play?ratingKey=e1&server=jellyfin%3Aa1b2&offset=90000"))))
        XCTAssertEqual(link.action, .play)
        XCTAssertEqual(link.ratingKey, "e1")
        XCTAssertEqual(link.server, "jellyfin:a1b2")
        XCTAssertEqual(link.startOffset, 90)
        let detail = try XCTUnwrap(RemediaLink(.detail, ratingKey: "s1", server: "jellyfin:a1b2").url)
        let names = URLComponents(url: detail, resolvingAgainstBaseURL: false)?.queryItems?.map(\.name)
        XCTAssertEqual(detail.scheme, "remedia")
        XCTAssertEqual(detail.host, "detail")
        XCTAssertEqual(names, ["ratingKey", "server"])
    }

    func test_theDeviceIDTheServerKnows_isKeptUnderItsOldKey() {
        XCTAssertFalse(ClientIdentity.clientIdentifier.isEmpty)
        XCTAssertEqual(UserDefaults.standard.string(forKey: OldNames.deviceIDKey), ClientIdentity.clientIdentifier)
    }

    // MARK: -

    /// Reads `json` as `T`, writes it again with `encoder`, and fails unless the two hold the same
    /// keys and values: a field the code reads under another name fails here.
    private func sameKeys<T: Codable>(_ type: T.Type, _ json: String, encoder: JSONEncoder = JSONEncoder(),
                                      decoder: JSONDecoder = JSONDecoder(),
                                      file: StaticString = #filePath, line: UInt = #line) throws -> T {
        let data = Data(json.utf8)
        let value = try decoder.decode(T.self, from: data)
        XCTAssertEqual(try canonical(encoder.encode(value)), try canonical(data),
                       "\(T.self) does not write back what it read", file: file, line: line)
        return value
    }

    private func canonical(_ data: Data) throws -> String {
        let object = try JSONSerialization.jsonObject(with: data)
        let again = try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys, .prettyPrinted])
        return String(decoding: again, as: UTF8.self)
    }
}
