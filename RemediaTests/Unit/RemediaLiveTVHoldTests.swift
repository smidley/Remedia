// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
import XCTest
import UIKit
@testable import Remedia

/// A Jellyfin user with limits has none of the Apple TV's own Live TV sources: their channels carry
/// no ratings. The store holds them back (`LiveTVDataStore.applyProfileRestrictions`) and keeps them
/// saved, for whoever is not held. These tests are about a source that arrives, or is reached,
/// while a profile is held: one that is added, one a look takes from iCloud, one another device
/// changed or removed, one whose channels were on their way when the hold landed, one whose
/// Remove Source is still on a page that was built before the hold, and what Settings offers
/// such a profile.
///
/// No test here reaches a network: every address is the loopback one, on a port nothing listens
/// on, and iCloud is a record the test fills.
@MainActor
final class RemediaLiveTVHoldTests: XCTestCase {
    private nonisolated static let providerID = "jellyfin:hold-test"
    private let store = LiveTVDataStore.shared
    private var savedJellyfin: Data?
    private var savedSyncState: Data?
    /// The sources a test added, taken away again when it is over.
    private var added: Set<String> = []

    override func setUp() async throws {
        try await super.setUp()
        savedJellyfin = UserDefaults.standard.data(forKey: JellyfinSession.accountKey)
        savedSyncState = UserDefaults.standard.data(forKey: SyncCatalog.accountStateKey)
        UserDefaults.standard.removeObject(forKey: JellyfinSession.accountKey)
        RemediaProfiles.forgetAll()
        store.profileRestrictionsChanged()   // nobody is held: what an earlier test left held is back
    }

    override func tearDown() async throws {
        RemediaProfiles.forgetAll()
        store.profileRestrictionsChanged()   // nobody is held any more, so every source is in reach, and can be taken away
        for id in added { await store.removeSourceLocally(id: id) }
        added = []
        KeychainHelper.delete(CredentialScope.server(providerID: Self.providerID).keychainKey)
        for (key, saved) in [(JellyfinSession.accountKey, savedJellyfin), (SyncCatalog.accountStateKey, savedSyncState)] {
            if let saved { UserDefaults.standard.set(saved, forKey: key) } else { UserDefaults.standard.removeObject(forKey: key) }
        }
        RemediaSeerrLimits.shared.set(nil)
        // The app's own stores let go of the stand-in sign-in.
        MediaProviderRegistry.shared.populateFromCurrentAuth()
        MusicProviderRegistry.shared.populateFromCurrentAuth()
        JellyfinSession.onChanged?()
        try await super.tearDown()
    }

    // MARK: - Stand-ins

    /// Whoever is watching is a Jellyfin user the server gave limits (nothing over PG), as the
    /// saved users keep it. The store is told, as it is whenever the saved users are written,
    /// unless the test is about the moment before that: at a switch of profile the sign-in
    /// changes a moment before the store is told.
    private func aProfileIsHeld(tellingTheStore: Bool = true) throws {
        let account = JellyfinSession.Account(serverURL: URL(string: "http://127.0.0.1:9")!, serverID: "hold-test", serverName: "Den",
                                              userID: "kid", userName: "Kid")
        KeychainHelper.set("token-kid", forKey: CredentialScope.server(providerID: account.providerID).keychainKey)
        UserDefaults.standard.set(try JSONEncoder().encode(account), forKey: JellyfinSession.accountKey)
        RemediaProfiles.noteActive()
        try whoeverIsWatching(has: RemediaProfileLimits(maxScore: 10, isRead: true), tellingTheStore: tellingTheStore)
        XCTAssertTrue(RemediaProfiles.activeHasLimits, "premise: whoever is watching is held to limits")
    }

