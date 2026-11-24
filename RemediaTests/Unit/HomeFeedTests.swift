// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2025-2026 Bain Gurley

//
//  HomeFeedTests.swift
//  RemediaTests
//
//  The iOS Home feed: what a server's fetch keeps, how servers assemble, and the loader's
//  keep-the-last-good-rows behavior.
//

import XCTest
@testable import Remedia

/// Counts calls in flight and keeps the highest count seen.
private actor InFlightGauge {
    private(set) var peak = 0
    private var current = 0
    func enter() { current += 1; peak = max(peak, current) }
    func leave() { current -= 1 }
}

@MainActor
final class HomeFeedTests: XCTestCase {
    private func item(_ id: String, provider: String = "jellyfin:a") -> MediaItem {
        JellyfinFixtures.mediaItem(id, providerID: provider)
    }

    private func library(_ id: String, _ kind: MediaLibrary.LibraryKind = .movies, provider: String = "jellyfin:a") -> MediaLibrary {
        MediaLibrary(id: id, providerID: provider, title: "Lib \(id)", kind: kind)
    }

    private func hub(_ id: String, provider: String = "jellyfin:a", items: [String] = ["x"]) -> MediaHub {
        MediaHub(id: id, providerID: provider, title: id, style: .shelf,
                 items: items.map { item($0, provider: provider) }, pagingKey: "/hubs/\(id)")
    }

    /// A server whose libraries answer with a Recently Added row each.
    private func server(_ id: String, libraries: [String]) -> StubMediaProvider {
        let provider = StubMediaProvider(id: id, kind: .jellyfin)
        provider.libraryList = libraries.map { library($0, provider: id) }
        provider.hubsByLibrary = Dictionary(uniqueKeysWithValues: libraries.map {
            ($0, [hub("\($0).recentlyAdded", provider: id)])
        })
        return provider
    }

    // MARK: - libraryRows

    func test_libraryRows_keepsTheServersOrderAndDropsEmptyRows() async throws {
        let jf = StubMediaProvider(id: "jellyfin:s", kind: .jellyfin)
        jf.hubsByLibrary = ["m": [hub("m.recentlyAdded", provider: "jellyfin:s"), hub("m.empty", provider: "jellyfin:s", items: []),
                                  hub("m.continueWatching", provider: "jellyfin:s")]]
        let rows = try await HomeFeed.libraryRows(jf, library("m", provider: "jellyfin:s"))
        XCTAssertEqual(rows.map(\.id), ["m.recentlyAdded", "m.continueWatching"])
    }

    // MARK: - fetch

    func test_fetch_isContinueWatchingAndRecentlyAddedPerLibrary() async throws {
        let jf = StubMediaProvider(id: "jellyfin:s", kind: .jellyfin)
        jf.libraryList = [library("m", provider: "jellyfin:s"), library("t", .shows, provider: "jellyfin:s"),
                          library("p", .photos, provider: "jellyfin:s"), library("a", .music, provider: "jellyfin:s")]
        jf.hubsByLibrary = [
            "m": [hub("m.continueWatching", provider: "jellyfin:s"), hub("m.recentlyAdded", provider: "jellyfin:s")],
            "t": [hub("t.recentlyAdded", provider: "jellyfin:s", items: [])]
        ]
        jf.continueWatchingItems = [item("a", provider: "jellyfin:s")]

        let rows = try await HomeFeed.fetch(jf)

        XCTAssertEqual(rows.rowsByLibrary["m"]?.map(\.id), ["jellyfin:s|m.recentlyAdded"], "ids carry the server")
        XCTAssertEqual(rows.rowsByLibrary["m"]?.first?.pagingKey, "/hubs/m.recentlyAdded", "See All still pages")
        XCTAssertEqual(rows.rowsByLibrary["t"]?.map(\.id), [], "an empty Recently Added is an answer, not a failure")
        XCTAssertNil(rows.rowsByLibrary["p"])
        XCTAssertEqual(rows.libraries.map(\.id), ["m", "t"], "video libraries only")
        XCTAssertEqual(rows.photoLibraries.map(\.id), ["p"])
        XCTAssertEqual(rows.continueWatching?.map(\.ref.itemID), ["a"])
    }

    func test_fetch_recordsFailuresAsMissingNotEmpty() async throws {
        let jf = server("jellyfin:a", libraries: ["1", "2"])
        jf.failingHubLibraries = ["1"]
        jf.continueWatchingError = MediaProviderError.unreachable

        let rows = try await HomeFeed.fetch(jf)

        XCTAssertNil(rows.continueWatching, "a failed Continue Watching is nil, not empty")
        XCTAssertNil(rows.rowsByLibrary["1"], "a failed library has no entry")
        XCTAssertEqual(rows.rowsByLibrary["2"]?.count, 1)
    }

