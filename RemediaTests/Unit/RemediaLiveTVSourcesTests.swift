// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaLiveTVSourcesTests.swift
//  Remedia
//
//  A Live TV source of the user's own, once it is added: it can be taken away, and what it was
//  added with can be changed.
//
//  The tests sign in to nothing and ask no network but this Mac's loopback: their sources are
//  stand-ins inside this file, or addresses on 127.0.0.1 that nothing answers.
//

import Network
import SwiftUI
import XCTest
@testable import Remedia

@MainActor
final class RemediaLiveTVSourcesTests: XCTestCase {

    /// A Live TV source of the user's own that a test can hold: while held, its connection check
    /// does not answer, or its list of channels does not arrive.
    private final class HeldSource: LiveTVProvider, @unchecked Sendable {
        let sourceType: LiveTVSourceType
        let sourceId: String
        let displayName: String
        let channels: [UnifiedChannel]
        private let lock = NSLock()
        private var checkHeld = false
        private var listHeld = false
        private var guideHeld = false
        private var guideFails = false
        private var down = false
        private var guide = false
        private var sendsOnly: Int?
        private var asked = 0
        private var guideAsks = 0

        /// Of the user's own unless told otherwise: `.jellyfin` is a server's own Live TV. Its channels have no
        /// numbers unless told (`numbers`: one a channel, nil for a channel with none). Its id is its own unless
        /// it is handed one: a server's Live TV goes by its server's id, whoever is signed in.
        init(_ name: String, channels count: Int = 1, kind: LiveTVSourceType = .xtream, numbers: [Int?]? = nil, id: String? = nil) {
            let id = id ?? "\(kind.rawValue):scope-\(name)-\(UUID().uuidString.prefix(8))"
            sourceType = kind
            sourceId = id
            displayName = name
            channels = (numbers ?? Array(repeating: nil, count: count)).enumerated().map { index, number in
                UnifiedChannel(id: UnifiedChannel.makeId(sourceType: kind, sourceId: id, channelId: "\(index)"),
                               sourceType: kind, sourceId: id, channelNumber: number.map { ChannelNumber(major: $0) },
                               name: "\(name) \(index)")
            }
        }

        var holdsCheck: Bool {
            get { lock.withLock { checkHeld } }
            set { lock.withLock { checkHeld = newValue } }
        }
        var holdsList: Bool {
            get { lock.withLock { listHeld } }
            set { lock.withLock { listHeld = newValue } }
        }
        /// How many times the channels were asked for.
        var listAsked: Int { lock.withLock { asked } }
        var holdsGuide: Bool {
            get { lock.withLock { guideHeld } }
            set { lock.withLock { guideHeld = newValue } }
        }
        /// As a source whose guide link fails: reading its guide answers "not found". (A source with no guide
        /// link at all is not listed as a guide that failed: `RemediaGuideNoteTests`.)
        var guideLinkFails: Bool {
            get { lock.withLock { guideFails } }
            set { lock.withLock { guideFails = newValue } }
        }
        /// How many times the guide was asked for.
        var guideAsked: Int { lock.withLock { guideAsks } }
        /// As a source that cannot be reached: its channels and its guide are asked for, and neither comes.
        var isDown: Bool {
            get { lock.withLock { down } }
            set { lock.withLock { down = newValue } }
        }
        /// With a guide: for each channel asked about, a programme that is on now.
        var tellsGuide: Bool {
            get { lock.withLock { guide } }
            set { lock.withLock { guide = newValue } }
        }

        /// As a source whose list has changed: it sends the first so many of its channels, and no more.
        var sends: Int? {
            get { lock.withLock { sendsOnly } }
            set { lock.withLock { sendsOnly = newValue } }
        }

        var isConnected: Bool {
            get async {
                while holdsCheck { try? await Task.sleep(for: .milliseconds(5)) }
                return true
            }
        }
        func fetchChannels() async throws -> [UnifiedChannel] {
            lock.withLock { asked += 1 }
            while holdsList { try? await Task.sleep(for: .milliseconds(5)) }
            if isDown { throw URLError(.cannotConnectToHost) }
            return sends.map { Array(channels.prefix($0)) } ?? channels
        }
        func refreshChannels() async throws -> [UnifiedChannel] { try await fetchChannels() }
        func fetchEPG(for channels: [UnifiedChannel], startDate: Date,
                      endDate: Date) async throws -> [String: [UnifiedProgram]] {
            lock.withLock { guideAsks += 1 }
            while holdsGuide { try? await Task.sleep(for: .milliseconds(5)) }
            if isDown { throw URLError(.cannotConnectToHost) }
            if guideLinkFails { throw XMLTVParseError.httpError(404) }
            guard tellsGuide else { return [:] }
            let began = Date().addingTimeInterval(-1800)
            return Dictionary(uniqueKeysWithValues: channels.map { channel in
                (channel.id, [UnifiedProgram(id: "\(channel.id):now", channelId: channel.id, title: "On \(channel.name)",
                                             startTime: began, endTime: began.addingTimeInterval(7200))])
            })
        }
        func getCurrentProgram(for channel: UnifiedChannel) async -> UnifiedProgram? { nil }
        func buildStreamURL(for channel: UnifiedChannel) -> URL? { nil }
    }

    /// The store given these sources for the test. They are let go and taken away when it ends.
    private func install(_ sources: HeldSource...) {
        let store = LiveTVDataStore.shared
        sources.forEach(store.debugAddTransientSource)
        addTeardownBlock { @MainActor in
            for source in sources {
                source.holdsCheck = false
                source.holdsList = false
                source.holdsGuide = false
                await LiveTVDataStore.shared.removeSourceLocally(id: source.sourceId)
                LiveTVDataStore.shared.epgIssues.removeAll { $0.sourceId == source.sourceId }
            }
        }
    }

    /// Waits for `condition` by the clock, `seconds` at most.
    private func eventually(_ seconds: Double = 5, _ condition: @MainActor () -> Bool) async {
        let end = Date().addingTimeInterval(seconds)
        while !condition(), Date() < end { try? await Task.sleep(for: .milliseconds(10)) }
    }

    /// Waits until the store's list of sources holds every saved source, under the name it is saved with. An
    /// add returns when its own check of every source's connection has, and that check writes the list unless
    /// a later one has begun meanwhile, which then writes it when it lands. The app these tests run in begins
    /// one when it likes: it loads the channels of its own accord once a source is there (the log shows such
    /// loads landing in tests that ask for none), and a load ends in a check of its own. So the list can be a
    /// few milliseconds behind as an add returns. Seen once in some two hundred runs of this file, as a premise
    /// that failed, and made to happen every time by a scratch test that held two stand-ins' checks.
    private func listSettles(file: StaticString = #filePath, line: UInt = #line) async {
        let store = LiveTVDataStore.shared
        let prefix = LiveTVDataStore.syncID(forSource: "")
        func settled() -> Bool {
            let listed = Dictionary(store.sources.map { ($0.id, $0.displayName) }, uniquingKeysWith: { first, _ in first })
            return store.syncExports().allSatisfy { export in
                listed[String(export.id.dropFirst(prefix.count))] == SyncBodies.decode(LiveTVSyncBody.self, export.body)?.name
            }
        }
        await eventually(10) { settled() }
        XCTAssertTrue(settled(), "premise: the list of sources holds every saved source, under its saved name", file: file, line: line)
    }

    // MARK: - Removing a source

    /// Removing a source ended in a connection check of the sources that stay, and until every
    /// one of them had answered the list of sources still held the removed one and the page that
    /// removed it stayed up. A playlist link is checked with a request many providers never
    /// answer, so with a second source of that kind Remove did nothing to see for up to a minute,
    /// and every press in that minute began the wait again.
    func test_removingASource_takesItOffTheListAtOnce_andDoesNotWaitForAnotherSourcesCheck() async {
        let store = LiveTVDataStore.shared
        let staying = HeldSource("Staying"), going = HeldSource("Going")
        install(staying, going)
        await store.refreshChannels()
        await eventually { store.sources.contains { $0.id == staying.sourceId } && store.sources.contains { $0.id == going.sourceId } }
        XCTAssertTrue(store.sources.contains { $0.id == staying.sourceId } && store.sources.contains { $0.id == going.sourceId },
                      "premise: both sources are listed")
        staying.holdsCheck = true   // from here on its connection check does not answer

        var removed = false
        let removal = Task { await store.removeSourceLocally(id: going.sourceId); removed = true }
        await eventually { removed }

        XCTAssertFalse(store.sources.contains { $0.id == going.sourceId }, "the list no longer holds the removed source")
        XCTAssertTrue(removed, "and removing it did not wait for the other source's connection check")
        XCTAssertTrue(store.sources.contains { $0.id == staying.sourceId }, "the source that stays is still listed")
        staying.holdsCheck = false
        await removal.value
    }

    /// A load of the channels that was still out when a source was removed had asked that source
    /// too, and wrote its channels back when it landed: the source was gone from Settings and its
    /// channels were in the Guide, with nothing left to remove them by. A large playlist takes a
    /// while to arrive, and the app loads the channels as it starts.
    func test_aLoadOfTheChannels_stillOutWhenItsSourceIsRemoved_doesNotBringTheChannelsBack() async {
        let store = LiveTVDataStore.shared
        let staying = HeldSource("Staying"), going = HeldSource("Going", channels: 2)
        install(staying, going)
        going.holdsList = true
        let load = Task { await store.loadChannels() }
        await eventually { going.listAsked > 0 }
        XCTAssertGreaterThan(going.listAsked, 0, "premise: a load is out, waiting for the source's channels")

        await store.removeSourceLocally(id: going.sourceId)
        going.holdsList = false
        await load.value

        XCTAssertTrue(store.channels.contains { $0.sourceId == staying.sourceId }, "premise: the load landed, with the other source's channel")
        XCTAssertFalse(store.channels.contains { $0.sourceId == going.sourceId }, "the removed source's channels are not back")
    }

    /// The same for Refresh Channels, the row over Remove Source on a source's page: a refresh
    /// that is still out when the source is removed does not bring its channels back.
    func test_aRefreshOfTheChannels_stillOutWhenItsSourceIsRemoved_doesNotBringTheChannelsBack() async {
        let store = LiveTVDataStore.shared
        let staying = HeldSource("Staying"), going = HeldSource("Going", channels: 2)
        install(staying, going)
        going.holdsList = true
        let refresh = Task { await store.refreshChannels() }
        await eventually { going.listAsked > 0 }
        XCTAssertGreaterThan(going.listAsked, 0, "premise: a refresh is out, waiting for the source's channels")

        await store.removeSourceLocally(id: going.sourceId)
        going.holdsList = false
        await refresh.value

        XCTAssertTrue(store.channels.contains { $0.sourceId == staying.sourceId }, "premise: the refresh landed, with the other source's channel")
        XCTAssertFalse(store.channels.contains { $0.sourceId == going.sourceId }, "the removed source's channels are not back")
    }

    /// A source whose guide link fails is named on the Guide: "Guide data unavailable", with the
    /// source's name (in a banner over the grid when this was written, in the note at the
    /// foot of the header since: `RemediaGuideNote`). It is drawn from what the last load of the guide
    /// found, and removing a source left that as it was: until the next full load, hours on, the
    /// Guide still named a source that was gone.
    func test_aRemovedSource_isNoLongerNamedInTheGuidesBanner_andASourceThatStaysStillIs() async {
        let store = LiveTVDataStore.shared
        let staying = HeldSource("Staying"), going = HeldSource("Going")
        staying.guideLinkFails = true
        going.guideLinkFails = true
        install(staying, going)
        await store.refreshChannels()
        await store.loadEPG()
        XCTAssertEqual(Set(store.epgIssues.map(\.sourceName)), ["Staying", "Going"], "premise: the banner names both sources")

        await store.removeSourceLocally(id: going.sourceId)

        XCTAssertEqual(store.epgIssues.map(\.sourceName), ["Staying"],
                       "the banner no longer names the removed source, and still names the one that stays")
    }

    /// The same for a load of the guide that was still out when the source was removed: what it
    /// found of that source is not put on the banner when it lands.
    func test_aLoadOfTheGuide_stillOutWhenASourceIsRemoved_doesNotNameItInTheGuidesBanner() async {
        let store = LiveTVDataStore.shared
        let staying = HeldSource("Staying"), going = HeldSource("Going")
        staying.guideLinkFails = true
        going.guideLinkFails = true
        install(staying, going)
        await store.refreshChannels()
        staying.holdsGuide = true
        let load = Task { await store.loadEPG() }
        await eventually { staying.guideAsked > 0 && going.guideAsked > 0 }
        XCTAssertTrue(staying.guideAsked > 0 && going.guideAsked > 0, "premise: a load of the guide is out, and has asked both")

        await store.removeSourceLocally(id: going.sourceId)
        staying.holdsGuide = false
        await load.value

        XCTAssertEqual(store.epgIssues.map(\.sourceName), ["Staying"],
                       "the load landed, and its banner names the source that stays and not the removed one")
    }

    // MARK: - A source that fails keeps its channels

    /// The names of the channels the store holds for these sources, in the lineup's order.
    private func lineup(of sources: HeldSource...) -> [String] {
        let ids = Set(sources.map(\.sourceId))
        return LiveTVDataStore.shared.channels.filter { ids.contains($0.sourceId) }.map(\.name)
    }

    /// The titles of the programmes the store's guide holds for this source's channels.
    private func guide(of source: HeldSource) -> Set<String> {
        let store = LiveTVDataStore.shared
        return Set(store.channels.filter { $0.sourceId == source.sourceId }.flatMap { store.epg[$0.id] ?? [] }.map(\.title))
    }

    /// A load of the channels wrote the lineup from the sources that had answered. One request that failed (an
    /// Apple TV awake before its network, a provider a moment late) took that source's channels out of Live TV
    /// until a later load, and with one source the Guide was an empty page with a spinner. A source
    /// that fails keeps the channels the store holds for it: on Refresh Channels, and on the load the app makes
    /// as Live TV is opened and as its guide goes stale. That the load failed is still known.
    func test_aSourceWhoseChannelsFail_keepsTheChannelsItHad_onARefresh_andOnALoad() async {
        let store = LiveTVDataStore.shared
        let source = HeldSource("Den TV", channels: 3)
        install(source)
        await store.refreshChannels()
        let had = ["Den TV 0", "Den TV 1", "Den TV 2"]
        XCTAssertEqual(lineup(of: source), had, "premise: the source's channels are loaded")

        source.isDown = true
        await store.refreshChannels()

        XCTAssertEqual(lineup(of: source), had, "after a refresh the source did not answer")
        await eventually { store.channelsError != nil }
        XCTAssertNotNil(store.channelsError, "and the store still knows a source failed")
        // A load that is already out is joined, not begun again: ask until one has asked the source since.
        let asks = source.listAsked
        for _ in 0..<20 where source.listAsked == asks { await store.loadChannels() }
        XCTAssertGreaterThan(source.listAsked, asks, "premise: a load asked the source for its channels, and it did not answer")
        XCTAssertEqual(lineup(of: source), had, "after a load the source did not answer")

        source.isDown = false
        source.sends = 2   // its list has changed meanwhile
        await store.refreshChannels()
        XCTAssertEqual(lineup(of: source), ["Den TV 0", "Den TV 1"], "and once it answers again, the list is the one it sends")
    }

    /// A source that fails beside one that answers keeps its place in the lineup: its channels stand where they
    /// stood among the other source's, by number and then by name, as the store sorts what it loads.
    func test_aSourceThatFails_besideOneThatAnswers_keepsItsPlaceInTheLineup() async {
        let store = LiveTVDataStore.shared
        let down = HeldSource("Aa", numbers: [2, 9, nil, nil]), up = HeldSource("Aa 2b", numbers: [4, nil])
        install(down, up)
        await store.refreshChannels()
        let order = ["Aa 0", "Aa 2b 0", "Aa 1", "Aa 2", "Aa 2b 1", "Aa 3"]
        XCTAssertEqual(lineup(of: down, up), order, "premise: both sources' channels, by number and then by name")

        down.isDown = true
        await store.refreshChannels()

        XCTAssertEqual(lineup(of: down, up), order)
    }