    /// The limits of whoever is watching, written where the saved users keep them.
    private func whoeverIsWatching(has limits: RemediaProfileLimits, tellingTheStore: Bool) throws {
        var profiles = RemediaProfiles.all
        let watching = try XCTUnwrap(profiles.indices.first, "premise: the user is saved")
        profiles[watching].limits = limits
        UserDefaults.standard.set(try JSONEncoder().encode(profiles), forKey: RemediaProfiles.key)
        if tellingTheStore { store.profileRestrictionsChanged() }
    }

    private func playlist(_ name: String) -> (url: URL, id: String) {
        let url = URL(string: "http://127.0.0.1:9/hold-test/\(name).m3u")!
        return (url, LiveTVDataStore.m3uSourceId(for: url))
    }

    /// A playlist of the Apple TV's own, added by somebody who is not held, and listed.
    private func aSourceOfTheAppleTVsOwn(_ name: String = "own", shown: String = "Hold Test") async -> String {
        let (url, id) = playlist(name)
        added.insert(id)
        await store.addM3USource(m3uURL: url, epgURL: nil, name: shown)
        await eventually("premise: the source is listed for somebody who is not held", within: 5) { self.store.sources.contains { $0.id == id } }
        return id
    }

    /// One source of each kind the Apple TV can have of its own, with what adds it.
    private var oneOfEachKind: [(kind: String, id: String, add: () async -> Void)] {
        let store = store
        let (list, listID) = playlist("each-kind")
        // A login is kept out of every log from then on (`RemediaLogSecrets`), so these are no words.
        let xtream = XtreamAccount(server: URL(string: "http://127.0.0.1:9/hold-test-xtream")!, username: "zq7hldusr", password: "zq7hldpwd")
        let tvheadend = TvheadendAccount(server: URL(string: "http://127.0.0.1:9/hold-test-tvheadend")!, username: nil, password: nil)
        let dispatcharr = URL(string: "http://127.0.0.1:9/hold-test-dispatcharr")!
        return [
            ("a playlist", listID, { await store.addM3USource(m3uURL: list, epgURL: nil, name: "Hold Test Playlist") }),
            ("an Xtream account", LiveTVDataStore.xtreamSourceId(for: xtream), { await store.addXtreamSource(account: xtream, name: "Hold Test Xtream") }),
            ("a Tvheadend server", LiveTVDataStore.tvheadendSourceId(for: tvheadend),
             { await store.addTvheadendSource(account: tvheadend, name: "Hold Test Tvheadend") }),
            ("a Dispatcharr server", "dispatcharr:\(dispatcharr.absoluteString)",
             { await store.addDispatcharrSource(baseURL: dispatcharr, name: "Hold Test Dispatcharr") })
        ]
    }

    /// Whether the source is saved on this Apple TV, held or not: what is saved is what iCloud is handed.
    private func isSaved(_ id: String) -> Bool {
        store.syncExports().contains { $0.id == LiveTVDataStore.syncID(forSource: id) }
    }

    /// iCloud's entry for a playlist, as another Apple TV wrote it at `date`.
    private func entry(for id: String, _ url: URL, named name: String, at date: Date) -> SyncedAccounts.Entry {
        let body = LiveTVSyncBody(type: "m3u", name: name, m3uURL: url.absoluteString)
        return SyncedAccounts.Entry(id: LiveTVDataStore.syncID(forSource: id), kind: "livetv", identity: nil, updatedAt: date,
                                    deleted: false, body: SyncBodies.encode(body))
    }

    /// A look at iCloud as the app's sync makes one: `AccountSyncCoordinator` and its Live TV kind,
    /// over a record the test filled, with books of its own. True when the look changed this Apple TV.
    private func look(at entries: [SyncedAccounts.Entry], now: Date = Date()) async throws -> Bool {
        let suite = "hold-test-sync"
        let books = try XCTUnwrap(UserDefaults(suiteName: suite))
        books.removePersistentDomain(forName: suite)
        defer { books.removePersistentDomain(forName: suite) }
        return try await AccountSyncCoordinator(vault: Vault(holding: entries), kinds: [.liveTV], defaults: books, now: { now }).sync()
    }

