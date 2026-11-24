// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2025-2026 Bain Gurley

//
//  TitleRolePersonDecodeTests.swift
//  RemediaTests
//

import XCTest
@testable import Remedia

final class TitleRolePersonDecodeTests: XCTestCase {
    func test_decodesTagKeyAndFilter() throws {
        let json = """
        { "tag": "Jon Hamm", "role": "Don Draper",
          "thumb": "https://image.tmdb.org/t/p/w185/abc.jpg",
          "tagKey": "5d776831151a60001f24a6b1", "filter": "actor=49" }
        """.data(using: .utf8)!
        let role = try JSONDecoder().decode(TitleRole.self, from: json)
        XCTAssertEqual(role.tagKey, "5d776831151a60001f24a6b1")
        XCTAssertEqual(role.filter, "actor=49")
        XCTAssertEqual(role.originActorId, "49")
    }

    func test_missingFieldsDecodeNil() throws {
        let json = #"{ "tag": "Nobody" }"#.data(using: .utf8)!
        let role = try JSONDecoder().decode(TitleRole.self, from: json)
        XCTAssertNil(role.tagKey)
        XCTAssertNil(role.originActorId)
    }

    func test_directorDecodesTagKeyAndFilter() throws {
        let json = """
        { "tag": "Greta Gerwig", "thumb": "https://image.tmdb.org/t/p/w185/g.jpg",
          "tagKey": "5d77683254f42c001f8c3a1d", "filter": "director=77" }
        """.data(using: .utf8)!
        let crew = try JSONDecoder().decode(TitleCrewMember.self, from: json)
        XCTAssertEqual(crew.tagKey, "5d77683254f42c001f8c3a1d")
        XCTAssertEqual(crew.originTagId, "77")
    }
}