    /// What is kept is what the store holds for the source as the load lands, never what it held when the load
    /// began. A switch of profile takes the server's Live TV away and sets it again for whoever is picked, under
    /// the same id (`RemediaProfileGate.emptyWhatTheUserLeft`), and a refresh begun for the user before can
    /// still be out. When that one fails it keeps nothing: the channels it knew were that user's, and the
    /// store let them go as the source was taken away.
    func test_aServersLiveTV_setAgainWhileARefreshIsOut_keepsNothingOfWhatItHeldBefore() async {
        let store = LiveTVDataStore.shared
        let before = HeldSource("Stand-in Live TV", channels: 3, kind: .jellyfin)
        store.setServerSource(before, of: .jellyfin)
        addTeardownBlock { @MainActor in
            before.holdsList = false
            LiveTVDataStore.shared.setServerSource(nil, of: .jellyfin)
        }
        await eventually { self.lineup(of: before).count == 3 }
        XCTAssertEqual(lineup(of: before).count, 3, "premise: the server's channels are loaded for the user before")
        let asks = before.listAsked
        before.holdsList = true
        let refresh = Task { await store.refreshChannels() }
        await eventually { before.listAsked > asks }
        XCTAssertGreaterThan(before.listAsked, asks, "premise: a refresh is out, asking as the user before")

        store.setServerSource(nil, of: .jellyfin)
        let after = HeldSource("Stand-in Live TV", channels: 1, kind: .jellyfin, id: before.sourceId)
        after.holdsList = true   // the load for whoever was picked has not landed
        addTeardownBlock { after.holdsList = false }
        store.setServerSource(after, of: .jellyfin)
        XCTAssertTrue(store.hasSource(id: before.sourceId), "premise: the server's Live TV is there again, under the same id")
        before.isDown = true
        before.holdsList = false
        await refresh.value

        XCTAssertEqual(lineup(of: before), [], "the refresh that failed kept channels the store had let go")
    }

    /// Nor is what such a refresh brings written. A server's Live TV goes by its server's id whoever is signed
    /// in, so a refresh asked as the user before, answered after the switch, named its channels with the id
    /// the next user's source has. They were written over that user's own, and kept from then on for as long
    /// as that user's source did not answer. An answer is the source's that was asked, and no other's: what
    /// the store holds for the source that is there now stays, also when that one then fails.
    func test_aRefreshAskedAsTheUserBefore_answeredAfterTheServersLiveTVWasSetAgain_writesNoneOfThatUsersChannels() async {
        let store = LiveTVDataStore.shared
        let before = HeldSource("Stand-in Live TV", channels: 3, kind: .jellyfin)
        store.setServerSource(before, of: .jellyfin)
        addTeardownBlock { @MainActor in
            before.holdsList = false
            LiveTVDataStore.shared.setServerSource(nil, of: .jellyfin)
        }
        await eventually { self.lineup(of: before).count == 3 }
        XCTAssertEqual(lineup(of: before).count, 3, "premise: the server's channels are loaded for the user before")
        let asks = before.listAsked
        before.holdsList = true
        let refresh = Task { await store.refreshChannels() }
        await eventually { before.listAsked > asks }
        XCTAssertGreaterThan(before.listAsked, asks, "premise: a refresh is out, asking as the user before")

        let next = HeldSource("Next Live TV", channels: 1, kind: .jellyfin, id: before.sourceId)
        store.setServerSource(next, of: .jellyfin)   // as a switch of profile sets it, for whoever was picked
        await eventually { self.lineup(of: next) == ["Next Live TV 0"] }
        XCTAssertEqual(lineup(of: next), ["Next Live TV 0"], "premise: the next user's channels are loaded, under the same id")
        before.holdsList = false   // the server answers the user before
        await refresh.value

        XCTAssertEqual(lineup(of: next), ["Next Live TV 0"], "a refresh asked as the user before wrote that user's channels")
        // Nor does it say that the load brought no channel: the next full load of the guide is still made.
        await eventually { !store.isLoadingEPG }
        let guideAsks = next.guideAsked
        await store.loadEPG(startDate: Date(), hours: 1)
        XCTAssertGreaterThan(next.guideAsked, guideAsks, "after an answer for the user before, the next user's guide was not loaded")

        next.isDown = true
        await store.refreshChannels()
        XCTAssertEqual(lineup(of: next), ["Next Live TV 0"], "and the next user's source, failing, keeps its own")
    }

    /// Only a server's own Live TV is another user's under the same id. A source of the user's own is the same
    /// source under its id, whichever object stands for it: iCloud sets one again when it was changed on another
    /// Apple TV, as a new object under the id it had, and loads nothing after (`adoptSyncedSource`). The answer
    /// of a load that was out then is still that source's, and the only one on its way. Dropped, the source had
    /// no channel until the lineup next went stale, half an hour on.
    func test_aSourceOfTheUsersOwn_setAgainWhileARefreshIsOut_getsTheChannelsThatRefreshBrings() async {
        let store = LiveTVDataStore.shared
        let asked = HeldSource("Den TV", channels: 2)
        asked.holdsList = true
        install(asked)
        let begun = expectation(description: "a refresh is out, asking the source")
        let refresh = Task { begun.fulfill(); await store.refreshChannels() }
        await fulfillment(of: [begun], timeout: 5)

        let again = HeldSource("Den TV", channels: 2, id: asked.sourceId)
        again.holdsList = true   // nothing it is asked lands: a source that is set again is not loaded
        addTeardownBlock { again.holdsList = false }
        store.debugAddTransientSource(again)
        asked.holdsList = false
        await refresh.value

        XCTAssertEqual(lineup(of: asked), ["Den TV 0", "Den TV 1"], "a refresh's channels were dropped: its source had been set again under its own id")
    }

    /// What an answer says of the sources it asked is all it says. A source added while a refresh was out was
    /// not asked: when its own first load has failed and the refresh then lands, the store still knows it failed,
    /// so its own Guide says "Unable to Load" where it would show a spinner that does not end.
    func test_aSourceAddedWhileARefreshIsOut_whoseOwnLoadFailed_isStillKnownToHaveFailed_whenTheRefreshLands() async {
        let store = LiveTVDataStore.shared
        // The refresh asks this stand-in, which is held. The same source, set again under its id, answers
        // every later ask: so the refresh alone is still out when the added source's load has landed.
        let asked = HeldSource("Den TV", channels: 2)
        asked.holdsList = true
        install(asked)
        let begun = expectation(description: "a refresh is out, asking the first source")
        let refresh = Task { begun.fulfill(); await store.refreshChannels() }
        await fulfillment(of: [begun], timeout: 5)
        store.debugAddTransientSource(HeldSource("Den TV", channels: 2, id: asked.sourceId))

        let added = HeldSource("Up TV", channels: 2)
        added.isDown = true
        install(added)
        await store.loadChannels()
        XCTAssertTrue(store.remediaFailed.contains(added.sourceId), "premise: the added source's own first load failed, and the store knows")

        asked.holdsList = false
        await refresh.value

        XCTAssertEqual(lineup(of: asked), ["Den TV 0", "Den TV 1"], "premise: the refresh landed, with the first source's channels")
        XCTAssertTrue(store.remediaFailed.contains(added.sourceId), "a refresh that never asked the added source made the store forget that it failed")
    }

    /// Nor does an answer take the channels of a source it did not ask. A source added while a refresh was out
    /// keeps what its own load brought when that refresh lands. The store used to write the refresh's lineup
    /// over the whole list, and the added source had no channel until the lineup next went stale.
    func test_aSourceAddedWhileARefreshIsOut_keepsTheChannelsItsOwnLoadBrought_whenTheRefreshLands() async {
        let store = LiveTVDataStore.shared
        // As in the test before: the refresh alone is still out when the added source's load has landed.
        let asked = HeldSource("Den TV", channels: 2)
        asked.holdsList = true
        install(asked)
        let refresh = Task { await store.refreshChannels() }
        await eventually { asked.listAsked > 0 }
        XCTAssertGreaterThan(asked.listAsked, 0, "premise: a refresh is out, asking the first source")
        store.debugAddTransientSource(HeldSource("Den TV", channels: 2, id: asked.sourceId))

        let added = HeldSource("Up TV", channels: 3)
        install(added)
        await store.loadChannels()
        XCTAssertEqual(lineup(of: added), ["Up TV 0", "Up TV 1", "Up TV 2"], "premise: the added source's own load brought its channels")

        asked.holdsList = false
        await refresh.value

        XCTAssertEqual(lineup(of: asked), ["Den TV 0", "Den TV 1"])
        XCTAssertEqual(lineup(of: added), ["Up TV 0", "Up TV 1", "Up TV 2"], "a refresh that never asked the added source took its channels")
    }

    /// A playlist moved to a new address is a new source in the old one's place: Edit Source adds the new
    /// one, loads, and takes the old one away, and Remove Source and Add Source come to the same. Refresh
    /// Channels that is still out for the old address, waiting on an address that does not answer, then lands
    /// after the new source's own load: it asked no source that is still there. The new source keeps its
    /// channels, and since the store holds them the answer does not say that a load brought none, so the
    /// guide is still loaded. (Here the old source goes before the new one is added: what the refresh finds
    /// as it lands is the same.)
    func test_aSourceMovedToANewAddressWhileARefreshOfTheOldOneIsOut_keepsItsChannels_andItsGuideIsStillLoaded() async {
        let store = LiveTVDataStore.shared
        XCTAssertTrue(store.channels.isEmpty, "premise: the store holds no channel a test before left")
        let old = HeldSource("Old TV", channels: 2)
        old.holdsList = true
        install(old)
        let refresh = Task { await store.refreshChannels() }
        await eventually { old.listAsked > 0 }
        XCTAssertGreaterThan(old.listAsked, 0, "premise: a refresh is out, waiting for the old address")

        await store.removeSourceLocally(id: old.sourceId)
        let new = HeldSource("New TV", channels: 2)
        new.tellsGuide = true
        install(new)
        await store.loadChannels()
        XCTAssertEqual(lineup(of: new), ["New TV 0", "New TV 1"], "premise: the new address's own load brought its channels")

        old.holdsList = false
        await refresh.value
        XCTAssertEqual(lineup(of: new), ["New TV 0", "New TV 1"], "the old address's refresh took the new address's channels")

        let asked = new.guideAsked
        await store.loadEPG()
        XCTAssertGreaterThan(new.guideAsked, asked, "after the old address's refresh landed, the guide was not loaded")
    }

    /// A source added since, with nothing of it in the store yet, is no reason to load the guide in full. With
    /// the source that was asked down, that load writes nothing over its guide. So an answer that brought no
    /// channel still says so, unless the store holds channels of a source it did not ask. iCloud adds a source
    /// and loads nothing after, and an add that waits on the same address lands after the refresh.
    func test_aRefreshThatFails_whileASourceAddedSinceHasNoChannelYet_leavesTheGuideAsItWas() async {
        let store = LiveTVDataStore.shared
        let source = HeldSource("Den TV", channels: 2)
        source.tellsGuide = true
        install(source)
        await store.loadChannels()
        await store.loadEPG(startDate: Date(), hours: 1)
        XCTAssertEqual(guide(of: source), ["On Den TV 0", "On Den TV 1"], "premise: the source's guide is loaded")

        source.isDown = true
        source.holdsList = true
        let asks = source.listAsked
        let refresh = Task { await store.refreshChannels() }
        await eventually { source.listAsked > asks }
        XCTAssertGreaterThan(source.listAsked, asks, "premise: a refresh is out, asking the source, which does not answer")
        let added = HeldSource("Up TV", channels: 2)
        added.holdsList = true   // nothing of it lands
        install(added)

        source.holdsList = false
        await refresh.value
        XCTAssertTrue(lineup(of: added).isEmpty, "premise: the store holds nothing of the added source")
        await store.loadEPG()   // what the Refresh Channels row runs next

        XCTAssertEqual(lineup(of: source), ["Den TV 0", "Den TV 1"], "premise: the source that failed keeps its channels")
        XCTAssertEqual(guide(of: source), ["On Den TV 0", "On Den TV 1"], "the guide was loaded anew from a source that did not answer")
    }

    /// The check the app makes as Live TV is opened, as it comes back to the front and every ten minutes loads
    /// the channels and then the guide, and a full load of the guide writes what arrived: nothing, when no
    /// source answers. With every source down the channels are the ones kept, and the guide is left as it is,
    /// as it was left when such a load found no channels at all.
    func test_aCheckInWhichEverySourceFails_leavesTheChannelsAndTheGuideAsTheyWere() async {
        let store = LiveTVDataStore.shared
        let source = HeldSource("Den TV", channels: 2)
        source.tellsGuide = true
        install(source)
        await store.loadChannels()
        await store.loadEPG(startDate: Date(), hours: 1)   // an hour: the next check loads the guide in full
        XCTAssertEqual(lineup(of: source), ["Den TV 0", "Den TV 1"], "premise: the channels are loaded")
        XCTAssertEqual(guide(of: source), ["On Den TV 0", "On Den TV 1"], "premise: and their guide")

        source.isDown = true
        let asks = source.listAsked
        // A check that is already out is joined, not begun again: ask until one has asked the source since.
        for _ in 0..<20 where source.listAsked == asks { await store.refreshIfStale(maxAge: 0) }
        XCTAssertGreaterThan(source.listAsked, asks, "premise: a check asked the source for its channels, and it did not answer")

        XCTAssertEqual(lineup(of: source), ["Den TV 0", "Den TV 1"])
        XCTAssertEqual(guide(of: source), ["On Den TV 0", "On Den TV 1"], "the guide was loaded anew from a source that did not answer")
    }

    /// Refresh Channels in Settings refreshes the channels and then loads the guide in full, and an add of a
    /// source ends the same way. With every source down the channels are the ones kept, and that full load
    /// wrote what arrived over the guide: nothing. No full load of the guide is made of channels that no source
    /// answered for. Once a source answers again, its guide is loaded as before.
    func test_refreshChannels_whenEverySourceFails_leavesTheGuideAsItWas_andLoadsItAgainOnceOneAnswers() async {
        let store = LiveTVDataStore.shared
        let source = HeldSource("Den TV", channels: 2)
        source.tellsGuide = true
        install(source)
        await store.loadChannels()
        await store.loadEPG(startDate: Date(), hours: 1)
        XCTAssertEqual(lineup(of: source), ["Den TV 0", "Den TV 1"], "premise: the channels are loaded")
        XCTAssertEqual(guide(of: source), ["On Den TV 0", "On Den TV 1"], "premise: and their guide")

        source.isDown = true
        await store.refreshChannels()   // what the Refresh Channels row runs, in its order
        XCTAssertTrue(store.remediaFailed.contains(source.sourceId), "premise: the refresh failed for the source")
        await store.loadEPG()

        XCTAssertEqual(lineup(of: source), ["Den TV 0", "Den TV 1"])
        XCTAssertEqual(guide(of: source), ["On Den TV 0", "On Den TV 1"], "the guide was loaded anew from a source that did not answer")

        source.isDown = false
        let asked = source.guideAsked
        await store.refreshChannels()
        await store.loadEPG()
        XCTAssertGreaterThan(source.guideAsked, asked, "once the source answers again, Refresh Channels did not load its guide")
        XCTAssertEqual(guide(of: source), ["On Den TV 0", "On Den TV 1"])
    }