    func test_fetch_capsLibraryRequestsInFlight() async throws {
        let jf = StubMediaProvider(id: "jellyfin:a", kind: .jellyfin)
        jf.libraryList = (1...12).map { library("\($0)") }
        let gauge = InFlightGauge()
        jf.hubsGate = {
            await gauge.enter()
            try await Task.sleep(for: .milliseconds(20))
            await gauge.leave()
        }

        let rows = try await HomeFeed.fetch(jf)

        XCTAssertEqual(rows.rowsByLibrary.count, 12, "every library still answers")
        let peak = await gauge.peak
        XCTAssertEqual(peak, BoundedFanOut.libraryRequests, "never more library requests at once than the width")
    }

    func test_fetch_throwsWhenLibrariesFail() async {
        let jf = StubMediaProvider(id: "jellyfin:a", kind: .jellyfin)
        jf.librariesError = MediaProviderError.unreachable
        do {
            _ = try await HomeFeed.fetch(jf)
            XCTFail("expected a throw")
        } catch {}
    }

    // MARK: - keeping

    func test_keeping_fillsOnlyWhatFailed() {
        let old = HomeFeed.ServerRows(libraries: [library("1"), library("2")], continueWatching: [item("old")],
                                      rowsByLibrary: ["1": [hub("old1")], "2": [hub("old2")]])
        let fresh = HomeFeed.ServerRows(libraries: [library("1"), library("2")], continueWatching: nil,
                                        rowsByLibrary: ["2": [hub("new2")]])

        let merged = fresh.keeping(old)

        XCTAssertEqual(merged.continueWatching?.map(\.ref.itemID), ["old"])
        XCTAssertEqual(merged.rowsByLibrary["1"]?.map(\.id), ["old1"], "the failed library keeps its last rows")
        XCTAssertEqual(merged.rowsByLibrary["2"]?.map(\.id), ["new2"], "an answered library takes the new rows")
    }

    func test_keeping_anEmptyAnswerReplacesTheOldRow() {
        let old = HomeFeed.ServerRows(libraries: [library("1")], continueWatching: [item("old")], rowsByLibrary: [:])
        let fresh = HomeFeed.ServerRows(libraries: [library("1")], continueWatching: [], rowsByLibrary: [:])
        XCTAssertEqual(fresh.keeping(old).continueWatching, [])
    }

    func test_keeping_dropsLibrariesTheServerNoLongerHas() {
        let old = HomeFeed.ServerRows(libraries: [library("gone")], continueWatching: nil, rowsByLibrary: ["gone": [hub("g")]])
        let fresh = HomeFeed.ServerRows(libraries: [library("1")], continueWatching: nil, rowsByLibrary: [:])
        XCTAssertNil(fresh.keeping(old).rowsByLibrary["gone"])
    }

    // MARK: - assemble

    func test_assemble_eachServerInOrder() {
        let first = HomeFeed.ServerRows(
            libraries: [library("1"), library("2")], continueWatching: [item("c1")],
            rowsByLibrary: ["1": [hub("a")], "2": [hub("b")]])
        let other = HomeFeed.ServerRows(
            libraries: [library("m", provider: "jellyfin:s")], continueWatching: [item("c2", provider: "jellyfin:s")],
            rowsByLibrary: ["m": [hub("r", provider: "jellyfin:s")]])
        let third = HomeFeed.ServerRows(libraries: [library("e", provider: "jellyfin:e2")], continueWatching: nil,
                                        rowsByLibrary: ["e": [hub("q", provider: "jellyfin:e2")]])

        let home = HomeFeed.assemble([first, other, third])

        XCTAssertEqual(home.shelves.map(\.id), ["a", "b", "r", "q"], "library order within a server, servers in order")
        XCTAssertEqual(home.libraries.map(\.id), ["1", "2", "m", "e"])
        XCTAssertEqual(home.continueWatching.map { $0.map(\.ref.itemID) }, [["c1"], ["c2"], []],
                       "one Continue Watching row per server, in server order")
    }

