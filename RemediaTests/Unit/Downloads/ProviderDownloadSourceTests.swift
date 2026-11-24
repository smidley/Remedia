// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2025-2026 Bain Gurley

import XCTest
@testable import Remedia

/// The request Jellyfin wants for its original file, measured on Jellyfin 12.1: the file comes only
/// with the Authorization header (api_key answers 401); it answers no HEAD, honors Range, and a user
/// with downloading off gets 403.
@MainActor
final class ProviderDownloadSourceTests: XCTestCase {
    private let jelly = FakeJellyfinServer()

    private func jellyfin() -> JellyfinProvider {
        JellyfinProvider(serverID: "srv", displayName: "NAS", userID: "user-1",
                         client: JellyfinClient(baseURL: JellyfinFixtures.baseURL, token: "jf-token", transport: jelly.transport))
    }

    private func ref(_ kind: String, _ id: String) -> MediaItemRef { MediaItemRef(providerID: "\(kind):srv", itemID: id) }

    // MARK: - Jellyfin

    func test_jellyfin_sourceIsTheDownloadRouteWithTheHeaderAndNoKeyInTheURL() async throws {
        let source = try await jellyfin().downloadSource(for: ref("jellyfin", "m1"), sourceID: nil)
        XCTAssertEqual(source.url.path, "/Items/m1/Download")
        XCTAssertNil(source.url.query)
        let header = try XCTUnwrap(source.headers["Authorization"])
        XCTAssertTrue(header.hasPrefix("MediaBrowser "))
        XCTAssertTrue(header.contains(#"Token="jf-token""#))
        XCTAssertFalse(source.url.absoluteString.contains("jf-token"))
        XCTAssertEqual(source.request.value(forHTTPHeaderField: "Authorization"), header)
        XCTAssertEqual(source.request.httpMethod, "GET")
    }

    func test_jellyfin_aChosenVersionIsItsOwnItem() async throws {
        let source = try await jellyfin().downloadSource(for: ref("jellyfin", "m1"), sourceID: "m1-4k")
        XCTAssertEqual(source.url.path, "/Items/m1-4k/Download")
    }

    func test_jellyfin_canDownload_followsThePolicyFlag() async {
        jelly.respond("/Users/Me", body: #"{"Policy":{"IsAdministrator":false,"EnableContentDownloading":true}}"#)
        let allowed = try? await jellyfin().canDownloadMedia()
        XCTAssertEqual(allowed, true)
    }

    func test_jellyfin_canDownload_falseWhenTheFlagIsOff() async {
        jelly.respond("/Users/Me", body: #"{"Policy":{"IsAdministrator":false,"EnableContentDownloading":false}}"#)
        let allowed = try? await jellyfin().canDownloadMedia()
        XCTAssertEqual(allowed, false)
    }

    func test_jellyfin_canDownload_anAdministratorPasses() async {
        jelly.respond("/Users/Me", body: #"{"Policy":{"IsAdministrator":true,"EnableContentDownloading":false}}"#)
        let allowed = try? await jellyfin().canDownloadMedia()
        XCTAssertEqual(allowed, true)
    }

    func test_jellyfin_canDownload_unreadablePolicyThrowsAndIsNotRemembered() async throws {
        let provider = jellyfin()
        do {
            _ = try await provider.canDownloadMedia()
            XCTFail("an unread policy is not an answer")
        } catch MediaProviderError.unreachable {
        } catch {
            XCTFail("\(error)")
        }
        jelly.respond("/Users/Me", body: #"{"Policy":{"IsAdministrator":false,"EnableContentDownloading":true}}"#)
        let second = try await provider.canDownloadMedia()
        XCTAssertTrue(second)
    }

    // MARK: - The default

    func test_aProviderThatAdoptsNothingCannotDownload() async {
        let stub = StubMediaProvider()
        let allowed = try? await stub.canDownloadMedia()
        XCTAssertEqual(allowed, false)
        do {
            _ = try await stub.downloadSource(for: ref("stub", "1"), sourceID: nil)
            XCTFail("unsupported")
        } catch is MediaProviderError {
        } catch {
            XCTFail("\(error)")
        }
    }
}