    /// A first load that fails has nothing to keep. The Guide showed a spinner for as long as it had no channel,
    /// whether or not anything was still loading, so the spinner never ended. It shows the app's own card for a
    /// page whose list failed, "Unable to Load", and the card's Try Again loads the channels.
    func test_theGuide_whoseFirstLoadFailed_saysUnableToLoad_andTryAgainLoadsIt() async throws {
        let store = LiveTVDataStore.shared
        XCTAssertTrue(store.channels.isEmpty, "premise: the store holds no channel a test before left")
        let source = HeldSource("Den TV", channels: 2)
        source.isDown = true
        install(source)

        let page = try await onScreen(UIHostingController(rootView: LiveTVContainerView()))
        func views(_ view: UIView) -> [UIView] { [view] + view.subviews.flatMap(views) }
        func cards() -> [HomeStateView] { views(page.view).compactMap { $0 as? HomeStateView } }
        // The page asks more than once as it opens. A press while a load is out joins that load, so the test
        // presses once the page is at rest on its card: nothing loading, and nothing asked for half a second.
        var asks = -1
        for _ in 0..<20 where cards().isEmpty || store.isLoadingChannels || asks != source.listAsked {
            asks = source.listAsked
            try? await Task.sleep(for: .milliseconds(500))
        }

        let card = try XCTUnwrap(cards().first, "the Guide says nothing of a load that failed: its spinner does not end")
        XCTAssertTrue(words(in: card).contains("Unable to Load"), "\(words(in: card))")
        let again = try XCTUnwrap(views(card).compactMap { $0 as? UIButton }.first { $0.title(for: .normal) == "Try Again" },
                                  "the card has no Try Again")

        source.isDown = false
        again.sendActions(for: .primaryActionTriggered)
        await eventually { source.listAsked > asks && !self.lineup(of: source).isEmpty && cards().isEmpty }

        XCTAssertGreaterThan(source.listAsked, asks, "Try Again asked the source for its channels")
        XCTAssertEqual(lineup(of: source), ["Den TV 0", "Den TV 1"], "and they are loaded")
        XCTAssertTrue(cards().isEmpty, "and the card gave way to the Guide")
    }

    /// Every card on a page, and every view under one.
    private func views(_ view: UIView) -> [UIView] { [view] + view.subviews.flatMap(views) }
    private func cards(on page: UIViewController) -> [HomeStateView] { views(page.view).compactMap { $0 as? HomeStateView } }

    /// With Combine Sources off in Settings each source has a Guide of its own. There Try Again did nothing
    /// while another source was fresh: it ran the check an arrival on Live TV runs, which asks nothing while
    /// the channels and the guide it has are new enough, so the card stood for up to half an hour. Try Again
    /// asks, whatever is fresh.
    func test_aSourcesOwnGuide_whoseFirstLoadFailed_isAskedAgainByTryAgain_thoughAnotherSourceIsFresh() async throws {
        let store = LiveTVDataStore.shared
        XCTAssertTrue(store.channels.isEmpty, "premise: the store holds no channel a test before left")
        let fresh = HeldSource("Up TV", channels: 2), down = HeldSource("Den TV", channels: 2)
        fresh.tellsGuide = true
        down.isDown = true
        install(fresh, down)

        let page = try await onScreen(UIHostingController(rootView: LiveTVContainerView(sourceIdFilter: down.sourceId)))
        // At rest on its card: nothing loading, and nothing asked for half a second.
        var asks = -1
        for _ in 0..<20 where cards(on: page).isEmpty || store.isLoadingChannels || store.isLoadingEPG || asks != down.listAsked {
            asks = down.listAsked
            try? await Task.sleep(for: .milliseconds(500))
        }
        let card = try XCTUnwrap(cards(on: page).first, "the Guide of a source whose load failed does not say so")
        XCTAssertEqual(lineup(of: fresh).count, 2, "premise: the other source's channels are loaded")
        XCTAssertFalse(store.isStale(), "premise: and they and their guide are fresh, so the check an arrival runs asks nothing")
        let again = try XCTUnwrap(views(card).compactMap { $0 as? UIButton }.first { $0.title(for: .normal) == "Try Again" },
                                  "the card has no Try Again")

        down.isDown = false
        again.sendActions(for: .primaryActionTriggered)
        await eventually { down.listAsked > asks && !self.lineup(of: down).isEmpty && self.cards(on: page).isEmpty }

        XCTAssertGreaterThan(down.listAsked, asks, "Try Again asked nothing: another source was fresh")
        XCTAssertEqual(lineup(of: down), ["Den TV 0", "Den TV 1"], "and its channels are loaded")
        XCTAssertTrue(cards(on: page).isEmpty, "and the card gave way to the Guide")
    }

    /// And only the Guide of a source that failed says so. A source that answered, with no channel of its own,
    /// said "Unable to Load" because another source had failed, and nothing Try Again asked could change that.
    func test_aSourcesOwnGuide_saysNothingOfALoadThatFailedForAnotherSource() async throws {
        let store = LiveTVDataStore.shared
        XCTAssertTrue(store.channels.isEmpty, "premise: the store holds no channel a test before left")
        let answers = HeldSource("Empty TV", channels: 0), down = HeldSource("Den TV", channels: 2)
        down.isDown = true
        install(answers, down)

        let page = try await onScreen(UIHostingController(rootView: LiveTVContainerView(sourceIdFilter: answers.sourceId)))
        // At rest: the failure is known, nothing is loading, and nothing was asked for half a second.
        var asks = -1
        for _ in 0..<20 where store.channelsError == nil || store.isLoadingChannels || asks != answers.listAsked + down.listAsked {
            asks = answers.listAsked + down.listAsked
            try? await Task.sleep(for: .milliseconds(500))
        }
        XCTAssertNotNil(store.channelsError, "premise: a load of the channels has failed, for the other source")
        XCTAssertFalse(store.isLoadingChannels, "premise: and no load is out")
        XCTAssertGreaterThan(answers.listAsked, 0, "premise: this source was asked, and answered")

        XCTAssertEqual(cards(on: page).flatMap(words(in:)), [], "the Guide of a source that answered says its load failed")

        // And the page is one that would say so: once its own source fails, it does.
        answers.isDown = true
        await store.refreshChannels()
        await eventually { !self.cards(on: page).isEmpty }
        XCTAssertFalse(cards(on: page).isEmpty, "premise: this Guide says so when its own source's load fails")
    }

    // MARK: - The Guide's card, and the shell's hand-over of focus

    /// The Guide as the app holds it: the page of a real shell, chosen as a tab is. A shell hands focus to the
    /// page it mounts for about a second, and after that only when the page tells it
    /// (`driveFocusIntoContent`). When that second ends with nothing on the page to take focus, focus is parked
    /// on the shell's edge, where Left and Menu still have a target, and stays there.
    private func guideInAShell() async throws -> (shell: RootShellViewController, guide: UIViewController) {
        let guide = UIHostingController(rootView: LiveTVContainerView())
        let shell = RootShellViewController()
        shell.makeContent = { $0 == .home ? UIViewController() : guide }
        _ = try await onScreen(shell)
        // The app's own window takes key back a moment after a test's window took it, and focus goes with the
        // key window. It is taken again here and never later: a window that is made key hands focus to its page,
        // which is what these tests are about.
        try? await Task.sleep(for: .milliseconds(100))
        if shell.view.window?.isKeyWindow == false { shell.view.window?.makeKey() }
        // As the sidebar's Live TV row does. The shell's first page is mounted before its sidebar is closed, and
        // is handed nothing.
        shell.applySelection(.liveTV(sourceId: nil))
        return (shell, guide)
    }

    /// The view that holds focus in `shell`'s window.
    private func focused(in shell: UIViewController) -> UIView? {
        var item: UIFocusEnvironment? = UIFocusSystem.focusSystem(for: shell.view)?.focusedItem
        while let current = item {
            if let view = current as? UIView { return view }
            item = current.parentFocusEnvironment
        }
        return nil
    }

    /// The card's button, as the page has it now: a card that comes back is another card.
    private func tryAgain(on page: UIViewController) -> UIButton? {
        cards(on: page).first.flatMap { card in
            views(card).compactMap { $0 as? UIButton }.first { $0.title(for: .normal) == "Try Again" }
        }
    }

    /// Whether Try Again holds focus, five seconds at most for it to.
    private func tryAgainTakesFocus(on page: UIViewController, in shell: UIViewController) async -> Bool {
        func holds() -> Bool { tryAgain(on: page).map { $0 === focused(in: shell) } ?? false }
        await eventually { holds() }
        return holds()
    }

    /// Whether something of the page holds focus, five seconds at most for it to.
    private func takesFocus(_ page: UIViewController, in shell: UIViewController) async -> Bool {
        func holds() -> Bool { focused(in: shell)?.isDescendant(of: page.view) ?? false }
        await eventually { holds() }
        return holds()
    }

    /// Waits until the shell's second is over with nothing on the page to take focus: longer than that second,
    /// and then until focus is parked on the shell's edge. What comes on the page now is handed focus only if
    /// the page says so. The test's window is the key one, so focus is this window's to hand over.
    private func theShellsSecondIsOver(_ shell: UIViewController, _ page: UIViewController,
                                       file: StaticString = #filePath, line: UInt = #line) async {
        func parked() -> Bool { focused(in: shell).map { !$0.isDescendant(of: page.view) } ?? false }
        try? await Task.sleep(for: .milliseconds(1300))
        await eventually { parked() }
        XCTAssertEqual(shell.view.window?.isKeyWindow, true, "premise: the test's window is the key one", file: file, line: line)
        XCTAssertTrue(parked(), "premise: focus is parked on the shell's edge: \(String(describing: focused(in: shell)))", file: file, line: line)
    }

    /// Waits until no load of the channels is out and `source` has not been asked for half a second: a press
    /// while a check is out joins that check, and asks nothing more.
    private func atRest(_ source: HeldSource) async {
        var asks = -1
        for _ in 0..<20 where LiveTVDataStore.shared.isLoadingChannels || asks != source.listAsked {
            asks = source.listAsked
            try? await Task.sleep(for: .milliseconds(500))
        }
    }

    /// A load that fails takes longer than the second the shell gives a page, as a rule: a source that cannot
    /// be reached is waited for. The card then came on screen with focus parked on the shell's edge, and Select
    /// did nothing until an arrow was pressed. The card tells the shell when it is on the page, as a page that
    /// has loaded does, and its Try Again takes focus.
    func test_theGuidesCard_takesFocus_thoughItsLoadFailedAfterTheShellStoppedHandingFocusOver() async throws {
        XCTAssertTrue(LiveTVDataStore.shared.channels.isEmpty, "premise: the store holds no channel a test before left")
        let source = HeldSource("Den TV", channels: 2)
        source.isDown = true
        source.holdsList = true
        install(source)
        let (shell, guide) = try await guideInAShell()
        await theShellsSecondIsOver(shell, guide)
        XCTAssertTrue(cards(on: guide).isEmpty, "premise: the load is still out, and the Guide shows its spinner")

        source.holdsList = false   // and the load fails
        await eventually { self.tryAgain(on: guide) != nil }
        await atRest(source)
        XCTAssertNotNil(tryAgain(on: guide), "premise: the Guide shows its card")
        let inFocus = await tryAgainTakesFocus(on: guide, in: shell)

        XCTAssertTrue(inFocus, "Try Again is not in focus: focus is on \(String(describing: focused(in: shell)))")
    }

    /// Nor did anything tell the shell when the Guide's channels arrived late. After a load that took longer
    /// than that second the Guide came on screen with nothing of it in focus, as the card did. The Guide tells
    /// the shell when its channels arrive.
    func test_theGuide_takesFocus_thoughItsChannelsArrivedAfterTheShellStoppedHandingFocusOver() async throws {
        XCTAssertTrue(LiveTVDataStore.shared.channels.isEmpty, "premise: the store holds no channel a test before left")
        let source = HeldSource("Den TV", channels: 2)
        source.holdsList = true
        install(source)
        let (shell, guide) = try await guideInAShell()
        await theShellsSecondIsOver(shell, guide)
        XCTAssertTrue(lineup(of: source).isEmpty, "premise: the load is still out")

        source.holdsList = false   // and the channels arrive
        await eventually { !self.lineup(of: source).isEmpty }
        XCTAssertEqual(lineup(of: source).count, 2, "premise: the channels are loaded")
        let inFocus = await takesFocus(guide, in: shell)

        XCTAssertTrue(inFocus, "nothing of the Guide is in focus: focus is on \(String(describing: focused(in: shell)))")
    }

    /// The card's button goes with the card while a load is out, and focus went to the shell's edge. Whatever
    /// the load brought then came on screen with nothing in focus: the card once more, or the Guide. That is
    /// how Live TV opened on a source that could not be reached, since the page asks more than once as it
    /// opens, and how every Try Again ended. The card tells the shell when it leaves a page that stays, and
    /// focus is handed to what comes.
    func test_whateverALoadBrings_onceTheCardHasGone_takesFocus_theCardOnceMore_orTheGuide() async throws {
        XCTAssertTrue(LiveTVDataStore.shared.channels.isEmpty, "premise: the store holds no channel a test before left")
        let source = HeldSource("Den TV", channels: 2)
        source.isDown = true
        install(source)
        let (shell, guide) = try await guideInAShell()
        await eventually { self.tryAgain(on: guide) != nil }
        await atRest(source)
        var inFocus = await tryAgainTakesFocus(on: guide, in: shell)
        XCTAssertTrue(inFocus, "as Live TV opens on a source that fails at once, Try Again is not in focus: focus is on \(String(describing: focused(in: shell)))")

        // Try Again, and a load that fails after longer than the shell's second.
        source.holdsList = true
        try XCTUnwrap(tryAgain(on: guide), "the Guide shows no card").sendActions(for: .primaryActionTriggered)
        await eventually { self.cards(on: guide).isEmpty }
        XCTAssertTrue(cards(on: guide).isEmpty, "premise: the card gave way to the spinner while the load is out")
        await theShellsSecondIsOver(shell, guide)
        source.holdsList = false
        await eventually { self.tryAgain(on: guide) != nil }
        await atRest(source)
        XCTAssertNotNil(tryAgain(on: guide), "premise: the card is back")
        inFocus = await tryAgainTakesFocus(on: guide, in: shell)
        XCTAssertTrue(inFocus, "after a retry that failed, Try Again is not in focus: focus is on \(String(describing: focused(in: shell)))")

        // Try Again, and a load that brings the channels after as long.
        source.isDown = false
        source.holdsList = true
        try XCTUnwrap(tryAgain(on: guide), "the Guide shows no card").sendActions(for: .primaryActionTriggered)
        await eventually { self.cards(on: guide).isEmpty }
        await theShellsSecondIsOver(shell, guide)
        source.holdsList = false
        await eventually { !self.lineup(of: source).isEmpty }
        XCTAssertEqual(lineup(of: source).count, 2, "premise: the channels are loaded")
        inFocus = await takesFocus(guide, in: shell)
        XCTAssertTrue(inFocus, "after a retry that brought the channels, nothing of the Guide is in focus: focus is on \(String(describing: focused(in: shell)))")
    }

    // MARK: - Changing a source

    /// A playlist of one channel, as a provider's link answers.
    private static let playlist = "#EXTM3U\n#EXTINF:-1 tvg-id=\"news\",News\nhttp://127.0.0.1:9/news.ts\n"

    /// An address on this Mac's loopback. Nothing listens on port 9, so a request that reaches the
    /// network is refused at once.
    private func address(_ name: String, _ ending: String = ".m3u") -> URL {
        URL(string: "http://127.0.0.1:9/\(name)-\(UUID().uuidString.prefix(8))\(ending)")!
    }

    /// What a source is saved with, as iCloud would carry it: its name, its addresses and its login.
    private func saved(_ id: String) -> LiveTVSyncBody? {
        LiveTVDataStore.shared.syncExports().first { $0.id == LiveTVDataStore.syncID(forSource: id) }
            .flatMap { SyncBodies.decode(LiveTVSyncBody.self, $0.body) }
    }

    /// The ids of the saved sources.
    private func savedSources() -> Set<String> {
        let prefix = LiveTVDataStore.syncID(forSource: "")
        return Set(LiveTVDataStore.shared.syncExports().map { String($0.id.dropFirst(prefix.count)) })
    }