    /// A page in a window of the test's own, on screen, for a row to present on.
    private func aPageOnScreen() async throws -> UIViewController {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let page = UIViewController()
        let window = UIWindow(windowScene: scene)
        window.rootViewController = page
        window.makeKeyAndVisible()
        addTeardownBlock { @MainActor in
            page.dismiss(animated: false)
            window.isHidden = true
            window.rootViewController = nil
        }
        await eventually("the page is on screen", within: 5) { window.layer.presentation() != nil && page.viewIfLoaded?.window != nil }
        try await Task.sleep(for: .milliseconds(100))
        return page
    }

    /// Remove Source of the source's own page, as Settings builds that page now.
    private func removeSourceRow(of id: String) throws -> (UIViewController) -> Void {
        SettingsContent.pendingSourceDetail = try XCTUnwrap(store.sources.first { $0.id == id }, "premise: the source is listed")
        addTeardownBlock { @MainActor in SettingsContent.pendingSourceDetail = nil }
        let row = try XCTUnwrap(SettingsContent.remediaRows(for: .liveTVSourceDetail).first { $0.id == "removeSource" },
                                "premise: the source's page offers Remove Source")
        var press: ((UIViewController) -> Void)?
        if case .action(_, let handler) = row.kind { press = handler }
        return try XCTUnwrap(press, "Remove Source is no longer a row that acts")
    }