    func test_assemble_keepsPhotoLibrariesApartInServerOrder() {
        let first = HomeFeed.ServerRows(libraries: [library("1")], photoLibraries: [library("p1", .photos)])
        let other = HomeFeed.ServerRows(libraries: [library("m", provider: "jellyfin:s")],
                                        photoLibraries: [library("p2", .photos, provider: "jellyfin:s")])
        let home = HomeFeed.assemble([first, other])
        XCTAssertEqual(home.libraries.map(\.id), ["1", "m"])
        XCTAssertEqual(home.photoLibraries.map(\.id), ["p1", "p2"])
    }

    func test_assemble_leavesHiddenLibrariesRowsOffHome() {
        let first = HomeFeed.ServerRows(libraries: [library("1"), library("2")],
                                        rowsByLibrary: ["1": [hub("a")], "2": [hub("b")]])
        let other = HomeFeed.ServerRows(libraries: [library("m", provider: "jellyfin:s")],
                                        rowsByLibrary: ["m": [hub("r", provider: "jellyfin:s")]])
        let home = HomeFeed.assemble([first, other], hiddenLibraries: ["jellyfin:a/2", "jellyfin:s/m"])
        XCTAssertEqual(home.shelves.map(\.id), ["a"])
        XCTAssertEqual(home.libraries.map(\.id), ["1", "2", "m"], "hidden libraries are still listed for Settings")
    }

    // MARK: - loader

    @MainActor
    func test_loader_publishesEachServerAsItAnswers() async throws {
        let first = server("jellyfin:a", libraries: ["1"])
        let second = server("jellyfin:s", libraries: ["m"])
        let loader = HomeFeedLoader()
        var published: [HomeFeed.Assembled] = []
        loader.onChange = { published.append($0) }

        try await loader.load([first, second])
        await loader.finishSecondary()

        XCTAssertEqual(published.count, 2, "one publish per server")
        XCTAssertEqual(published.last?.shelves.map(\.id), ["jellyfin:a|1.recentlyAdded", "jellyfin:s|m.recentlyAdded"],
                       "servers in the order they were given, whoever answered first")
        XCTAssertFalse(loader.isLoadingSecondary)
    }

    @MainActor
    func test_loader_aFailureKeepsItsLastRowsAndDoesNotThrow() async throws {
        let jf = server("jellyfin:s", libraries: ["m"])
        let other = server("jellyfin:a", libraries: ["1"])
        let loader = HomeFeedLoader()
        var latest: HomeFeed.Assembled?
        loader.onChange = { latest = $0 }

        try await loader.load([jf, other])
        XCTAssertEqual(latest?.shelves.count, 2)

        jf.librariesError = MediaProviderError.unreachable
        try await loader.load([jf, other])
        XCTAssertEqual(latest?.shelves.count, 2, "the server dropped off for a moment; its rows stay")
        XCTAssertNotNil(loader.failures["jellyfin:s"])
    }

    @MainActor
    func test_loader_aServerThatLeavesTakesItsRowsWithIt() async throws {
        let jf = server("jellyfin:s", libraries: ["m"])
        let other = StubMediaProvider(id: "jellyfin:a", kind: .jellyfin)
        other.libraryList = [library("1")]
        let loader = HomeFeedLoader()
        var latest: HomeFeed.Assembled?
        loader.onChange = { latest = $0 }

        try await loader.load([other, jf])
        await loader.finishSecondary()
        XCTAssertEqual(latest?.shelves.count, 1)

        try await loader.load([other])
        XCTAssertEqual(latest?.shelves.count, 0)
    }

    @MainActor
    func test_loader_aNewerLoadCancelsTheOldFetch() async throws {
        let jf = StubMediaProvider(id: "jellyfin:a", kind: .jellyfin)
        jf.libraryList = [library("1")]
        let cancelled = InFlightGauge()
        jf.hubsGate = {
            do { try await Task.sleep(for: .seconds(30)) } catch { await cancelled.enter(); throw error }
        }
        let loader = HomeFeedLoader()
        let first = Task { try await loader.load([jf]) }
        try await Task.sleep(for: .milliseconds(50))

        jf.hubsGate = nil
        try await loader.load([jf])
        _ = try? await first.value

        let count = await cancelled.peak
        XCTAssertEqual(count, 1, "the superseded fetch's library request was cancelled, not left to run")
    }

    @MainActor
    func test_loader_everyServerFailing_throws() async {
        let jf = StubMediaProvider(id: "jellyfin:s", kind: .jellyfin)
        jf.librariesError = MediaProviderError.unauthorized
        let loader = HomeFeedLoader()
        do {
            try await loader.load([jf])
            XCTFail("expected a throw")
        } catch {}
    }
}