    /// Whatever the test saves is taken away when it ends: its sources, the form it opened, and
    /// the answers it gave for the network. One thing stays: the id of a source that gave way is
    /// on this simulator's list of sources removed here (`CloudSync.signedOut`, with sync off),
    /// which is read only for a source that iCloud offers.
    private func leavesNothingBehind() {
        let before = savedSources()
        addTeardownBlock { @MainActor in
            for id in self.savedSources().subtracting(before) { await LiveTVDataStore.shared.removeSourceLocally(id: id) }
            SettingsContent.addSourceDraft = nil
            SettingsContent.pendingSourceDetail = nil
            URLProtocol.unregisterClass(MockURLProtocol.self)
            MockURLProtocol.reset()
        }
    }

    /// From here on a request for `link` is answered here, with a playlist or with `status`, and
    /// every other request of the app's own session fails at once.
    private func answer(_ link: URL, status: Int = 200) {
        URLProtocol.registerClass(MockURLProtocol.self)
        if status == 200 {
            MockURLProtocol.mockString(url: link, content: Self.playlist)
        } else {
            MockURLProtocol.mockHTTPError(url: link, statusCode: status)
        }
    }

    /// A playlist source of the user's own, added as its form adds one once its check has passed.
    private func added(playlist link: URL, guide: URL? = nil, name: String,
                       file: StaticString = #filePath, line: UInt = #line) async throws -> LiveTVDataStore.LiveTVSourceInfo {
        let store = LiveTVDataStore.shared
        await store.addM3USource(m3uURL: link, epgURL: guide, name: name)
        await listSettles(file: file, line: line)
        return try XCTUnwrap(store.sources.first { $0.id == LiveTVDataStore.m3uSourceId(for: link) },
                             "premise: the source is listed", file: file, line: line)
    }

    /// The source the store lists under `id`.
    private func listed(_ id: String, file: StaticString = #filePath, line: UInt = #line) async throws -> LiveTVDataStore.LiveTVSourceInfo {
        await listSettles(file: file, line: line)
        return try XCTUnwrap(LiveTVDataStore.shared.sources.first { $0.id == id }, "premise: the source is listed", file: file, line: line)
    }

    /// A channel of a source, as its playlist names one.
    private func channel(_ key: String, of source: String, _ type: LiveTVSourceType = .genericM3U) -> UnifiedChannel {
        UnifiedChannel(id: UnifiedChannel.makeId(sourceType: type, sourceId: source, channelId: key),
                       sourceType: type, sourceId: source, channelNumber: nil, name: key)
    }

    /// Marks `channel` a favourite for the test. The mark, wherever a save moved it, is gone when the test ends.
    private func favourite(_ channel: UnifiedChannel, movesTo other: UnifiedChannel? = nil) {
        let store = LiveTVDataStore.shared
        store.toggleFavorite(channel)
        addTeardownBlock { @MainActor in
            for marked in [channel, other].compactMap({ $0 }) where store.isFavorite(marked) { store.toggleFavorite(marked) }
        }
    }

    /// Select on a source's Edit Source row: the form it opens, and the form's fields.
    private func openedEdit(of source: LiveTVDataStore.LiveTVSourceInfo) throws -> (form: SettingsPage, draft: AddSourceDraft) {
        SettingsContent.pendingSourceDetail = source
        let row = try XCTUnwrap(SettingsContent.remediaRows(for: .liveTVSourceDetail).first { $0.id == "editSource" },
                                "the source's page has no Edit Source row")
        guard case .navigationAction(let form, _, let prepare) = row.kind else {
            XCTFail("Edit Source opens no page")
            throw CancellationError()
        }
        prepare()
        return (form, try XCTUnwrap(SettingsContent.addSourceDraft, "Edit Source gave its form nothing to show"))
    }

    /// A save that is to go through. A refusal is the test's failure, at the test's own line, in its own words
    /// and with the words the form would show.
    private func saves(_ draft: AddSourceDraft, as request: Any, _ what: String, file: StaticString = #filePath,
                       line: UInt = #line, _ add: () async -> Void) async {
        do {
            try await RemediaSourceEdit.saving(draft, as: request, add)
        } catch {
            XCTFail("\(what): \((error as? LiveTVConnectError)?.message ?? String(describing: error))", file: file, line: line)
        }
    }

    /// What a field of a form shows, by its row.
    private func shown(_ field: String, on form: SettingsPage) throws -> String {
        let row = try XCTUnwrap(SettingsContent.remediaRows(for: form).first { $0.id == field }, "the form has no \(field)")
        guard case .textEntry(let value, _, _, _, _, _, _, _) = row.kind else {
            XCTFail("\(field) is no text field")
            throw CancellationError()
        }
        return value()
    }

    /// Types `text` into a field of a form, as its keyboard does when it is done.
    private func type(_ text: String, into field: String, on form: SettingsPage) throws {
        let row = try XCTUnwrap(SettingsContent.remediaRows(for: form).first { $0.id == field }, "the form has no \(field)")
        guard case .textEntry(_, _, _, _, _, _, _, let set) = row.kind else {
            XCTFail("\(field) is no text field")
            throw CancellationError()
        }
        set(text)
    }

    /// Select on a form's last row, which runs the form's own check and add. `page` is the form's page,
    /// for a test that looks at the card a failed check shows.
    private func pressLastRow(of form: SettingsPage, on page: UIViewController = UIViewController()) throws {
        let row = try XCTUnwrap(SettingsContent.remediaRows(for: form).last, "the form has no rows")
        guard case .action(_, let handler) = row.kind else {
            XCTFail("the form's last row, \(row.id), is no button")
            throw CancellationError()
        }
        handler(page)
    }

    /// A form's page in a window of its own, so it can show a card. Handed over once the screen has shown the
    /// window, which is a moment after it is made: a card presented before that arrives late. Five seconds at
    /// most, and the test says so when the window was not shown by then.
    private func onScreen(_ form: SettingsPage) async throws -> SettingsPageViewController {
        try await onScreen(SettingsPageViewController(page: form))
    }

    /// The same for any screen: Settings itself, where a row is as wide as it is beside the left panel.
    private func onScreen<Screen: UIViewController>(_ page: Screen) async throws -> Screen {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let appWindow = scene.keyWindow
        let window = UIWindow(windowScene: scene)
        window.rootViewController = page
        window.makeKeyAndVisible()
        addTeardownBlock { @MainActor in
            page.presentedViewController?.dismiss(animated: false)
            window.isHidden = true
            appWindow?.makeKey()
        }
        page.view.layoutIfNeeded()
        await eventually { window.layer.presentation() != nil }
        XCTAssertNotNil(window.layer.presentation(), "premise: the screen has shown the form's window")
        return page
    }

    /// Puts a form's card away, at once where its OK fades it. Once it is fully on screen, which is in the
    /// window and no longer arriving (asked both ways UIKit says it: the card is not being presented, and no
    /// transition of its own is in progress): the card arrives in an animation that begins a moment after it
    /// is presented, and one that is dismissed before it has arrived can stay.
    private func putAway(_ card: UIViewController, on page: UIViewController) async {
        func arrived() -> Bool { card.viewIfLoaded?.window != nil && !card.isBeingPresented && card.transitionCoordinator == nil }
        await eventually { arrived() }
        XCTAssertTrue(arrived(), "premise: the card is fully on screen")
        card.dismiss(animated: false)
        await eventually { page.presentedViewController == nil }
        XCTAssertNil(page.presentedViewController, "premise: the card has gone")
    }

    /// Every word a view shows.
    private func words(in view: UIView) -> [String] {
        ((view as? UILabel)?.text.map { [$0] } ?? []) + view.subviews.flatMap(words(in:))
    }

    /// A source's page had no way to change what the source was added with. A provider's new
    /// link, a new password or a better name meant removing the source and adding it again, and
    /// its favourites went with it. The page of a source of the user's own has Edit Source, over
    /// Remove Source.
    func test_aSourcesPage_offersEditSource_rightOverRemoveSource() async throws {
        leavesNothingBehind()
        SettingsContent.pendingSourceDetail = try await added(playlist: address("den"), name: "Den TV")

        let rows = SettingsContent.remediaRows(for: .liveTVSourceDetail).map(\.id)

        XCTAssertEqual(Array(rows.suffix(3)), ["refreshChannels", "editSource", "removeSource"])
        XCTAssertNotNil(SettingsDescriptorStore.descriptor(for: "editSource"), "the left panel says what the row does")
    }

    /// A server's own Live TV comes and goes with its sign-in. It is not saved here, so there is
    /// nothing of it here to change, as there is nothing to remove.
    func test_aServersOwnLiveTV_offersNoEditSource() {
        SettingsContent.pendingSourceDetail = LiveTVDataStore.LiveTVSourceInfo(
            id: "jellyfin:stand-in", sourceType: .jellyfin, displayName: "Stand-in", channelCount: 3, isConnected: true, lastSync: nil)
        addTeardownBlock { @MainActor in SettingsContent.pendingSourceDetail = nil }

        let rows = SettingsContent.remediaRows(for: .liveTVSourceDetail).map(\.id)

        XCTAssertTrue(rows.contains("refreshChannels"), "premise: the page is the source's own: \(rows)")
        XCTAssertFalse(rows.contains("editSource"), "\(rows)")
        XCTAssertFalse(rows.contains("removeSource"), "\(rows)")
    }

    // MARK: - A server's own Live TV says whose it is

    /// A server's own Live TV, as its page and the list of sources are handed one.
    private func serversOwn(_ type: LiveTVSourceType = .jellyfin, id: String = "stand-in") -> LiveTVDataStore.LiveTVSourceInfo {
        LiveTVDataStore.LiveTVSourceInfo(id: "\(type.rawValue):\(id)", sourceType: type, displayName: "Stand-in Live TV",
                                         channelCount: 3, isConnected: true, lastSync: nil)
    }

    /// The page of a server's own Live TV has no Remove Source and no Edit Source: the source comes with the
    /// server's sign-in, and its playlist and guide are set up on the server. Nothing on the page said so, and
    /// it read as the page of a source that cannot be removed. Where Remove Source stands on the page of a source
    /// added here, this page ends by saying where its source is changed or removed. A line to read, which
    /// cannot be selected. The page of a source added here still ends in Remove Source:
    /// `test_aSourcesPage_offersEditSource_rightOverRemoveSource`.
    func test_aServersOwnLiveTVPage_endsBySayingWhereItIsChangedOrRemoved() throws {
        addTeardownBlock { @MainActor in SettingsContent.pendingSourceDetail = nil }
        XCTAssertNil(JellyfinLiveTVProvider.hiddenSource, "premise: a test before left a server's Live TV switched off, whose page is its switch alone")
        SettingsContent.pendingSourceDetail = serversOwn()

        let rows = SettingsContent.remediaRows(for: .liveTVSourceDetail)

        XCTAssertEqual(Array(rows.map(\.id).suffix(2)), ["refreshChannels", "src_changedIn"])
        let last = try XCTUnwrap(rows.last)
        XCTAssertEqual(last.title, "Change or Remove")
        XCTAssertFalse(last.isFocusable, "the line can be selected")
        guard case .info(let value) = last.kind else { return XCTFail("the line is no line to read") }
        XCTAssertEqual(value(), "In Jellyfin")
    }

    /// Switched off, a server's own Live TV has a page of one row, its switch, and stays so.
    func test_aServersOwnLiveTV_switchedOff_hasItsSwitchAlone() {
        let source = serversOwn()
        JellyfinLiveTVProvider.hiddenSource = source
        SettingsContent.pendingSourceDetail = source
        addTeardownBlock { @MainActor in
            JellyfinLiveTVProvider.hiddenSource = nil
            SettingsContent.pendingSourceDetail = nil
        }

        XCTAssertEqual(SettingsContent.remediaRows(for: .liveTVSourceDetail).map(\.id), ["src_showInLiveTV"])
    }

    /// Beside the switch of a server's own Live TV the left panel said "Off hides this server's channels from
    /// Live TV." It says whose channels these are, which is why the page has nothing to remove, and that Off
    /// is how they leave Live TV. It does not say "here": the switch is a setting iCloud Sync carries
    /// (`SyncCatalog`), so with sync on, Off takes them out of Live TV on his other Apple TVs too.
    func test_theSwitchOfAServersOwnLiveTV_saysWhoseChannelsTheseAre_andWhatOffDoes() {
        XCTAssertEqual(SettingsDescriptorStore.descriptor(for: "src_showInLiveTV")?.description,
                       "These are your server's own channels. Off takes them out of Live TV. The server's libraries stay.")
    }

    /// In the list of sources the left panel said nothing of the source in focus. It says what the row is: a
    /// server's own Live TV, which is listed because of the sign-in and shown or hidden on its page, or a
    /// source added here, which its page changes or removes.
    func test_inTheListOfSources_theLeftPanelSaysWhatTheSourceInFocusIs() async {
        let added = HeldSource("Den TV"), own = HeldSource("Stand-in Live TV", kind: .jellyfin)
        let off = serversOwn(id: "switched-off")
        install(added)
        LiveTVDataStore.shared.setServerSource(own, of: .jellyfin)
        JellyfinLiveTVProvider.hiddenSource = off
        addTeardownBlock { @MainActor in
            LiveTVDataStore.shared.setServerSource(nil, of: .jellyfin)
            JellyfinLiveTVProvider.hiddenSource = nil
        }
        let ids = [added.sourceId, own.sourceId, off.id]
        func listed() -> Bool {
            let rows = Set(SettingsContent.remediaRows(for: .iptv).map(\.id))
            return ids.allSatisfy { rows.contains("src_\($0)") }
        }
        await eventually { listed() }
        XCTAssertTrue(listed(), "premise: the list of sources has a row for each of the three")
        func says(_ id: String) -> String? { SettingsDescriptorStore.descriptor(for: "src_\(id)")?.description }

        XCTAssertEqual(says(added.sourceId), "A source you added. Select to change or remove it.")
        let servers = "Your server's own Live TV, listed because you are signed in to it. Select to show or hide it."
        XCTAssertEqual(says(own.sourceId), servers)
        XCTAssertEqual(says(off.id), servers, "switched off, it is still a row of the list")
        XCTAssertNil(says("no-such-source"), "an id of no row of the list")
        XCTAssertNil(SettingsDescriptorStore.descriptor(for: "src_status"), "a line of a source's page is no source")
    }

    /// A row never shortens its value: its title gives way, as iCloud Sync's did in French ("Synchronisati…").
    /// The line's title is whole beside the longest server's name, in Settings' own row, as wide as it is
    /// beside the left panel, in each of the app's languages.
    func test_theLineThatSaysWhere_showsItsTitleWhole_inEveryLanguage() async throws {
        SettingsContent.pendingSourceDetail = serversOwn()
        addTeardownBlock { @MainActor in SettingsContent.pendingSourceDetail = nil }
        let settings = try await onScreen(SettingsContainerViewController(rootPage: .liveTVSourceDetail))
        func views(_ view: UIView) -> [UIView] { [view] + view.subviews.flatMap(views) }
        let index = try XCTUnwrap(SettingsContent.remediaRows(for: .liveTVSourceDetail).firstIndex { $0.id == "src_changedIn" },
                                  "the page has no such line")
        let list = try XCTUnwrap(views(settings.view).compactMap { $0 as? UICollectionView }.first, "Settings shows no list")
        list.layoutIfNeeded()
        let cell = try XCTUnwrap(list.cellForItem(at: IndexPath(item: index, section: 0)) as? SettingsCell, "the line has no row")
        /// How much of a title's own width the row gives it, beside a value.
        func room(for title: String, beside value: String) throws -> (has: CGFloat, wants: CGFloat) {
            cell.configure(title: title, value: value, showsChevron: false, destructive: false)
            cell.applyAppearance(focused: false)
            cell.layoutIfNeeded()
            let label = try XCTUnwrap(views(cell).compactMap { $0 as? UILabel }.first { $0.text == title }, "the row shows no title")
            return (label.bounds.width, label.intrinsicContentSize.width)
        }
        // The measure itself: a value too long for any row does cut the title here.
        let crowded = try room(for: "Change or Remove", beside: String(repeating: "W", count: 30))
        XCTAssertLessThan(crowded.has, crowded.wants - 1, "premise: this row is wider than the one on screen, so nothing is measured")

        for language in ["en", "de", "el", "es", "fr", "it", "nl", "pt-BR"] {
            let bundle = try XCTUnwrap(Bundle.main.path(forResource: language, ofType: "lproj").flatMap(Bundle.init(path:)), "the app is not in \(language)")
            // English is the key itself, or the words the code gives its key: the built app need keep neither.
            let title = bundle.localizedString(forKey: "Change or Remove", value: "Change or Remove", table: nil)
            let value = String(format: bundle.localizedString(forKey: "source.changedIn", value: "In %@", table: nil), "Jellyfin")
            if language != "en" { XCTAssertNotEqual(title, "Change or Remove", "the line is not translated into \(language)") }
            XCTAssertTrue(value.contains("Jellyfin"), "\(language) does not name the server: \(value)")
            let given = try room(for: title, beside: value)
            XCTAssertGreaterThanOrEqual(given.has + 0.5, given.wants, "\(language): \"\(title)\" is cut beside \"\(value)\"")
        }
    }