    private func eventually(_ what: String, within seconds: Double = 2, _ holds: () -> Bool) async {
        let end = Date().addingTimeInterval(seconds)
        while !holds(), Date() < end { try? await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(holds(), what)
    }

    // MARK: - A source that is added

    func test_aSourceAddedWhileAProfileIsHeld_isHeldAtOnce_whateverItsKind() async throws {
        try aProfileIsHeld()

        for source in oneOfEachKind {
            added.insert(source.id)
            await source.add()

            XCTAssertFalse(store.hasSource(id: source.id), "\(source.kind) added while a profile is held is in use")
            XCTAssertFalse(store.sources.contains { $0.id == source.id }, "\(source.kind) added while a profile is held is listed")
            XCTAssertTrue(isSaved(source.id), "\(source.kind) is saved all the same: it is kept from this profile, not lost")
        }

        RemediaProfiles.forgetAll()   // nobody is held any more, and the saved users' own writer tells the store
        for source in oneOfEachKind {
            XCTAssertTrue(store.hasSource(id: source.id), "\(source.kind) is in use once nobody is held")
        }
    }

    // MARK: - A source from iCloud

    func test_aSourceALookTakesFromICloud_whileAProfileIsHeld_isHeldAtOnce_andCountsAsTaken() async throws {
        try aProfileIsHeld()
        let (url, id) = playlist("from-icloud")
        added.insert(id)

        let changed = try await look(at: [entry(for: id, url, named: "From iCloud", at: Date())])

        XCTAssertFalse(store.hasSource(id: id), "a source taken from iCloud while a profile is held is in use")
        XCTAssertFalse(store.sources.contains { $0.id == id }, "a source taken from iCloud while a profile is held is listed")
        XCTAssertTrue(isSaved(id), "it is saved all the same, for whoever is not held")
        XCTAssertTrue(changed, "the look counts the source as taken, not as refused: it is on this Apple TV now")
    }

    /// A newer entry of iCloud's replaces a Live TV source that is here (the kind updates in
    /// place), through the same function that adds one.
    func test_aSourceAnotherDeviceChanged_whileItIsHeldHere_staysHeld_andIsTheChangedOneOnceNobodyIsHeld() async throws {
        let id = await aSourceOfTheAppleTVsOwn("changed-elsewhere", shown: "Before")
        try aProfileIsHeld()
        XCTAssertFalse(store.hasSource(id: id), "premise: the source is held from this profile")
        let now = Date()

        let changed = try await look(at: [entry(for: id, playlist("changed-elsewhere").url, named: "After", at: now.addingTimeInterval(60))],
                                     now: now)

        XCTAssertFalse(store.hasSource(id: id), "a held source that another device changed is in use")
        XCTAssertFalse(store.sources.contains { $0.id == id }, "a held source that another device changed is listed")
        XCTAssertTrue(changed, "the look counts the change as taken, not as refused")
        RemediaProfiles.forgetAll()
        XCTAssertEqual(store.sources.first { $0.id == id }?.displayName, "After", "the change is there once nobody is held")
    }

    // MARK: - A save, in the moment before the store is told

    /// Held sources come back when the store is told the sign-in changed, which lists and loads
    /// them too. A save in the moment before that gives nothing back: it would put them in use
    /// with nothing listed and nothing loaded, and the store, told next, would find nothing to do.
    func test_aSave_givesNoHeldSourceBack_andTheStoreBeingToldDoes() async throws {
        let held = await aSourceOfTheAppleTVsOwn("given-back")
        try aProfileIsHeld()
        XCTAssertTrue(store.remediaIsWithheld(id: held), "premise: the source is held from this profile")
        try whoeverIsWatching(has: .none, tellingTheStore: false)
        XCTAssertFalse(RemediaProfiles.activeHasLimits, "premise: nobody is held any more, and the store has not been told")

        _ = await aSourceOfTheAppleTVsOwn("saved-meanwhile")   // a save

        XCTAssertFalse(store.hasSource(id: held), "a save gave a held source back")
        XCTAssertTrue(store.remediaIsWithheld(id: held), "it waits for the store to be told")
        store.profileRestrictionsChanged()
        XCTAssertTrue(store.hasSource(id: held), "the store, told that nobody is held, gives it back")
        XCTAssertTrue(store.sources.contains { $0.id == held }, "and lists it in the same turn")
    }

    /// The other way round: a save is the first to notice that whoever is watching is held.
    /// The store lists its sources again after a save only once every source has answered whether
    /// it is connected, and a server that is away answers late. What a save holds is off the list
    /// in the same turn.
    func test_aHoldThatLandsAtASave_takesTheSourcesOffTheListAtOnce_thoughTheListingAfterItIsLate() async throws {
        let store = store
        let listed = await aSourceOfTheAppleTVsOwn("listed-before")
        try aProfileIsHeld(tellingTheStore: false)
        let server = SlowServerSource()
        store.setServerSource(server, of: .jellyfin)   // the server's own Live TV, which does not say whether it is connected
        addTeardownBlock { @MainActor in
            server.answer()
            LiveTVDataStore.shared.setServerSource(nil, of: .jellyfin)
        }
        XCTAssertTrue(store.sources.contains { $0.id == listed }, "premise: the store has not been told, so the source is still listed")
        let (url, arriving) = playlist("arrives-meanwhile")
        added.insert(arriving)

        let saving = Task { await store.addM3USource(m3uURL: url, epgURL: nil, name: "Arrives Meanwhile") }   // a save
        await eventually("premise: the save held the sources") { store.remediaIsWithheld(id: listed) && store.remediaIsWithheld(id: arriving) }

        XCTAssertFalse(store.sources.contains { $0.id == listed }, "a source a save held is still listed, until every source has answered")
        XCTAssertFalse(store.sources.contains { $0.id == arriving }, "the source that arrived is listed")
        server.answer()
        await saving.value
        XCTAssertFalse(store.sources.contains { $0.id == listed || $0.id == arriving }, "and the listing that follows lists neither")
    }

    // MARK: - Channels on their way when a hold lands

    /// A load of the channels asks every source in use and publishes what they send, and so does
    /// Settings' Refresh Channels. One that is out when whoever is watching becomes held comes
    /// back with the channels of sources that are held by then. The load that follows a hold
    /// cancels it only where a source is left in use, and nothing cancels a refresh. So what
    /// lands is published without the channels of a source that is no longer in use (the store's
    /// `remediaStillHere`, which a source that was removed meanwhile goes by too).
    func test_channelsStillOnTheirWayWhenAHoldLands_areNotHandedToTheHeldProfile_byALoadOrByARefresh() async throws {
        let store = store
        for refreshing in [false, true] {
            let what = refreshing ? "Refresh Channels" : "a load of the channels"
            RemediaProfiles.forgetAll()   // nobody is held
            let source = LateSource()
            added.insert(source.sourceId)
            addTeardownBlock { source.arrive() }
            store.debugAddTransientSource(source)   // in use for whoever is watching, and never saved
            let asking = Task {
                if refreshing { await store.refreshChannels() } else { await store.loadChannels() }
            }
            await eventually("premise: \(what) is out, waiting for the source's channels", within: 5) { source.asked > 0 }

            try aProfileIsHeld()   // whoever is watching is held from here on, and the store is told

            XCTAssertTrue(store.remediaIsWithheld(id: source.sourceId), "premise: the source is held from this profile")
            XCTAssertTrue(store.sources.isEmpty, "premise: the hold left no source in use, so the load that follows it cancels nothing")
            source.arrive()
            await asking.value
            XCTAssertFalse(store.isLoadingChannels, "premise: what was out has landed")
            XCTAssertFalse(store.channels.contains { $0.sourceId == source.sourceId },
                           "\(what) that was out when the hold landed handed the held profile the source's channels")
            await store.removeSourceLocally(id: source.sourceId)   // nothing is held as the next round begins
        }
    }

    // MARK: - Remove Source

    /// A removal another device asked for does not ask whoever is watching: it takes the source
    /// away here though it is held.
    func test_aRemovalAnotherDeviceAskedFor_takesAwayASourceThatIsHeldHere() async throws {
        let id = await aSourceOfTheAppleTVsOwn("removed-elsewhere")
        try aProfileIsHeld()
        XCTAssertTrue(store.remediaIsWithheld(id: id), "premise: the source is held from this profile")
        let now = Date()
        let gone = SyncedAccounts.Entry(id: LiveTVDataStore.syncID(forSource: id), kind: "livetv", identity: nil,
                                        updatedAt: now.addingTimeInterval(60), deleted: true, body: nil)

        _ = try await look(at: [gone], now: now)

        XCTAssertFalse(isSaved(id), "a removal another device asked for left a held source on this Apple TV")
        XCTAssertFalse(store.remediaIsWithheld(id: id), "and it is still kept here")
    }

    /// Nothing changes for somebody who is not held: the source they remove is gone.
    func test_aSourceSomebodyWhoIsNotHeldRemoves_isGone() async throws {
        let id = await aSourceOfTheAppleTVsOwn("theirs-to-remove")

        await store.removeSource(id: id)

        XCTAssertFalse(isSaved(id), "somebody who is not held could not remove a source")
        XCTAssertFalse(store.hasSource(id: id))
    }

    func test_aSourceHeldFromWhoeverIsWatching_isNotTheirsToRemove_hereOrOnEveryDevice() async throws {
        let id = await aSourceOfTheAppleTVsOwn("not-theirs")
        try aProfileIsHeld()
        XCTAssertFalse(store.hasSource(id: id), "premise: the source is held from this profile")

        await store.removeSource(id: id, scope: .everywhere)
        await store.removeSource(id: id)

        XCTAssertTrue(isSaved(id), "a profile removed a source that is held from it")
        XCTAssertFalse(CloudSync.shared.isSignedOutHere(accountID: LiveTVDataStore.syncID(forSource: id)),
                       "and iCloud's books say it was removed on this Apple TV")
        RemediaProfiles.forgetAll()
        XCTAssertTrue(store.hasSource(id: id), "it is in use once nobody is held")
    }

    /// A Settings page builds its rows as it appears, and the server can give a user limits while
    /// the page is open. The source's page then still has Remove Source, which asks "this device
    /// only, or all devices" where iCloud shares the source.
    func test_removeSource_onAPageBuiltBeforeTheProfileWasHeld_asksNothing() async throws {
        let id = await aSourceOfTheAppleTVsOwn("stale-page")
        let press = try removeSourceRow(of: id)
        let page = try await aPageOnScreen()

        try aProfileIsHeld()
        press(page)

        try await Task.sleep(for: .milliseconds(500))   // a question is on its way a moment after the press
        XCTAssertNil(page.presentedViewController, "Remove Source asked a profile the source is held from")
    }

    /// The other side of the test before this one: nothing changes for somebody who is not held.
    func test_removeSource_forSomebodyWhoIsNotHeld_asksAsItDid() async throws {
        let id = await aSourceOfTheAppleTVsOwn("asks-as-it-did")
        let press = try removeSourceRow(of: id)
        let page = try await aPageOnScreen()

        press(page)

        await eventually("Remove Source asks somebody who is not held") { page.presentedViewController is ConfirmationPopupViewController }
    }

    // MARK: - What Settings offers a profile that is held

    private func rows(_ page: SettingsPage) -> [String] { SettingsContent.remediaRows(for: page).map(\.id) }

    /// A source such a profile added would be kept from it at once, could take the place of one
    /// that is kept from it, and would follow to the other Apple TVs with iCloud Sync on.
    func test_aProfileHeldToLimits_isNotOfferedAddLiveTVSource_andSomebodyWhoIsNotHeldIs() throws {
        XCTAssertTrue(rows(.iptv).contains("addLiveTVSource"), "somebody who is not held is offered Add Live TV Source")

        try aProfileIsHeld()

        XCTAssertFalse(rows(.iptv).contains("addLiveTVSource"), "a profile held to limits is offered Add Live TV Source")
    }

    /// With no Live TV, Settings' Live TV row leads to Live TV Sources alone, and that to Add
    /// Live TV Source alone. A profile that is not offered that has no use for the row. With the
    /// server's own Live TV the row is there, for the page's other settings.
    func test_aProfileHeldToLimits_hasNoLiveTVRowInSettings_untilItHasALiveTVOfItsOwnToSet() async throws {
        XCTAssertFalse(rows(.iptv).contains { $0.hasPrefix("src_") }, "premise: this Apple TV lists no Live TV source")
        XCTAssertTrue(rows(.root).contains("cat_liveTV"), "somebody who is not held has the row, which leads to adding a source")

        try aProfileIsHeld()
        XCTAssertFalse(rows(.root).contains("cat_liveTV"), "a profile held to limits, with no Live TV, has a Live TV row that leads nowhere")

        let server = SlowServerSource()
        server.answer()
        store.setServerSource(server, of: .jellyfin)   // the server's own Live TV, which is this profile's to watch
        addTeardownBlock { @MainActor in LiveTVDataStore.shared.setServerSource(nil, of: .jellyfin) }
        XCTAssertTrue(rows(.root).contains("cat_liveTV"), "with the server's Live TV the row is there")
        XCTAssertEqual(rows(.iptv), ["src_\(server.sourceId)"], "and Live TV Sources lists the server's, with nothing to add")
    }

    /// The page of a source is built again each time it comes back into view. One that was on
    /// screen when its source became held then has no Remove Source to press.
    func test_thePageOfASourceThatIsHeld_builtAgain_hasNoRemoveSource() async throws {
        let id = await aSourceOfTheAppleTVsOwn("built-again")
        SettingsContent.pendingSourceDetail = try XCTUnwrap(store.sources.first { $0.id == id }, "premise: the source is listed")
        addTeardownBlock { @MainActor in SettingsContent.pendingSourceDetail = nil }
        XCTAssertTrue(rows(.liveTVSourceDetail).contains("removeSource"), "premise: the page of a source offers Remove Source")

        try aProfileIsHeld()

        XCTAssertFalse(rows(.liveTVSourceDetail).contains("removeSource"), "the page of a held source, built again, offers Remove Source")
    }
}

/// A server's own Live TV that says whether it is connected only once the test lets it. While
/// that is out, so is the store's listing of its sources, which waits for every source's answer.
private final class SlowServerSource: LiveTVProvider, @unchecked Sendable {
    let sourceType: LiveTVSourceType = .jellyfin
    let sourceId = "hold-test-server"
    let displayName = "Hold Test Server"
    private let lock = NSLock()
    private var waiting: [CheckedContinuation<Void, Never>] = []
    private var answers = false

