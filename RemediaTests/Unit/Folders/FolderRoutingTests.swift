// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2025-2026 Bain Gurley

import XCTest
@testable import Remedia

final class FolderRoutingTests: XCTestCase {
    private func jellyfin(_ collectionType: String?, _ content: HomeVideosContent = .videos) -> MediaLibrary? {
        let type = collectionType.map { #""CollectionType":"\#($0)","# } ?? ""
        let view: JFItem = JellyfinFixtures.decode(#"{"Id":"v","Name":"V",\#(type)"Type":"CollectionFolder"}"#)
        return JellyfinMediaMapper.library(view, providerID: "jf", homeVideos: content)
    }

    func test_jellyfinMixed_browsesByFolder() {
        let library = jellyfin(nil)
        XCTAssertEqual(library?.kind, .mixed)
        XCTAssertEqual(library?.browsesByFolder, true)
        XCTAssertEqual(jellyfin("movies")?.browsesByFolder, false)
    }

    func test_jellyfinHomeVideos_withVideos_browsesByFolder() {
        let library = jellyfin("homevideos", .videos)
        XCTAssertEqual(library?.kind, .mixed)
        XCTAssertEqual(library?.browsesByFolder, true)
    }

    func test_jellyfinHomeVideos_photosOnly_isPhotos() {
        let library = jellyfin("homevideos", .photosOnly)
        XCTAssertEqual(library?.kind, .photos)
        XCTAssertEqual(library?.browsesByFolder, false)
    }
}