    /// Edit Source opens the form the source was added with, and the form shows what the source
    /// was added with. Its last row saves, where the same form says Add Source for a new source.
    func test_editSource_opensThePlaylistForm_filledIn_andItsLastRowSaves() async throws {
        leavesNothingBehind()
        let link = address("den"), guide = address("guide", ".xml")
        let source = try await added(playlist: link, guide: guide, name: "Den TV")

        let edit = try openedEdit(of: source)

        XCTAssertEqual(edit.form, .addPlaylistURL)
        XCTAssertEqual(try shown("m3uURLField", on: edit.form), link.absoluteString)
        XCTAssertEqual(try shown("epgURLField", on: edit.form), guide.absoluteString)
        XCTAssertEqual(try shown("displayNameField", on: edit.form), "Den TV")
        let last = try XCTUnwrap(SettingsContent.remediaRows(for: edit.form).last)
        XCTAssertEqual(last.id, "saveSource")
        XCTAssertEqual(last.title, "Save")
        XCTAssertNotNil(SettingsDescriptorStore.descriptor(for: "saveSource"), "the left panel says what the row does")
        edit.draft.status = .checking
        XCTAssertEqual(SettingsContent.remediaRows(for: edit.form).last?.title, "Checking…",
                       "and while its check is out the row says so, as the row that adds does")
    }

    /// The form shows the source as it is when the form opens, not as it was when its page drew
    /// its rows: a source that iCloud changed in between, from another device, is not put back to
    /// what this page first saw by the next Save.
    func test_editSource_showsTheSourceAsItIsWhenTheFormOpens() async throws {
        leavesNothingBehind()
        let link = address("den")
        SettingsContent.pendingSourceDetail = try await added(playlist: link, name: "Den TV")
        let row = try XCTUnwrap(SettingsContent.remediaRows(for: .liveTVSourceDetail).first { $0.id == "editSource" })
        guard case .navigationAction(let form, _, let prepare) = row.kind else { return XCTFail("Edit Source opens no page") }

        await LiveTVDataStore.shared.addM3USource(m3uURL: link, epgURL: nil, name: "Lounge TV")   // changed since, under its id
        prepare()

        XCTAssertEqual(try shown("displayNameField", on: form), "Lounge TV")
    }

    /// The same for the other kinds, each on its own form. A provider login shows its password
    /// (as dots, on screen). A Dispatcharr source kept a key, not the password it was traded for,
    /// so its sign-in shows empty.
    func test_editSource_opensEachKindsOwnForm_filledIn_andADispatcharrSignInShowsEmpty() async throws {
        leavesNothingBehind()
        let store = LiveTVDataStore.shared
        let provider = XtreamAccount(server: address("provider", ""), username: "den", password: "secret-1")
        await store.addXtreamSource(account: provider, name: "Provider")
        let tuner = TvheadendAccount(server: address("tuner", ""), username: "den", password: "secret-2")
        await store.addTvheadendSource(account: tuner, name: "Tuner")
        let server = address("server", "")
        await store.addDispatcharrSource(baseURL: server, name: "Server", apiToken: "key-3", channelProfile: "Kids")

        var edit = try await openedEdit(of: listed(LiveTVDataStore.xtreamSourceId(for: provider)))
        XCTAssertEqual(edit.form, .addXtream)
        XCTAssertEqual([try shown("xtreamServerField", on: edit.form), try shown("xtreamUsernameField", on: edit.form),
                        try shown("xtreamPasswordField", on: edit.form), try shown("displayNameField", on: edit.form)],
                       [provider.server.absoluteString, "den", "secret-1", "Provider"])
        XCTAssertEqual(SettingsContent.remediaRows(for: edit.form).last?.id, "saveSource", "and its last row saves")

        edit = try await openedEdit(of: listed(LiveTVDataStore.tvheadendSourceId(for: tuner)))
        XCTAssertEqual(edit.form, .addTvheadend)
        XCTAssertEqual([try shown("tvhServerField", on: edit.form), try shown("tvhUsernameField", on: edit.form),
                        try shown("tvhPasswordField", on: edit.form), try shown("displayNameField", on: edit.form)],
                       [tuner.server.absoluteString, "den", "secret-2", "Tuner"])
        XCTAssertEqual(SettingsContent.remediaRows(for: edit.form).last?.id, "saveSource", "and its last row saves")

        edit = try await openedEdit(of: listed("dispatcharr:\(server.absoluteString)"))
        XCTAssertEqual(edit.form, .addDispatcharr)
        XCTAssertEqual([try shown("serverURL", on: edit.form), try shown("usernameField", on: edit.form),
                        try shown("passwordField", on: edit.form), try shown("channelProfileField", on: edit.form),
                        try shown("displayNameField", on: edit.form)],
                       [server.absoluteString, "", "", "Kids", "Server"])
        XCTAssertEqual(SettingsContent.remediaRows(for: edit.form).last?.id, "saveSource", "and its last row saves")
    }

    /// A source's page can outlive its source: removed on another device, or saved under another
    /// address by a save that was still out. Edit Source there has nothing to fill a form in with,
    /// and a form that said Save would save nothing that is there: it opens the form a source is
    /// added with.
    func test_editSource_onThePageOfASourceThatHasGone_opensTheFormASourceIsAddedWith() async throws {
        leavesNothingBehind()
        let den = try await added(playlist: address("den"), name: "Den TV")
        SettingsContent.pendingSourceDetail = den
        let row = try XCTUnwrap(SettingsContent.remediaRows(for: .liveTVSourceDetail).first { $0.id == "editSource" })
        guard case .navigationAction(let form, _, let prepare) = row.kind else { return XCTFail("Edit Source opens no page") }
        await LiveTVDataStore.shared.removeSourceLocally(id: den.id)   // while its page is up

        prepare()

        XCTAssertEqual(try shown("m3uURLField", on: form), "", "the form is empty")
        XCTAssertEqual(SettingsContent.remediaRows(for: form).last?.id, "addSourceConfirm", "and its last row adds")
    }

    /// The form a source is added with is the form it is changed with. Reached from Add Live TV
    /// Source it still adds, also right after an edit was opened and left, and what it adds is
    /// not held to the rule for a source that is being changed: adding under a link that is in
    /// use is the store's own "add it again".
    func test_theFormASourceIsAddedWith_stillAdds_afterAnEditWasOpenedAndLeft() async throws {
        leavesNothingBehind()
        let lounge = address("lounge")
        _ = try await added(playlist: lounge, name: "Lounge TV")
        let den = try await added(playlist: address("den"), name: "Den TV")
        _ = try openedEdit(of: den)

        // Back out of the form, and in through Add Live TV Source, Playlist URL.
        SettingsContent.resetAddSourceFlow()
        let picked = try XCTUnwrap(SettingsContent.remediaRows(for: .addLiveTVSource).first { $0.id == "addPlaylistURL" })
        guard case .navigationAction(_, _, let prepare) = picked.kind else { return XCTFail("the picker's row opens no page") }
        prepare()

        XCTAssertEqual(try shown("m3uURLField", on: .addPlaylistURL), "", "the form is empty")
        let last = try XCTUnwrap(SettingsContent.remediaRows(for: .addPlaylistURL).last)
        XCTAssertEqual(last.id, "addSourceConfirm")
        XCTAssertEqual(last.title, "Add Source")

        // What it adds is a source of its own: the source whose form was opened and left stays, though the
        // link is another one. Saved as the form's own save does it once its check has passed.
        let store = LiveTVDataStore.shared
        let adding = try XCTUnwrap(SettingsContent.addSourceDraft)
        let new = try LiveTVSourceConnector.playlistRequest(m3uURL: address("kitchen").absoluteString, epgURL: "")
        try await RemediaSourceEdit.saving(adding, as: new) {
            await store.addM3USource(m3uURL: new.m3uURL, epgURL: new.epgURL, name: "Kitchen TV")
        }
        XCTAssertTrue(store.hasSource(id: den.id), "the source whose form was left is still there")
        XCTAssertTrue(store.hasSource(id: LiveTVDataStore.m3uSourceId(for: new.m3uURL)), "beside the one that was added")
        // And a link another source has is the store's own "add it again": only a source that is being changed is refused it.
        let again = try LiveTVSourceConnector.playlistRequest(m3uURL: lounge.absoluteString, epgURL: "")
        var reached = false
        try await RemediaSourceEdit.saving(adding, as: again) { reached = true }
        XCTAssertTrue(reached, "a link another source has is not refused of a source that is being added")
    }

    /// A source is kept by an id made of its address, so a source saved under a new link is
    /// another source to the store. To its user it is the one it was: the old one gives way, the
    /// new one has its name (not "Den TV 2", which a second source of that name is given), and a
    /// favourite stays a favourite, since a channel is told apart by its own name in the playlist.
    /// Through the form's own last row, so its check and add run as they do on an Apple TV.
    func test_aSourceSavedUnderANewLink_takesThePlaceOfTheOneItWas_withItsNameAndItsFavourites() async throws {
        leavesNothingBehind()
        let store = LiveTVDataStore.shared
        let old = address("den"), new = address("den-moved")
        let source = try await added(playlist: old, name: "Den TV")
        XCTAssertNotNil(KeychainHelper.get(LiveTVDataStore.playlistURLKey(sourceId: source.id)), "premise: its link is in the Keychain")
        let moved = LiveTVDataStore.m3uSourceId(for: new)
        favourite(channel("news", of: source.id), movesTo: channel("news", of: moved))
        answer(new)

        let edit = try openedEdit(of: source)
        try type(new.absoluteString, into: "m3uURLField", on: edit.form)
        try pressLastRow(of: edit.form)
        await eventually(10) { SettingsContent.addSourceDraft == nil }   // the form lets go of its fields when its save is over
        XCTAssertNil(SettingsContent.addSourceDraft, "premise: the save is over")
        await listSettles()

        XCTAssertTrue(store.hasSource(id: moved), "the source is there under its new link")
        XCTAssertFalse(store.hasSource(id: source.id), "and the one it was has given way")
        XCTAssertEqual(store.sources.filter { $0.id == moved || $0.id == source.id }.map(\.displayName), ["Den TV"], "under the name it had")
        XCTAssertEqual(saved(moved)?.m3uURL, new.absoluteString)
        XCTAssertNil(saved(source.id), "nothing is kept of the old link")
        XCTAssertNil(KeychainHelper.get(LiveTVDataStore.playlistURLKey(sourceId: source.id)), "in the Keychain neither")
        XCTAssertTrue(store.isFavorite(channel("news", of: moved)), "its favourite is still one")
        XCTAssertFalse(store.favoriteIds.contains(channel("news", of: source.id).id), "under the id the channel has now")
    }

    /// A source that is removed leaves its channels' places saved, so the same source added again
    /// finds its favourites. A source that moves to such an address brings places of its own, and
    /// a channel both held a place for is then listed once: a row cannot hold a channel twice.
    func test_aChannelBothIdsHeldAPlaceFor_isListedOnce_whenASourceMoves() async throws {
        leavesNothingBehind()
        let store = LiveTVDataStore.shared
        let source = try await added(playlist: address("den"), name: "Den TV")
        let moved = LiveTVDataStore.m3uSourceId(for: address("den-moved"))
        let recents = store.userDefaults.stringArray(forKey: "liveTVRecentChannelIds")
        addTeardownBlock { @MainActor in
            store.userDefaults.set(recents, forKey: "liveTVRecentChannelIds")
            store.remediaMoveChannels(ofSource: source.id, to: moved)   // the store reads them again, as they were
        }
        for news in [channel("news", of: moved), channel("news", of: source.id)] {
            favourite(news)
            store.beganWatching(news).cancel()
        }

        store.remediaMoveChannels(ofSource: source.id, to: moved)

        let id = channel("news", of: moved).id
        XCTAssertEqual(store.favoriteIds.filter { $0 == id }.count, 1, "a favourite once")
        XCTAssertEqual(store.recentChannelIds.filter { $0 == id }.count, 1, "and watched lately once")
        XCTAssertFalse((store.favoriteIds + store.recentChannelIds).contains(channel("news", of: source.id).id),
                       "nothing is kept under the id the source had")
        // And so it is saved: what is in hand is read from what is saved when the app next starts.
        XCTAssertEqual(store.userDefaults.stringArray(forKey: "liveTVFavoriteChannelIds")?.filter { $0 == id }.count, 1, "saved as a favourite once")
        XCTAssertEqual(store.userDefaults.stringArray(forKey: "liveTVRecentChannelIds")?.filter { $0 == id }.count, 1, "and as watched lately once")
    }

    /// A move makes no list that was never saved. The two lists of favourites ride iCloud where
    /// sync is on, and an empty list written where none was saved would reach the other devices
    /// as a choice. First with nothing saved at all: none of the five things a move reads is
    /// made. Then with a favourite to move, which shows that a move was made: a favourite is
    /// saved in the favourites' own list, so that one is there, and the other four still are not.
    func test_aSourcesMove_makesNoListThatWasNeverSaved() async throws {
        leavesNothingBehind()
        let store = LiveTVDataStore.shared
        let source = try await added(playlist: address("den"), name: "Den TV")
        let moved = LiveTVDataStore.m3uSourceId(for: address("den-moved"))
        let lists = ["liveTVFavoriteChannelIds", "liveTVUnfavoritedChannelIds", "liveTVRecentChannelIds", "liveTVEventSlotChannelIds"]
        let were = lists.map { store.userDefaults.stringArray(forKey: $0) }
        let learnt = store.userDefaults.data(forKey: "liveTVViewings")
        addTeardownBlock { @MainActor in
            for (key, was) in zip(lists, were) { store.userDefaults.set(was, forKey: key) }
            store.userDefaults.set(learnt, forKey: "liveTVViewings")
            store.remediaMoveChannels(ofSource: source.id, to: moved)   // the store reads them again, as they were
        }
        let keys = lists + ["liveTVViewings"]
        keys.forEach(store.userDefaults.removeObject(forKey:))

        store.remediaMoveChannels(ofSource: source.id, to: moved)

        for key in keys { XCTAssertNil(store.userDefaults.object(forKey: key), "nothing was saved, and \(key) is not made") }

        favourite(channel("news", of: source.id), movesTo: channel("news", of: moved))
        let others = keys.dropFirst()
        others.forEach(store.userDefaults.removeObject(forKey:))   // after the favourite: marking one writes the list of those taken off

        store.remediaMoveChannels(ofSource: source.id, to: moved)

        XCTAssertTrue(store.isFavorite(channel("news", of: moved)), "premise: the move was made")
        for key in others { XCTAssertNil(store.userDefaults.object(forKey: key), "\(key) was never saved, and is not made") }
    }