    var isConnected: Bool {
        get async {
            await withCheckedContinuation { continuation in
                let now = lock.withLock {
                    if !answers { waiting.append(continuation) }
                    return answers
                }
                if now { continuation.resume() }
            }
            return true
        }
    }

    /// From now on it answers, and whoever was waiting is answered.
    func answer() {
        let asked = lock.withLock {
            answers = true
            defer { waiting = [] }
            return waiting
        }
        asked.forEach { $0.resume() }
    }

    func fetchChannels() async throws -> [UnifiedChannel] { [] }
    func refreshChannels() async throws -> [UnifiedChannel] { [] }
    func fetchEPG(for channels: [UnifiedChannel], startDate: Date, endDate: Date) async throws -> [String: [UnifiedProgram]] { [:] }
    func getCurrentProgram(for channel: UnifiedChannel) async -> UnifiedProgram? { nil }
    func buildStreamURL(for channel: UnifiedChannel) -> URL? { nil }
}

/// A source of the Apple TV's own whose channels arrive only once the test lets them. Until
/// then whatever asked for them, a load of the channels or a refresh, is out.
private final class LateSource: LiveTVProvider, @unchecked Sendable {
    let sourceType: LiveTVSourceType = .xtream
    let sourceId = "xtream:hold-test-late-\(UUID().uuidString.prefix(8))"
    let displayName = "Hold Test Late"
    private let lock = NSLock()
    private var arrived = false
    private var asks = 0

