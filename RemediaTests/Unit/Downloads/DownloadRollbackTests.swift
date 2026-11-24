// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2025-2026 Bain Gurley

import XCTest
@testable import Remedia

/// No launch costs anyone their files: the manifest reads back as written, and no launch sweeps files
/// it could not account for.
@MainActor
final class DownloadRollbackTests: XCTestCase {
    private var dir: URL!
    private let created = Date(timeIntervalSince1970: 1_790_000_000)

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("DownloadRollbackTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: dir)
    }

    private func record(_ id: String, provider: String, source: String?, key: String = "971", file: String? = nil) -> DownloadRecord {
        DownloadRecord(
            id: id, providerID: provider, profileID: "1", itemID: key, sourceID: source, partID: source == nil ? nil : 7,
            quality: "original", state: .completed, expectedBytes: 100, receivedBytes: 100, etag: "\"e\"",
            fileName: file ?? "\(id).mkv", posterFileName: "\(id).poster.jpg",
            item: DownloadFixtures.item(key, providerID: provider), metadata: TitleMetadata(ratingKey: key, type: "movie", title: "T"),
            createdAt: created, completedAt: created)
    }

    private func writeV2(_ records: [DownloadRecord]) throws -> URL {
        let url = dir.appendingPathComponent("manifest.json")
        try DownloadManifest(records: records).save(to: url)
        return url
    }

    // MARK: - Reading back

    func test_v2Manifest_stillReadsBackAsV2() throws {
        let original = [record("a", provider: "jellyfin:srv", source: "g", key: "g"), record("b", provider: "jellyfin:other", source: "3")]
        let loaded = DownloadManifest.load(from: try writeV2(original))
        XCTAssertEqual(loaded.records, original)
        XCTAssertEqual(loaded.records.map(\.providerID), ["jellyfin:srv", "jellyfin:other"])
        XCTAssertEqual(loaded.records.map(\.sourceID), ["g", "3"])
    }

    // MARK: - No sweep behind an unreadable manifest

    func test_launchLoad_aManifestThatWillNotDecodeIsNeverSafeToSweepFrom() throws {
        let url = dir.appendingPathComponent("manifest.json")
        try Data(#"{"version":9,"records":[{"nope":1}]}"#.utf8).write(to: url)
        let first = DownloadManifest.loadForLaunch(from: url)
        XCTAssertTrue(first.manifest.records.isEmpty)
        XCTAssertFalse(first.safeToSweep)
        // It was moved aside, so the next launch finds none; the kept copy still says to leave the files alone.
        let second = DownloadManifest.loadForLaunch(from: url)
        XCTAssertFalse(second.safeToSweep)
    }

    func test_launchLoad_aReadableOrAbsentManifestMaySweep() throws {
        XCTAssertTrue(DownloadManifest.loadForLaunch(from: dir.appendingPathComponent("none.json")).safeToSweep)
        let loaded = DownloadManifest.loadForLaunch(from: try writeV2([record("a", provider: "jellyfin:other", source: "1")]))
        XCTAssertTrue(loaded.safeToSweep)
        XCTAssertEqual(loaded.manifest.records.count, 1)
    }

    func test_orphanedFiles_areUUIDNamedFilesNoRecordOwns() {
        let owned = "11111111-1111-1111-1111-111111111111"
        let stray = "33333333-3333-3333-3333-333333333333"
        let names: Set<String> = ["\(owned).mkv", "\(owned).poster.jpg", "\(stray).m4v", "\(stray).resume", "manifest.json",
                                  "offline-progress.json", "pending-removals.json", "manifest.json.corrupt"]
        let record = record(owned, provider: "jellyfin:other", source: "1")
        XCTAssertEqual(DownloadRules.orphanedFiles(names, records: [record]).sorted(), ["\(stray).m4v", "\(stray).resume"])
    }
}