    /// Every place a channel has moves with its source: also a favourite of its server's that was
    /// taken off here, an event slot, and what For You learnt. And what the store has in hand is
    /// what is saved: left as it was read at launch, the next viewing written would put the old
    /// ids back.
    func test_aSourcesMove_takesEveryPlaceItsChannelsHave_inHandAndSaved() async throws {
        leavesNothingBehind()
        let store = LiveTVDataStore.shared
        let source = try await added(playlist: address("den"), name: "Den TV")
        let from = source.id, moved = LiveTVDataStore.m3uSourceId(for: address("den-moved"))
        let old = channel("news", of: from).id, new = channel("news", of: moved).id
        let takenOff = store.userDefaults.stringArray(forKey: "liveTVUnfavoritedChannelIds")
        let slots = store.userDefaults.stringArray(forKey: "liveTVEventSlotChannelIds")
        let learnt = store.userDefaults.data(forKey: "liveTVViewings")
        addTeardownBlock { @MainActor in
            store.userDefaults.set(takenOff, forKey: "liveTVUnfavoritedChannelIds")
            store.userDefaults.set(slots, forKey: "liveTVEventSlotChannelIds")
            store.userDefaults.set(learnt, forKey: "liveTVViewings")
            store.remediaMoveChannels(ofSource: from, to: moved)   // the store reads them again, as they were
        }
        store.userDefaults.set([old], forKey: "liveTVUnfavoritedChannelIds")
        store.userDefaults.set([old], forKey: "liveTVEventSlotChannelIds")
        let watched = [LiveViewing(channelId: old, at: Date(), title: "News", labels: [], genre: nil)]
        store.userDefaults.set(try JSONEncoder().encode(watched), forKey: "liveTVViewings")

        store.remediaMoveChannels(ofSource: from, to: moved)

        XCTAssertEqual(store.unfavoritedIds, [new], "a favourite of its server's that was taken off here")
        XCTAssertEqual(store.eventSlotIds, [new], "an event slot")
        XCTAssertEqual(store.viewings.map(\.channelId), [new], "and what For You learnt, in hand")
        XCTAssertEqual(store.userDefaults.stringArray(forKey: "liveTVEventSlotChannelIds"), [new], "as it is saved")
    }

    /// A place is a source's by the start of its id, and a Dispatcharr source's id is its address.
    /// One named with no port is then the start of another on the same host named with one. The
    /// other's favourites are the other's and stay, and this one's own move with it: they did
    /// not, for as long as nothing moved once another source's id began with this one's.
    func test_movingASource_movesItsOwnPlaces_andLeavesAlone_thoseOfAnotherWhoseIdBeginsWithItsOwn() async throws {
        leavesNothingBehind()
        let store = LiveTVDataStore.shared
        let short = address("server", "")
        let long = try XCTUnwrap(URL(string: short.absoluteString + ":9191"))
        await store.addDispatcharrSource(baseURL: short, name: "Server", apiToken: nil, channelProfile: nil)
        await store.addDispatcharrSource(baseURL: long, name: "Other", apiToken: nil, channelProfile: nil)
        let from = "dispatcharr:\(short.absoluteString)", moved = "dispatcharr:\(address("moved", "").absoluteString)"
        let other = channel("news", of: "dispatcharr:\(long.absoluteString)", .dispatcharr)
        favourite(other)
        favourite(channel("news", of: from, .dispatcharr), movesTo: channel("news", of: moved, .dispatcharr))

        store.remediaMoveChannels(ofSource: from, to: moved)

        XCTAssertTrue(store.isFavorite(other), "the other server's favourite is as it was")
        XCTAssertTrue(store.isFavorite(channel("news", of: moved, .dispatcharr)), "and this one's own has moved with it")
        XCTAssertFalse(store.isFavorite(channel("news", of: from, .dispatcharr)), "under the id the channel has now")
    }

    /// The commonest change to a server's address is a port, and then the id the source has now
    /// begins with the id it had. Its favourites move all the same, and a place the address with
    /// the port already held (a source was there before, and a removed source's places are kept)
    /// is as it was. Through `saving`, as the form's own save runs its add, with one server.
    func test_aServerSavedUnderItsAddressWithAPort_keepsItsFavourites() async throws {
        leavesNothingBehind()
        let store = LiveTVDataStore.shared
        let short = address("server", "")
        await store.addDispatcharrSource(baseURL: short, name: "Server", apiToken: nil, channelProfile: nil)
        let old = "dispatcharr:\(short.absoluteString)"

        let draft = try await openedEdit(of: listed(old)).draft
        draft.serverURL = short.absoluteString + ":9191"
        let request = try LiveTVSourceConnector().serverRequest(address: draft.serverURL, username: draft.username,
                                                                password: draft.password, channelProfile: draft.channelProfile)
        let new = "dispatcharr:\(request.baseURL.absoluteString)"
        XCTAssertTrue(new.hasPrefix(old + ":"), "premise: the id it is saved under begins with the id it had")
        favourite(channel("news", of: old, .dispatcharr), movesTo: channel("news", of: new, .dispatcharr))
        favourite(channel("sport", of: new, .dispatcharr))
        try await RemediaSourceEdit.saving(draft, as: request) {
            await store.addDispatcharrSource(baseURL: request.baseURL, name: draft.displayName, apiToken: nil,
                                             channelProfile: request.channelProfile)
        }

        XCTAssertTrue(store.hasSource(id: new) && !store.hasSource(id: old), "premise: the server it was has given way")
        XCTAssertTrue(store.isFavorite(channel("news", of: new, .dispatcharr)), "its favourite is still one")
        XCTAssertTrue(store.isFavorite(channel("sport", of: new, .dispatcharr)), "and a place the address with the port held is as it was")
        XCTAssertEqual(store.favoriteIds.filter { $0.contains(short.absoluteString) }.count, 2, "\(store.favoriteIds)")
    }

    /// A source saved under the link it has is changed where it is: its name and its guide are
    /// the form's, and nothing is added or taken away.
    func test_aSourceSavedUnderTheLinkItHas_isChangedInPlace() async throws {
        leavesNothingBehind()
        let store = LiveTVDataStore.shared
        let link = address("den"), guide = address("guide", ".xml")
        let source = try await added(playlist: link, name: "Den TV")
        favourite(channel("news", of: source.id))
        let before = savedSources()
        answer(link)

        let edit = try openedEdit(of: source)
        try type("Lounge TV", into: "displayNameField", on: edit.form)
        try type(guide.absoluteString, into: "epgURLField", on: edit.form)
        try pressLastRow(of: edit.form)
        await eventually(10) { SettingsContent.addSourceDraft == nil }
        XCTAssertNil(SettingsContent.addSourceDraft, "premise: the save is over")
        await listSettles()

        XCTAssertEqual(store.sources.first { $0.id == source.id }?.displayName, "Lounge TV")
        XCTAssertEqual(saved(source.id)?.epgURL, guide.absoluteString)
        XCTAssertEqual(saved(source.id)?.m3uURL, link.absoluteString)
        XCTAssertEqual(savedSources(), before, "no source was added, and none taken away")
        XCTAssertTrue(store.isFavorite(channel("news", of: source.id)), "its favourite is still one")
        XCTAssertEqual(RemediaSourceEdit.failureTitle("Couldn't Add Source", for: edit.draft), "Couldn't Add Source",
                       "and the form's fields are let go when its save is over: they are no longer a source's")
    }

    /// What does not connect is not saved: the source stays as it was, and the form still holds
    /// what was typed and still saves, so the link can be put right and tried again. The card that
    /// says why says the source was not saved, where it used to say it was not added, which it was
    /// long ago (seen in the walk).
    func test_aSaveWhoseCheckFails_leavesTheSourceAsItWas_andTheFormStillSaves() async throws {
        leavesNothingBehind()
        let store = LiveTVDataStore.shared
        let old = address("den"), dead = address("den-dead")
        let source = try await added(playlist: old, name: "Den TV")
        answer(dead, status: 404)

        let edit = try openedEdit(of: source)
        let page = try await onScreen(edit.form)
        try type(dead.absoluteString, into: "m3uURLField", on: edit.form)
        try pressLastRow(of: edit.form, on: page)
        XCTAssertEqual(edit.draft.status, .checking, "premise: the check is out")
        await eventually(10) { edit.draft.status == .idle && page.presentedViewController != nil }

        XCTAssertEqual(edit.draft.status, .idle, "premise: the check is over")
        let card = try XCTUnwrap(page.presentedViewController as? ConfirmationPopupViewController, "a card says why")
        XCTAssertTrue(words(in: card.view).contains("Couldn't Save Source"), "\(words(in: card.view))")
        XCTAssertEqual(RemediaSourceEdit.failureTitle("Couldn't Add Source", for: AddSourceDraft()), "Couldn't Add Source",
                       "a source that is being added still reads as before")
        XCTAssertTrue(store.hasSource(id: source.id), "the source is still there")
        XCTAssertEqual(saved(source.id)?.m3uURL, old.absoluteString, "with the link it had")
        XCTAssertFalse(store.hasSource(id: LiveTVDataStore.m3uSourceId(for: dead)), "and nothing was saved under the dead link")
        XCTAssertEqual(try shown("m3uURLField", on: edit.form), dead.absoluteString, "the form holds what was typed")
        XCTAssertEqual(SettingsContent.remediaRows(for: edit.form).last?.id, "saveSource", "and still saves")

        // The provider's link works again: the same form, saved again, is not held to the save that failed.
        await putAway(card, on: page)
        answer(dead)
        try pressLastRow(of: edit.form, on: page)
        await eventually(10) { SettingsContent.addSourceDraft == nil }
        XCTAssertTrue(store.hasSource(id: LiveTVDataStore.m3uSourceId(for: dead)), "saved again once the link works, it is saved")
        XCTAssertFalse(store.hasSource(id: source.id), "and the source it was has given way")
    }

    /// A form saved with nothing changed saves the source under the id it has, whatever its kind:
    /// the address a source was saved with reads back as the address it was typed as. Each form's
    /// fields are read as its own last row reads them, and saved as its check saves them.
    func test_aFormSavedWithNothingChanged_savesTheSourceWhereItIs_whateverItsKind() async throws {
        leavesNothingBehind()
        let store = LiveTVDataStore.shared
        let connector = LiveTVSourceConnector()
        let start = savedSources()
        let provider = XtreamAccount(server: address("provider", ""), username: "den", password: "secret-1")
        await store.addXtreamSource(account: provider, name: "Provider")
        let tuner = TvheadendAccount(server: address("tuner", ""), username: "den", password: "secret-2")
        await store.addTvheadendSource(account: tuner, name: "Tuner")
        let server = address("server", "")
        await store.addDispatcharrSource(baseURL: server, name: "Server", apiToken: nil, channelProfile: "Kids")
        let link = address("den")
        await store.addM3USource(m3uURL: link, epgURL: nil, name: "Den TV")
        let before = savedSources()
        XCTAssertEqual(before.subtracting(start).count, 4, "premise: four sources, one of each kind")

        var draft = try await openedEdit(of: listed(LiveTVDataStore.xtreamSourceId(for: provider))).draft
        let login = try connector.xtreamRequest(address: draft.serverURL, username: draft.username, password: draft.password)
        try await RemediaSourceEdit.saving(draft, as: login) { await store.addXtreamSource(account: login.account, name: draft.displayName) }

        draft = try await openedEdit(of: listed(LiveTVDataStore.tvheadendSourceId(for: tuner))).draft
        let tvh = try connector.tvheadendRequest(address: draft.serverURL, username: draft.username, password: draft.password)
        try await RemediaSourceEdit.saving(draft, as: tvh) { await store.addTvheadendSource(account: tvh.account, name: draft.displayName) }

        draft = try await openedEdit(of: listed("dispatcharr:\(server.absoluteString)")).draft
        let own = try connector.serverRequest(address: draft.serverURL, username: draft.username, password: draft.password,
                                              channelProfile: draft.channelProfile)
        try await RemediaSourceEdit.saving(draft, as: own) {
            await store.addDispatcharrSource(baseURL: own.baseURL, name: draft.displayName, apiToken: nil, channelProfile: own.channelProfile)
        }

        draft = try await openedEdit(of: listed(LiveTVDataStore.m3uSourceId(for: link))).draft
        let list = try LiveTVSourceConnector.playlistRequest(m3uURL: draft.m3uURL, epgURL: draft.epgURL)
        try await RemediaSourceEdit.saving(draft, as: list) { await store.addM3USource(m3uURL: list.m3uURL, epgURL: list.epgURL, name: draft.displayName) }

        await listSettles()
        XCTAssertEqual(savedSources(), before, "each source is still the one it was")
        XCTAssertEqual(Set(store.sources.map(\.displayName)).intersection(["Provider", "Tuner", "Server", "Den TV"]).count, 4,
                       "under the name it had")
    }

    /// The same for the other kinds: a login or a server saved under another address gives way to
    /// what was saved, and keeps its name. Which source a save went to is worked out in
    /// `RemediaSourceEdit` as the store works it out, and a Dispatcharr source's id is written in
    /// the store's own line, with no function to call: this fails when either side comes to name a
    /// source another way and the other does not follow (two sources would then be left).
    func test_aLoginOrAServerSavedUnderANewAddress_givesWay_whateverItsKind() async throws {
        leavesNothingBehind()
        let store = LiveTVDataStore.shared
        let connector = LiveTVSourceConnector()

        let provider = XtreamAccount(server: address("provider", ""), username: "den", password: "secret-1")
        await store.addXtreamSource(account: provider, name: "Provider")
        var draft = try await openedEdit(of: listed(LiveTVDataStore.xtreamSourceId(for: provider))).draft
        draft.username = "lounge"
        let login = try connector.xtreamRequest(address: draft.serverURL, username: draft.username, password: draft.password)
        try await RemediaSourceEdit.saving(draft, as: login) { await store.addXtreamSource(account: login.account, name: draft.displayName) }
        await listSettles()
        XCTAssertFalse(store.hasSource(id: LiveTVDataStore.xtreamSourceId(for: provider)), "the login it was has given way")
        XCTAssertEqual(store.sources.filter { $0.sourceType == .xtream && $0.displayName.hasPrefix("Provider") }.map(\.displayName),
                       ["Provider"], "one login is left, under the name it had")

        let tuner = TvheadendAccount(server: address("tuner", ""), username: "den", password: "secret-2")
        await store.addTvheadendSource(account: tuner, name: "Tuner")
        draft = try await openedEdit(of: listed(LiveTVDataStore.tvheadendSourceId(for: tuner))).draft
        draft.username = "lounge"
        let tvh = try connector.tvheadendRequest(address: draft.serverURL, username: draft.username, password: draft.password)
        try await RemediaSourceEdit.saving(draft, as: tvh) { await store.addTvheadendSource(account: tvh.account, name: draft.displayName) }
        await listSettles()
        XCTAssertFalse(store.hasSource(id: LiveTVDataStore.tvheadendSourceId(for: tuner)), "the tuner it was has given way")
        XCTAssertEqual(store.sources.filter { $0.sourceType == .tvheadend && $0.displayName.hasPrefix("Tuner") }.map(\.displayName),
                       ["Tuner"], "one tuner is left, under the name it had")

        let server = address("server", "")
        await store.addDispatcharrSource(baseURL: server, name: "Server", apiToken: "key-3", channelProfile: nil)
        draft = try await openedEdit(of: listed("dispatcharr:\(server.absoluteString)")).draft
        draft.serverURL = address("server-moved", "").absoluteString
        let own = try connector.serverRequest(address: draft.serverURL, username: draft.username, password: draft.password,
                                              channelProfile: draft.channelProfile)
        try await RemediaSourceEdit.saving(draft, as: own) {
            await store.addDispatcharrSource(baseURL: own.baseURL, name: draft.displayName, apiToken: nil, channelProfile: own.channelProfile)
        }
        await listSettles()
        XCTAssertFalse(store.hasSource(id: "dispatcharr:\(server.absoluteString)"), "the server it was has given way")
        let left = store.sources.filter { $0.sourceType == .dispatcharr && $0.displayName.hasPrefix("Server") }
        XCTAssertEqual(left.map(\.displayName), ["Server"], "one server is left, under the name it had")
        XCTAssertNil(left.first.flatMap { saved($0.id) }?.secret, "and the key made for the old address did not go to the new one")
    }