    /// How many times its channels were asked for.
    var asked: Int { lock.withLock { asks } }

    /// From now on its channels arrive, for whoever was waiting too.
    func arrive() { lock.withLock { arrived = true } }

    var isConnected: Bool { get async { true } }

    func fetchChannels() async throws -> [UnifiedChannel] {
        lock.withLock { asks += 1 }
        while !lock.withLock({ arrived }) { try await Task.sleep(for: .milliseconds(5)) }
        return [UnifiedChannel(id: UnifiedChannel.makeId(sourceType: sourceType, sourceId: sourceId, channelId: "1"),
                               sourceType: sourceType, sourceId: sourceId, channelNumber: nil, name: displayName)]
    }
    func refreshChannels() async throws -> [UnifiedChannel] { try await fetchChannels() }
    func fetchEPG(for channels: [UnifiedChannel], startDate: Date, endDate: Date) async throws -> [String: [UnifiedProgram]] { [:] }
    func getCurrentProgram(for channel: UnifiedChannel) async -> UnifiedProgram? { nil }
    func buildStreamURL(for channel: UnifiedChannel) -> URL? { nil }
}

/// iCloud's record of sign-ins and Live TV sources, as a test filled it.
@MainActor
private final class Vault: AccountVaulting {
    private var held: SyncedAccounts

    init(holding entries: [SyncedAccounts.Entry]) { held = SyncedAccounts(entries: entries) }

    func fetch() async throws -> VaultSnapshot { VaultSnapshot(accounts: held, token: nil) }

    func save(_ accounts: SyncedAccounts, over snapshot: VaultSnapshot) async throws -> VaultSaveResult {
        held = accounts
        return .saved
    }
}
