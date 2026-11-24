//
//  RemediaLiveTVOffScreenTests.swift
//  RemediaTests
//
//  The guide's ten-minute loop does its work only while a Live TV page or player is up
//  and the app is in front.
//

import SwiftUI
import XCTest
@testable import Remedia

@MainActor
final class RemediaLiveTVOffScreenTests: XCTestCase {

    /// A server's own Live TV, as a stand-in: one channel, an hour-long programme for each hour asked
    /// for, and a count of what it was asked.
    private final class CountingSource: LiveTVProvider, @unchecked Sendable {
        let sourceType: LiveTVSourceType = .jellyfin
        let sourceId = "jellyfin:offscreen-\(UUID().uuidString.prefix(8))"
        let displayName = "Off Screen Live TV"
        let channels: [UnifiedChannel]
        private let lock = NSLock()
        private var count = 0
        var asked: Int { lock.withLock { count } }

        init() {
            channels = [UnifiedChannel(id: "\(sourceId):0", sourceType: .jellyfin, sourceId: sourceId,
                                       channelNumber: nil, name: "Off Screen 0")]
        }
        var isConnected: Bool { true }
        func fetchChannels() async throws -> [UnifiedChannel] { lock.withLock { count += 1 }; return channels }
        func refreshChannels() async throws -> [UnifiedChannel] { try await fetchChannels() }
        func fetchEPG(for channels: [UnifiedChannel], startDate: Date,
                      endDate: Date) async throws -> [String: [UnifiedProgram]] {
            lock.withLock { count += 1 }
            let first = (startDate.timeIntervalSince1970 / 3600).rounded(.down)
            let hours = max(Int((endDate.timeIntervalSince1970 / 3600).rounded(.up) - first), 1)
            return Dictionary(uniqueKeysWithValues: channels.map { channel in
                (channel.id, (0..<hours).map { index in
                    let begins = Date(timeIntervalSince1970: (first + Double(index)) * 3600)
                    return UnifiedProgram(id: "\(channel.id):\(Int(begins.timeIntervalSince1970))", channelId: channel.id,
                                          title: "An hour", startTime: begins, endTime: begins.addingTimeInterval(3600))
                })
            })
        }
        func getCurrentProgram(for channel: UnifiedChannel) async -> UnifiedProgram? { nil }
        func buildStreamURL(for channel: UnifiedChannel) -> URL? { nil }
    }

    private func loadedStore() async -> (LiveTVDataStore, CountingSource) {
        let slots = UserDefaults.standard.object(forKey: "liveTVEventSlotChannelIds")
        let store = LiveTVDataStore.shared
        let screens = store.remediaLiveScreens
        let inFront = HostPlatform.isForeground
        let source = CountingSource()
        store.setServerSource(source, of: .jellyfin)
        addTeardownBlock { @MainActor in
            LiveTVDataStore.shared.setServerSource(nil, of: .jellyfin)
            LiveTVDataStore.shared.remediaLiveScreens = screens
            HostPlatform.isForeground = inFront
            UserDefaults.standard.set(slots, forKey: "liveTVEventSlotChannelIds")
        }
        HostPlatform.isForeground = { true }
        await store.loadChannels()
        await store.loadEPG(startDate: Date(), hours: 6)
        return (store, source)
    }

    /// Off Live TV (Home, Search, a film) the loop's tick asks no source anything.
    func test_theLoopsTick_withNoLiveTVScreenUp_asksNoSource() async {
        let (store, source) = await loadedStore()
        store.remediaLiveScreens = 0
        let before = source.asked

        await store.remediaKeepFresh(maxAge: 0)

        XCTAssertEqual(source.asked, before, "the tick refreshed the guide with no Live TV page or player up")
    }

    /// Under the screensaver, or with the app in the background, the tick asks nothing either.
    func test_theLoopsTick_withTheAppNotInFront_asksNoSource() async {
        let (store, source) = await loadedStore()
        store.remediaLiveScreens = 1
        HostPlatform.isForeground = { false }
        let before = source.asked

        await store.remediaKeepFresh(maxAge: 0)

        XCTAssertEqual(source.asked, before, "the tick refreshed the guide with the app not in front")
    }

    /// With Live TV on screen the tick refreshes a stale guide, as it always did.
    func test_theLoopsTick_withLiveTVUp_refreshesAStaleGuide() async {
        let (store, source) = await loadedStore()
        store.remediaLiveScreens = 1
        let before = source.asked

        await store.remediaKeepFresh(maxAge: 0)

        XCTAssertGreaterThan(source.asked, before, "the tick did not refresh a stale guide with Live TV up")
    }

    /// Coming back to the app off Live TV asks no source anything: the next arrival on Live TV refreshes it.
    func test_comingBackToTheApp_offLiveTV_asksNoSource() async {
        let (store, source) = await loadedStore()
        store.remediaLiveScreens = 0
        let before = source.asked

        await store.remediaCameBack(maxAge: 0)

        XCTAssertEqual(source.asked, before, "coming back to the app refreshed the guide with Live TV off screen")
    }

    /// Coming back to the app with Live TV on screen refreshes a stale guide, as it always did.
    func test_comingBackToTheApp_onLiveTV_refreshesAStaleGuide() async {
        let (store, source) = await loadedStore()
        store.remediaLiveScreens = 1
        let before = source.asked

        await store.remediaCameBack(maxAge: 0)

        XCTAssertGreaterThan(source.asked, before, "coming back to the app did not refresh a stale guide with Live TV up")
    }

    /// The Live TV tab counts while it is in a window, and not once it has left it.
    func test_theLiveTVTab_countsAsAScreen_whileItIsInAWindow() async throws {
        let store = LiveTVDataStore.shared
        let screens = store.remediaLiveScreens
        addTeardownBlock { @MainActor in LiveTVDataStore.shared.remediaLiveScreens = screens }
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 1920, height: 1080))
        let host = UIHostingController(rootView: LiveTVContainerView())
        window.rootViewController = host
        window.isHidden = false

        let deadline = Date() + 3
        while store.remediaLiveScreens == screens, Date() < deadline { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertEqual(store.remediaLiveScreens, screens + 1, "the tab on screen did not count")

        window.rootViewController = UIViewController()
        let gone = Date() + 3
        while store.remediaLiveScreens != screens, Date() < gone { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertEqual(store.remediaLiveScreens, screens, "the tab off screen still counted")
        window.isHidden = true
    }
}