    /// A Dispatcharr sign-in is traded for a key and the password dropped, so the form has no
    /// sign-in to show. Saved that way, with only its channel profile changed, the source would
    /// lose its key, and with it recording: the store's add with no sign-in saves none. It keeps the
    /// key it had, and the add itself keeps it: a key put back afterwards would be nowhere for as
    /// long as the channels and the guide take to load, and lost if the app were closed then.
    func test_aDispatcharrSourceSavedWithNoSignIn_keepsTheKeyItHad_andIsNeverSavedWithoutIt() async throws {
        leavesNothingBehind()
        let store = LiveTVDataStore.shared
        let server = address("server", "")
        await store.addDispatcharrSource(baseURL: server, name: "Server", apiToken: "key-3", channelProfile: nil)
        let id = "dispatcharr:\(server.absoluteString)"
        XCTAssertEqual(saved(id)?.secret, "key-3", "premise: the source has a key")

        let draft = try await openedEdit(of: listed(id)).draft
        draft.channelProfile = "Kids"
        let request = try LiveTVSourceConnector().serverRequest(address: draft.serverURL, username: draft.username,
                                                                password: draft.password, channelProfile: draft.channelProfile)
        var rightAfterTheAdd: String?
        try await RemediaSourceEdit.saving(draft, as: request) {
            // What the form's check does once it has passed, with no sign-in typed: it adds with no key.
            await store.addDispatcharrSource(baseURL: request.baseURL, name: draft.displayName, apiToken: nil,
                                             channelProfile: request.channelProfile)
            rightAfterTheAdd = self.saved(id)?.secret
        }

        XCTAssertEqual(rightAfterTheAdd, "key-3", "the add itself saved the key")
        XCTAssertEqual(saved(id)?.secret, "key-3", "the source has the key it had")
        XCTAssertEqual(saved(id)?.channelProfile, "Kids", "and the profile the form holds")

        // The store's rule stands for a source that is not being changed: added again with no sign-in, it is for watching only.
        await store.addDispatcharrSource(baseURL: server, name: "Server", apiToken: nil, channelProfile: nil)
        XCTAssertNil(saved(id)?.secret, "added again with no sign-in, and not being changed, it has no key")
    }

    /// Loopback under another name: to the app, another host than the `127.0.0.1` the tests' sources are saved for.
    /// Nothing listens on port 9, so a request that got as far as the network is refused at once.
    private func elsewhere(_ name: String) -> String { "http://localhost:9/\(name)-\(UUID().uuidString.prefix(8))" }

    /// The form of a login is filled in with the password its source has, shown as dots, and the form's check
    /// sends what the form holds to whatever address it names. With the address changed, the saved password
    /// went there with nobody having typed it: to a provider's new address, or to a server of whoever held the
    /// remote. The first save of such a form under another host is refused before anything is sent, and the
    /// form asks for the password again: its field is empty, and the source is as it was. Typed again, it is
    /// saved. Whatever the field held: its keyboard opens on the saved password, so one letter typed onto it
    /// would have sent the password along with that letter.
    func test_aLoginSavedUnderAnotherHost_isNotSentTheSavedPassword_andTheFormAsksForItAgain() async throws {
        leavesNothingBehind()
        let store = LiveTVDataStore.shared
        let connector = LiveTVSourceConnector()
        let asksAgain = "The address has changed. Enter the password again."

        let provider = XtreamAccount(server: address("provider", ""), username: "den", password: "secret-1")
        await store.addXtreamSource(account: provider, name: "Provider")
        let providerID = LiveTVDataStore.xtreamSourceId(for: provider)
        var draft = try await openedEdit(of: listed(providerID)).draft
        XCTAssertEqual(draft.password, "secret-1", "premise: the form is filled in with the saved password")
        draft.serverURL = elsewhere("provider")
        var login = try connector.xtreamRequest(address: draft.serverURL, username: draft.username, password: draft.password)
        var sent = false
        do {
            try await RemediaSourceEdit.saving(draft, as: login) { sent = true }
            XCTFail("a login was saved under another host with the password nobody typed")
        } catch {
            XCTAssertEqual((error as? LiveTVConnectError)?.message, asksAgain)
        }
        XCTAssertFalse(sent, "the saved password went to an address it was not saved for")
        XCTAssertEqual(draft.password, "", "the form asks for the password again")
        XCTAssertEqual(saved(providerID)?.baseURL, provider.server.absoluteString, "the login is saved as it was")
        XCTAssertEqual(saved(providerID)?.secret, "secret-1", "with its password")

        draft.password = "secret-1"   // typed, by whoever knows it
        login = try connector.xtreamRequest(address: draft.serverURL, username: draft.username, password: draft.password)
        await saves(draft, as: login, "the password typed again was refused") {
            sent = true
            await store.addXtreamSource(account: login.account, name: draft.displayName)
        }
        XCTAssertTrue(sent, "typed again, the password is sent")
        XCTAssertEqual(saved(LiveTVDataStore.xtreamSourceId(for: login.account))?.secret, "secret-1", "and the login is saved under the new address")
        XCTAssertEqual(draft.password, "", "saved, the form holds the password no longer")

        let tuner = TvheadendAccount(server: address("tuner", ""), username: "den", password: "secret-2")
        await store.addTvheadendSource(account: tuner, name: "Tuner")
        let tunerID = LiveTVDataStore.tvheadendSourceId(for: tuner)
        draft = try await openedEdit(of: listed(tunerID)).draft
        XCTAssertEqual(draft.password, "secret-2", "premise: the tuner's form is filled in with the saved password")
        draft.serverURL = elsewhere("tuner")
        draft.password += "x"   // what the Password row's keyboard hands back with one letter typed: it opens on the saved password
        let tvh = try connector.tvheadendRequest(address: draft.serverURL, username: draft.username, password: draft.password)
        sent = false
        do {
            try await RemediaSourceEdit.saving(draft, as: tvh) { sent = true }
            XCTFail("a tuner was saved under another host with its saved password and a letter typed onto it")
        } catch {
            XCTAssertEqual((error as? LiveTVConnectError)?.message, asksAgain)
        }
        XCTAssertFalse(sent, "the tuner's saved password went to an address it was not saved for, with a letter added")
        XCTAssertEqual(draft.password, "", "the tuner's form asks for the password again")
        XCTAssertEqual(saved(tunerID)?.secret, "secret-2", "and the tuner is saved as it was")
    }

    /// Nor under another port of the host it has, or at the same address without TLS. Another port is another
    /// server, and a password that was saved for an https address would cross the network in the clear.
    func test_aLoginSavedUnderAnotherPort_orWithoutTLS_isNotSentTheSavedPassword() async throws {
        leavesNothingBehind()
        let store = LiveTVDataStore.shared
        let connector = LiveTVSourceConnector()
        let name = "secure-\(UUID().uuidString.prefix(8))"
        for (was, now, what) in [("https://127.0.0.1:9/\(name)", "http://127.0.0.1:9/\(name)", "without TLS"),
                                 ("http://127.0.0.1:9/\(name)-b", "http://127.0.0.1:19/\(name)-b", "under another port")] {
            let provider = XtreamAccount(server: try XCTUnwrap(URL(string: was)), username: "den", password: "secret-1")
            await store.addXtreamSource(account: provider, name: "Provider \(what)")
            let id = LiveTVDataStore.xtreamSourceId(for: provider)
            let draft = try await openedEdit(of: listed(id)).draft
            XCTAssertEqual(draft.password, "secret-1", "premise: the form is filled in with the saved password")
            draft.serverURL = now
            let login = try connector.xtreamRequest(address: draft.serverURL, username: draft.username, password: draft.password)
            var sent = false
            do {
                try await RemediaSourceEdit.saving(draft, as: login) { sent = true }
                XCTFail("a login was saved \(what) with the password nobody typed")
            } catch {
                XCTAssertEqual((error as? LiveTVConnectError)?.message, "The address has changed. Enter the password again.", what)
            }
            XCTAssertFalse(sent, "the saved password went out \(what)")
            XCTAssertEqual(draft.password, "", "\(what), the form asks for the password again")
            XCTAssertEqual(saved(id)?.baseURL, provider.server.absoluteString, "\(what), the login is saved as it was")
            XCTAssertEqual(saved(id)?.secret, "secret-1", "with its password")
        }
    }

    /// Where a password goes is an address's scheme, host and port: the port its scheme stands for where none is
    /// written, the host in any capitals, whatever the path. An address with no host goes nowhere that has a name.
    func test_whereAPasswordGoes_isAnAddressesScheme_host_andPort() {
        func goes(_ address: String) -> String? { RemediaSourceEdit.origin(of: URL(string: address)) }
        XCTAssertNotNil(goes("http://provider.example/one"))
        XCTAssertEqual(goes("http://provider.example/one"), goes("http://Provider.EXAMPLE:80/two/player_api.php"),
                       "another path, the port written out and other capitals are the same server")
        XCTAssertEqual(goes("https://provider.example"), goes("HTTPS://provider.example:443/"))
        XCTAssertNotEqual(goes("http://provider.example:8080"), goes("http://provider.example"), "another port is another server")
        XCTAssertNotEqual(goes("https://provider.example"), goes("http://provider.example"), "without TLS a password crosses the network in the clear")
        XCTAssertNotEqual(goes("https://provider.example"), goes("http://provider.example:443"))
        XCTAssertNotEqual(goes("http://provider.example"), goes("http://provider.example.other.example"))
        XCTAssertNil(goes("http:///no-host"), "an address with no host")
        XCTAssertNil(goes("provider.example/one"), "an address with no scheme")
        XCTAssertNil(RemediaSourceEdit.origin(of: nil))
    }

    /// Only then. Under the host it was saved for, at another path, the saved password is sent as before: a slip
    /// in the address is mended without typing the password again. A login that was cleared sends no password,
    /// so there is none to ask for. And a form that was filled in with no password holds only what was typed.
    func test_aLoginSavedUnderTheHostItHas_orWithNoSavedPasswordOnItsWay_isNotAskedForOne() async throws {
        leavesNothingBehind()
        let store = LiveTVDataStore.shared
        let connector = LiveTVSourceConnector()

        let provider = XtreamAccount(server: address("provider", ""), username: "den", password: "secret-1")
        await store.addXtreamSource(account: provider, name: "Provider")
        var draft = try await openedEdit(of: listed(LiveTVDataStore.xtreamSourceId(for: provider))).draft
        draft.serverURL = address("provider-mended", "").absoluteString   // the same host and port, another path
        let login = try connector.xtreamRequest(address: draft.serverURL, username: draft.username, password: draft.password)
        var sent = false
        await saves(draft, as: login, "a login was refused under the host it was saved for") {
            sent = true
            await store.addXtreamSource(account: login.account, name: draft.displayName)
        }
        XCTAssertTrue(sent, "under the host it was saved for, the saved password is sent")
        XCTAssertEqual(saved(LiveTVDataStore.xtreamSourceId(for: login.account))?.secret, "secret-1", "and saved with the login")
        // Its page is on its way out by then, and a form that was typed in while its check was out can be pressed
        // once more as it goes. It is no longer an edit by then, so nothing would ask where its password is going.
        XCTAssertEqual(draft.password, "", "saved, the form holds the saved password no longer: it cannot be saved again with it")

        let tuner = TvheadendAccount(server: address("tuner", ""), username: "den", password: "secret-2")
        await store.addTvheadendSource(account: tuner, name: "Tuner")
        draft = try await openedEdit(of: listed(LiveTVDataStore.tvheadendSourceId(for: tuner))).draft
        draft.serverURL = elsewhere("tuner")
        (draft.username, draft.password) = ("", "")   // the server no longer asks for a login
        var tvh = try connector.tvheadendRequest(address: draft.serverURL, username: draft.username, password: draft.password)
        sent = false
        await saves(draft, as: tvh, "a tuner whose login was cleared was refused") {
            sent = true
            await store.addTvheadendSource(account: tvh.account, name: draft.displayName)
        }
        XCTAssertTrue(sent, "a login that was cleared has no password to ask for")
        XCTAssertNil(saved(LiveTVDataStore.tvheadendSourceId(for: tvh.account))?.secret, "and the tuner is saved with none")

        let open = TvheadendAccount(server: address("open", ""), username: nil, password: nil)
        await store.addTvheadendSource(account: open, name: "Open")
        draft = try await openedEdit(of: listed(LiveTVDataStore.tvheadendSourceId(for: open))).draft
        XCTAssertEqual(draft.password, "", "premise: a tuner with no login fills its form with no password")
        draft.serverURL = elsewhere("open")
        (draft.username, draft.password) = ("den", "typed-3")
        tvh = try connector.tvheadendRequest(address: draft.serverURL, username: draft.username, password: draft.password)
        sent = false
        await saves(draft, as: tvh, "a tuner given a login nobody had saved was refused") {
            sent = true
            await store.addTvheadendSource(account: tvh.account, name: draft.displayName)
        }
        XCTAssertTrue(sent, "a form filled in with no password holds only what was typed, and sends it")
        XCTAssertEqual(saved(LiveTVDataStore.tvheadendSourceId(for: tvh.account))?.secret, "typed-3")
    }

    /// A save that fails where the password was saved for leaves the form holding that password: it was sent
    /// where it belongs, and nobody typed it. So the address changed after such a save is still another
    /// address to the password, and the next save is refused as a first one is.
    func test_aSaveThatFailsUnderTheAddressItHas_leavesTheSavedPasswordStillToAskFor_underAnotherHost() async throws {
        leavesNothingBehind()
        let store = LiveTVDataStore.shared
        let connector = LiveTVSourceConnector()
        let provider = XtreamAccount(server: address("provider", ""), username: "den", password: "secret-1")
        await store.addXtreamSource(account: provider, name: "Provider")
        let id = LiveTVDataStore.xtreamSourceId(for: provider)
        let draft = try await openedEdit(of: listed(id)).draft
        var login = try connector.xtreamRequest(address: draft.serverURL, username: draft.username, password: draft.password)
        do {
            try await RemediaSourceEdit.saving(draft, as: login) { throw LiveTVConnectError.source("the provider did not answer") }
            XCTFail("premise: the save's check failed")
        } catch {
            XCTAssertEqual((error as? LiveTVConnectError)?.message, "the provider did not answer",
                           "premise: under the address it has, the save went as far as its check")
        }
        XCTAssertEqual(draft.password, "secret-1", "premise: the form still holds the saved password")

        draft.serverURL = elsewhere("provider")
        login = try connector.xtreamRequest(address: draft.serverURL, username: draft.username, password: draft.password)
        var sent = false
        do {
            try await RemediaSourceEdit.saving(draft, as: login) { sent = true }
            XCTFail("after a save that failed, the saved password was sent to another host")
        } catch {
            XCTAssertEqual((error as? LiveTVConnectError)?.message, "The address has changed. Enter the password again.")
        }
        XCTAssertFalse(sent, "the saved password went to an address it was not saved for")
        XCTAssertEqual(draft.password, "", "the form asks for the password again")
        XCTAssertEqual(saved(id)?.secret, "secret-1", "and the login is saved as it was")
    }

    /// The same through the form itself. Save on the Xtream form with its address changed to another host: a card
    /// says why nothing was saved, and the Password row is empty for the password to be typed.
    func test_theXtreamForm_savedWithItsAddressOnAnotherHost_saysWhy_andItsPasswordRowIsEmpty() async throws {
        leavesNothingBehind()
        let store = LiveTVDataStore.shared
        let provider = XtreamAccount(server: address("provider", ""), username: "den", password: "secret-1")
        await store.addXtreamSource(account: provider, name: "Provider")
        let id = LiveTVDataStore.xtreamSourceId(for: provider)
        let edit = try await openedEdit(of: listed(id))
        let page = try await onScreen(edit.form)
        XCTAssertEqual(try shown("xtreamPasswordField", on: edit.form), "secret-1", "premise: the form holds the saved password")

        try type(elsewhere("provider"), into: "xtreamServerField", on: edit.form)
        try pressLastRow(of: edit.form, on: page)
        await eventually(10) { edit.draft.status == .idle && page.presentedViewController != nil }

        let card = try XCTUnwrap(page.presentedViewController as? ConfirmationPopupViewController, "a card says why")
        XCTAssertTrue(words(in: card.view).contains("Couldn't Save Source"), "\(words(in: card.view))")
        XCTAssertTrue(words(in: card.view).contains("The address has changed. Enter the password again."), "\(words(in: card.view))")
        XCTAssertEqual(try shown("xtreamPasswordField", on: edit.form), "", "the Password row is empty, for the password to be typed")
        XCTAssertEqual(SettingsContent.remediaRows(for: edit.form).last?.id, "saveSource", "and the form still saves")
        XCTAssertEqual(saved(id)?.baseURL, provider.server.absoluteString, "the login is saved as it was")
        XCTAssertEqual(saved(id)?.secret, "secret-1", "with its password")
    }

    /// A save's check can be out for a while: a provider that never answers the connection check
    /// holds it for a minute. Leaving the form meanwhile and opening Edit Source on another source
    /// does not make the first save an added source: when its check passes, the source it was
    /// still gives way to it. (Edit Source opened again on the same source is
    /// `test_aFormWhoseSourceWasSavedUnderAnotherLinkMeanwhile_isRefused_andNothingIsAdded`.)
    func test_aSaveStillBeingChecked_whenEditSourceIsOpenedOnAnotherSource_isStillItsOwnSourcesSave() async throws {
        leavesNothingBehind()
        let store = LiveTVDataStore.shared
        let den = try await added(playlist: address("den"), name: "Den TV")
        let lounge = try await added(playlist: address("lounge"), name: "Lounge TV")
        let new = address("den-moved")

        let first = try openedEdit(of: den)
        first.draft.m3uURL = new.absoluteString
        let request = try LiveTVSourceConnector.playlistRequest(m3uURL: first.draft.m3uURL, epgURL: first.draft.epgURL)
        try await RemediaSourceEdit.saving(first.draft, as: request) {
            _ = try self.openedEdit(of: lounge)   // Menu, and Edit Source on another source, while the check is out
            // The check passes, and the source is added.
            await store.addM3USource(m3uURL: request.m3uURL, epgURL: request.epgURL, name: first.draft.displayName)
        }

        await listSettles()
        XCTAssertTrue(store.hasSource(id: LiveTVDataStore.m3uSourceId(for: new)), "premise: the source is there under its new link")
        XCTAssertFalse(store.hasSource(id: den.id), "and the one it was has given way")
        XCTAssertEqual(store.sources.filter { $0.displayName.hasPrefix("Den TV") }.map(\.displayName), ["Den TV"], "under the name it had")
        XCTAssertTrue(store.hasSource(id: lounge.id), "the other source is as it was")
        XCTAssertEqual(SettingsContent.remediaRows(for: .addPlaylistURL).last?.id, "saveSource", "and the form that is open still saves")
    }

    /// A form whose check is out can be saved again: typing in any field but the name lets its
    /// last row be pressed again, and so does leaving it and opening Edit Source anew. Both saves
    /// were the source's, and under two new links the second one found the source already gone
    /// and was added beside the first, as "Den TV 2". While a save of a source is out, another is
    /// refused, and the first lands as it would have. Straight through `saving`, as the form's own
    /// save runs it: the form's row pressed twice was walked with the remote.
    func test_aSecondSaveOfASource_whileOneIsOut_isRefused_andTheFirstStillLands() async throws {
        leavesNothingBehind()
        let store = LiveTVDataStore.shared
        let den = try await added(playlist: address("den"), name: "Den TV")
        let first = address("den-moved"), second = address("den-moved-again")

        let edit = try openedEdit(of: den)
        edit.draft.m3uURL = first.absoluteString
        let request = try LiveTVSourceConnector.playlistRequest(m3uURL: edit.draft.m3uURL, epgURL: edit.draft.epgURL)
        var refusal: Error?, late: Error?
        var addedTwice = false
        try await RemediaSourceEdit.saving(edit.draft, as: request) {
            // While the first save's check is out: another link is typed, and Save pressed again.
            edit.draft.m3uURL = second.absoluteString
            let again = try LiveTVSourceConnector.playlistRequest(m3uURL: edit.draft.m3uURL, epgURL: edit.draft.epgURL)
            do {
                try await RemediaSourceEdit.saving(edit.draft, as: again) {
                    addedTwice = true
                    await store.addM3USource(m3uURL: again.m3uURL, epgURL: again.epgURL, name: edit.draft.displayName)
                }
            } catch { refusal = error }
            // The first check passes, and the source is added.
            await store.addM3USource(m3uURL: request.m3uURL, epgURL: request.epgURL, name: edit.draft.displayName)
            // The save is still out (the store's load of the channels and the guide follows its add), and Save is
            // pressed once more, under the link the source has just been saved under.
            do { try await RemediaSourceEdit.saving(edit.draft, as: request) { addedTwice = true } } catch { late = error }
        }

        await listSettles()
        XCTAssertFalse(addedTwice, "the second save added nothing")
        XCTAssertEqual((refusal as? LiveTVConnectError)?.message, "This source is still being saved. Try again in a moment.")
        XCTAssertEqual((late as? LiveTVConnectError)?.message, "This source is still being saved. Try again in a moment.",
                       "and neither did one pressed after the add: it is told the same, not that another source has the link")
        XCTAssertEqual(store.sources.filter { $0.displayName.hasPrefix("Den TV") }.map(\.displayName), ["Den TV"], "one source, under the name it had")
        XCTAssertTrue(store.hasSource(id: LiveTVDataStore.m3uSourceId(for: first)), "where the first save put it")
        XCTAssertFalse(store.hasSource(id: den.id), "and the one it was has given way")
    }

    /// A form can outlive the source it was opened on: Edit Source opened again while a save of
    /// that source was out, and the save then landed under another link. That form was filled in
    /// from the source as it was, and its own save had no source left to give way. With nothing
    /// changed it put the source back under the link it had, beside the one the first save made,
    /// and under a third link it added a second source there: "Den TV 2" either way. It is refused
    /// both times, with the form's own card, before anything is checked or added. Through the
    /// form's own last row.
    func test_aFormWhoseSourceWasSavedUnderAnotherLinkMeanwhile_isRefused_andNothingIsAdded() async throws {
        leavesNothingBehind()
        let store = LiveTVDataStore.shared
        let old = address("den"), first = address("den-moved"), third = address("den-moved-again")
        let den = try await added(playlist: old, name: "Den TV")

        let one = try openedEdit(of: den)
        one.draft.m3uURL = first.absoluteString
        let request = try LiveTVSourceConnector.playlistRequest(m3uURL: one.draft.m3uURL, epgURL: one.draft.epgURL)
        var two: (form: SettingsPage, draft: AddSourceDraft)?
        try await RemediaSourceEdit.saving(one.draft, as: request) {
            two = try self.openedEdit(of: den)   // Menu, and Edit Source on the same source, while the check is out
            // The check passes, and the source is added.
            await store.addM3USource(m3uURL: request.m3uURL, epgURL: request.epgURL, name: one.draft.displayName)
        }
        let stale = try XCTUnwrap(two)
        XCTAssertTrue(store.hasSource(id: LiveTVDataStore.m3uSourceId(for: first)) && !store.hasSource(id: den.id),
                      "premise: the first save landed, and the source it was has given way")
        XCTAssertEqual(SettingsContent.remediaRows(for: stale.form).last?.id, "saveSource", "premise: the second form still says Save")

        answer(old)
        answer(third)
        let page = try await onScreen(stale.form)
        func refused(_ how: String) async throws {
            try pressLastRow(of: stale.form, on: page)
            await eventually(10) { page.presentedViewController != nil || SettingsContent.addSourceDraft == nil }
            let card = try XCTUnwrap(page.presentedViewController as? ConfirmationPopupViewController, "a card says why, \(how)")
            XCTAssertTrue(words(in: card.view).contains("Couldn't Save Source"), "\(how): \(words(in: card.view))")
            XCTAssertTrue(words(in: card.view).contains("This source has changed or is no longer here. Go back to Live TV Sources and start again."),
                          "\(how): \(words(in: card.view))")
            await putAway(card, on: page)
        }
        try await refused("saved with nothing changed")
        // And it is told the same when it is saved again: a save that was refused is over, so the next one is
        // not told that the source is still being saved.
        try type(third.absoluteString, into: "m3uURLField", on: stale.form)
        try await refused("saved under a third link")

        await listSettles()
        XCTAssertFalse(store.hasSource(id: den.id), "the source was not put back under the link it had")
        XCTAssertFalse(store.hasSource(id: LiveTVDataStore.m3uSourceId(for: third)), "and nothing was added under the third link")
        XCTAssertFalse(MockURLProtocol.requestHistory.contains { $0.url == old || $0.url == third }, "nor was anything asked of either")
        XCTAssertEqual(store.sources.filter { $0.displayName.hasPrefix("Den TV") }.map(\.displayName), ["Den TV"],
                       "one source, where the first save put it")
    }

    /// A link another source already has is that source's. Saved under it, the store's add would
    /// change the other source, under this one's name and with this one's guide, and leave this
    /// one as it was. The form says so instead, before anything is checked or saved, and both
    /// sources stay as they were. Through the form's own last row, with a link that works: only
    /// its being another source's stands in the way. The form then saves under a link nobody has:
    /// a save that was refused is over, and does not leave its source counted as being saved.
    func test_aSourceSavedUnderALinkAnotherSourceHas_isRefused_bothStayAsTheyWere_andTheFormSavesAgain() async throws {
        leavesNothingBehind()
        let store = LiveTVDataStore.shared
        let own = address("den"), lounge = address("lounge"), guide = address("lounge-guide", ".xml")
        let den = try await added(playlist: own, name: "Den TV")
        let other = try await added(playlist: lounge, guide: guide, name: "Lounge TV")
        answer(lounge)

        let edit = try openedEdit(of: den)
        let page = try await onScreen(edit.form)
        try type(lounge.absoluteString, into: "m3uURLField", on: edit.form)
        try pressLastRow(of: edit.form, on: page)
        await eventually(10) { page.presentedViewController != nil }

        let card = try XCTUnwrap(page.presentedViewController as? ConfirmationPopupViewController, "a card says why")
        XCTAssertTrue(words(in: card.view).contains("Couldn't Save Source"), "\(words(in: card.view))")
        XCTAssertTrue(words(in: card.view).contains("Another source already uses this address."), "\(words(in: card.view))")
        XCTAssertEqual(edit.draft.status, .idle, "nothing is being checked")
        XCTAssertFalse(MockURLProtocol.requestHistory.contains { $0.url == lounge && $0.httpMethod != "HEAD" },
                       "and nothing was: the link's playlist was never asked for")
        XCTAssertEqual(store.sources.first { $0.id == den.id }?.displayName, "Den TV", "the source that was being changed is as it was")
        XCTAssertEqual(saved(den.id)?.m3uURL, own.absoluteString)
        XCTAssertEqual(store.sources.first { $0.id == other.id }?.displayName, "Lounge TV", "and so is the one whose link it is")
        XCTAssertEqual(saved(other.id)?.epgURL, guide.absoluteString, "with its own guide")
        XCTAssertEqual(try shown("m3uURLField", on: edit.form), lounge.absoluteString, "the form holds what was typed")
        XCTAssertEqual(SettingsContent.remediaRows(for: edit.form).last?.id, "saveSource", "and still saves")

        // And it does save: a save that was refused is over, so under a link nobody has, the next one lands.
        await putAway(card, on: page)
        let free = address("den-moved")
        answer(free)
        try type(free.absoluteString, into: "m3uURLField", on: edit.form)
        try pressLastRow(of: edit.form, on: page)
        await eventually(10) { SettingsContent.addSourceDraft == nil || page.presentedViewController != nil }
        XCTAssertTrue(store.hasSource(id: LiveTVDataStore.m3uSourceId(for: free)) && !store.hasSource(id: den.id),
                      "the source is saved under the free link: \(page.presentedViewController.map { words(in: $0.view) } ?? [])")
    }

    /// Edit Source on a Dispatcharr source never turns it into an Xtream Codes source (RemediaDispatcharrAway):
    /// its save hands the source over by the Dispatcharr id, and an Xtream source would be left beside it. So a
    /// 404 for the playlist, with a login typed, asks no panel, and the card says to add it as Xtream Codes.
    /// The form's check asks the network itself (its download makes a `URLSession` of its own, which a URL protocol
    /// registered here does not reach), so the 404 comes from a stand-in on this Mac's loopback address.
    func test_anEditOfADispatcharrSource_isNotTriedAsXtream_evenWithALoginAndA404() async throws {
        leavesNothingBehind()
        let host = try NotFoundHost()
        addTeardownBlock { host.stop() }
        await eventually(5) { host.address != nil }
        let store = LiveTVDataStore.shared
        let server = try XCTUnwrap(host.address.flatMap(URL.init(string:)), "the stand-in did not start")
        await store.addDispatcharrSource(baseURL: server, name: "Server", apiToken: nil, channelProfile: nil)
        let source = try await listed("dispatcharr:\(server.absoluteString)")

        let edit = try openedEdit(of: source)
        XCTAssertEqual(edit.form, .addDispatcharr, "premise: the Dispatcharr form")
        let page = try await onScreen(edit.form)
        try type("den", into: "usernameField", on: edit.form)
        try type("xc-pass", into: "passwordField", on: edit.form)
        try pressLastRow(of: edit.form, on: page)
        await eventually(10) { edit.draft.status == .idle && page.presentedViewController != nil }

        let card = try XCTUnwrap(page.presentedViewController, "a card says why")
        let said = words(in: card.view).joined(separator: " ")
        XCTAssertTrue(host.paths.contains { $0.hasPrefix("/output/m3u") }, "premise: the playlist was asked: \(host.paths)")
        XCTAssertTrue(said.contains("add it as Xtream Codes"), said)
        XCTAssertFalse(host.paths.contains { $0.hasPrefix("/player_api.php") }, "no panel was asked: \(host.paths)")
        XCTAssertTrue(store.hasSource(id: source.id), "the source is still there")
    }
}

/// A host on this Mac's loopback address that answers 404 to everything and keeps the paths it was asked
/// for. It binds 127.0.0.1 itself, so no other process on the Mac can take its port.
private final class NotFoundHost: @unchecked Sendable {
    private let listener: NWListener
    private let queue = DispatchQueue(label: "remedia.tests.not-found-host")
    private let lock = NSLock()
    private var asked: [String] = []

    init() throws {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: .any)
        listener = try NWListener(using: parameters)
        listener.newConnectionHandler = { [weak self] connection in
            guard let self else { return connection.cancel() }
            connection.start(queue: queue)
            connection.receive(minimumIncompleteLength: 1, maximumLength: 16_384) { [weak self] data, _, _, _ in
                let request = String(decoding: data ?? Data(), as: UTF8.self)
                let path = request.split(separator: " ").dropFirst().first.map(String.init) ?? ""
                self?.lock.withLock { self?.asked.append(path) }
                let answer = "HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
                connection.send(content: Data(answer.utf8), completion: .contentProcessed { _ in connection.cancel() })
            }
        }
        listener.start(queue: queue)
    }

    func stop() { listener.cancel() }
    var address: String? { listener.port.flatMap { $0.rawValue == 0 ? nil : "http://127.0.0.1:\($0.rawValue)" } }
    var paths: [String] { lock.withLock { asked } }
}
