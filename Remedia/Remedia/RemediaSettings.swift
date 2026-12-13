// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaSettings.swift
//  Remedia
//
//  The Apple TV Settings rows `RemediaScope` leaves out, and the ones only Remedia has.
//  `SettingsPageViewController` builds every page through here. `SettingsContent.rows(for:)`
//  is left as it is, since its tests read it.
//

import UIKit

extension SettingsContent {
    /// A Settings page as Remedia shows it.
    static func remediaRows(for page: SettingsPage) -> [SettingsRowItem] {
        var rows = remediaRows(rows(for: page), on: page, liveTVSource: hasLiveTVSource)
        // Seerr is signed in to with the Jellyfin sign-in, so its row goes under that server's.
        if page == .root, JellyfinSession.account != nil, let server = rows.firstIndex(where: { $0.id == "cat_servers" }) {
            rows.insert(seerrRow, at: server + 1)
        }
        // Before the lines below, so a row one of them adds only beside a row this takes away is not added either.
        rows = heldFromLiveTVSources(rows, on: page)
        if page == .homeRows { rows = withHomeSwitches(rows) }
        if page == .appearance { rows = withSpoilerSafeSwitch(withLibrarySwitches(withTeaserSwitches(withSidebarSwitches(withNewTitleCardsSwitch(withStartupVideoSwitch(rows)))))) }
        if page == .jellyfin { rows = withProfiles(rows) }
        // A Live TV source of the user's own can be changed: a row on its page, and its form's last row.
        // A server's own cannot, and its page ends by saying where it is.
        if page == .liveTVSourceDetail { rows = RemediaSourceEdit.sayingWhere(RemediaSourceEdit.withEdit(rows)) }
        if RemediaSourceEdit.forms.contains(page) { rows = RemediaSourceEdit.asEdit(rows) }
        // Send Log goes where Send Diagnostics would be: last on About.
        return page == .about && JellyfinSession.account != nil ? rows + [RemediaLogReport.row] : rows
    }

    /// What a profile held to limits is not offered. The Apple TV's own Live TV sources are kept
    /// from it (`LiveTVDataStore.applyProfileRestrictions`), so one it added would be kept from it
    /// at once, could take the place of one that is kept from it, and would follow to the other
    /// Apple TVs with iCloud Sync on. So it has no Add Live TV Source, and no Live TV row where
    /// that row leads to nothing else: with no Live TV source listed, Live TV's page is Live TV
    /// Sources alone. And the page of a source that is kept from whoever is watching has no
    /// Remove Source: a page that was open when the limits arrived is built again as it comes
    /// back into view.
    private static func heldFromLiveTVSources(_ rows: [SettingsRowItem], on page: SettingsPage) -> [SettingsRowItem] {
        switch page {
        case .root where RemediaProfiles.activeHasLimits && !hasLiveTVSource:
            return rows.filter { $0.id != "cat_liveTV" }
        case .iptv where RemediaProfiles.activeHasLimits:
            return rows.filter { $0.id != "addLiveTVSource" }
        case .liveTVSourceDetail where pendingSourceDetail.map({ LiveTVDataStore.shared.remediaIsWithheld(id: $0.id) }) == true:
            return rows.filter { $0.id != "removeSource" }
        default:
            return rows
        }
    }

    /// The Jellyfin server's page with its saved users. They come first, over the server's own
    /// rows: Sign Out is not passed on the way to them, and it stays last. The page's own User
    /// row, which names the signed-in user, gives way to the list.
    private static func withProfiles(_ rows: [SettingsRowItem]) -> [SettingsRowItem] {
        let users = profileRows()
        guard !users.isEmpty else { return rows }
        return users + [SettingsRowItem.header("Server")] + rows.filter { $0.id != "jellyfinUserInfo" }.map(askingBeforeSignOut)
    }

    /// Sign Out signs every saved user out, and each has to be added again. With two or more it
    /// asks first, unless Sign Out's own question about the other devices is coming anyway. That
    /// one is not asked of a profile with limits, which is therefore asked here. Which of the
    /// two is coming is read at the press, as Sign Out reads its own: the server can say a user's
    /// limits while the page is open, and a page builds its rows only as it appears.
    private static func askingBeforeSignOut(_ row: SettingsRowItem) -> SettingsRowItem {
        let users = RemediaProfiles.all.map(\.account.userName)
        guard row.id == "jellyfinSignOut", users.count > 1, case .action(let destructive, let signOut) = row.kind,
              let account = JellyfinSession.account else { return row }
        return SettingsRowItem(id: row.id, verbatim: row.title, kind: .action(destructive: destructive, handler: { page in
            guard !RemediaSyncRow.signOutAsksAboutOtherDevices(of: account.providerID) else { return signOut(page) }
            page.present(ConfirmationPopupViewController(
                title: String(localized: "Sign Out of \(account.serverName)?"),
                message: String(localized: "Every user is signed out on this Apple TV: \(ListFormatter.localizedString(byJoining: users))."),
                confirmTitle: String(localized: "Sign Out"), destructive: true, onConfirm: { signOut(page) }), animated: true)
        }))
    }

    /// Home Rows with the switches of Home's rows that are Remedia's own, which the page's own list of
    /// Home's rows does not hold. Seasonal shows or hides the holiday's section and the year's
    /// (`RemediaSeasonStore.isOn`): they are made of a Jellyfin server's titles, so it is listed with one
    /// signed in, in season and out. Networks shows or hides Home's Networks row, and is not listed while
    /// Home has no such row to show. Find Something to Watch shows or hides Home's bar (`RemediaFunnelEntry.isOn`),
    /// which is offered only with a Jellyfin sign-in. Each is last among the rows that are on, or under Hidden from Home.
    /// Neither moves: the sections follow Continue Watching, and the Networks row is Home's last.
    private static func withHomeSwitches(_ rows: [SettingsRowItem]) -> [SettingsRowItem] {
        guard rows.contains(where: { $0.id == "resetHomeRows" }) else { return rows }
        let changesSides: (Bool, UIViewController) -> Void = { _, page in (page as? SettingsPageViewController)?.reloadRows() }
        var switches: [(row: SettingsRowItem, isOn: Bool)] = []
        if JellyfinSession.account != nil {
            let season = RemediaSeasonStore.shared
            switches.append((SettingsRowItem(id: "seasonalOnHome", title: "Seasonal", kind: .toggle(
                get: { season.isOn }, set: { season.isOn = $0 }, didChange: changesSides)), season.isOn))
            switches.append((SettingsRowItem(id: "funnelOnHome", title: "Find Something to Watch", kind: .toggle(
                get: { RemediaFunnelEntry.isOn }, set: { RemediaFunnelEntry.isOn = $0 }, didChange: changesSides)),
                             RemediaFunnelEntry.isOn))
        }
        if RemediaNetworkRow.homeHasNetworks {
            let id = RemediaNetworkRow.hiddenID
            switches.append((SettingsRowItem(id: "networksOnHome", title: "Networks", kind: .toggle(
                get: { !HomeRowSettings.isHidden(id) },
                set: { HomeRowSettings.setHidden(!$0, for: id) },
                didChange: changesSides)), !HomeRowSettings.isHidden(id)))
        }
        var rows = rows
        let caption = SettingsRowItem.header("Hidden from Home")
        for (row, isOn) in switches {
            // The rows that are on end at the first caption.
            let on = rows.firstIndex(where: \.isHeader) ?? rows.count
            if isOn {
                rows.insert(row, at: on)
            } else if let hidden = rows.firstIndex(where: { $0.id == caption.id }) {
                rows.insert(row, at: rows[(hidden + 1)...].firstIndex(where: \.isHeader) ?? rows.count)
            } else {
                rows.insert(contentsOf: [caption, row], at: on)
            }
        }
        return rows
    }

    /// The opening film's switch, in the page's first group, before Skip Preview. The film plays for
    /// everybody, so the row is there with or without a sign-in. Its reader is where the app's start
    /// arms the film (`RemediaLaunchClip.asked`).
    private static func withStartupVideoSwitch(_ rows: [SettingsRowItem]) -> [SettingsRowItem] {
        var rows = rows
        rows.insert(SettingsRowItem(id: "startupVideo", title: "Startup Video", kind: .toggle(
            get: { RemediaLaunchClip.isSwitchedOn }, set: { RemediaLaunchClip.isSwitchedOn = $0 })),
            at: rows.firstIndex { $0.id == "skipPreview" } ?? rows.firstIndex(where: \.isHeader) ?? rows.count)
        return rows
    }

    /// The cards in the corner for a title added while the app is open can be switched off.
    /// The switch is after Top Shelf, the other row about where new titles show
    /// outside the app's pages. A Jellyfin server's titles are what a card is of, so with none
    /// signed in there is no row.
    private static func withNewTitleCardsSwitch(_ rows: [SettingsRowItem]) -> [SettingsRowItem] {
        guard JellyfinSession.account != nil, let topShelf = rows.firstIndex(where: { $0.id == "topShelfStyle" }) else { return rows }
        var rows = rows
        rows.insert(SettingsRowItem(id: "newTitleCards", title: "New Title Cards", kind: .toggle(
            get: { RemediaNewTitleCards.isSwitchedOn }, set: { RemediaNewTitleCards.isSwitchedOn = $0 })), at: topShelf + 1)
        return rows
    }

    /// Which rows stand under a movie library in the sidebar: a switch for each, in the sidebar's own
    /// order, each on until it is switched off. After New Title Cards, in the page's first group. The
    /// rows are a Jellyfin server's, so with none signed in there are no switches. Off, Collections and
    /// the Time Machine have no row (`RemediaSidebarSwitch`), and the journeys have a row of cards on the
    /// Search page instead (`RemediaJourneyPlace`). Their reader is where the sidebar's rows are made
    /// (`RemediaCollectionsRow.added`); the journeys' is also read where the Search page lists its rows
    /// (`RemediaGenreRow.inserted`).
    private static func withSidebarSwitches(_ rows: [SettingsRowItem]) -> [SettingsRowItem] {
        guard JellyfinSession.account != nil else { return rows }
        var rows = rows
        let after = rows.firstIndex { $0.id == "newTitleCards" }.map { $0 + 1 }
        rows.insert(contentsOf: [
            SettingsRowItem(id: "collectionsInSidebar", title: "Collections in Sidebar", kind: .toggle(
                get: { RemediaSidebarSwitch.collections.isOn }, set: { RemediaSidebarSwitch.collections.isOn = $0 })),
            SettingsRowItem(id: "timeMachineInSidebar", title: "Time Machine in Sidebar", kind: .toggle(
                get: { RemediaSidebarSwitch.timeMachine.isOn }, set: { RemediaSidebarSwitch.timeMachine.isOn = $0 })),
            SettingsRowItem(id: "journeysInSidebar", title: "Journeys in Sidebar", kind: .toggle(
                get: { RemediaJourneyPlace.shared.inSidebar }, set: { RemediaJourneyPlace.shared.inSidebar = $0 })),
        ], at: after ?? rows.firstIndex(where: \.isHeader) ?? rows.count)
        return rows
    }

    /// What a movie library's page and a show library's page list: each library's own Continue Watching
    /// row (off unless switched on), a movie library's Collections row (on unless switched off), and a
    /// show library's shows as posters (Poster View, off). After the Library group's Recent Rows, under
    /// a header for each kind. The pages are a Jellyfin server's, so with none signed in there are no
    /// rows. Their reader is where a library's page lists its rows (`RemediaLibraryRows`) and draws its
    /// list (`RemediaShowCard.lists`); Poster View is also read for every row of shows (`RemediaShowCard.isRow`).
    private static func withLibrarySwitches(_ rows: [SettingsRowItem]) -> [SettingsRowItem] {
        guard JellyfinSession.account != nil, let recent = rows.firstIndex(where: { $0.id == "recentRows" }) else { return rows }
        func toggle(_ id: String, _ title: String.LocalizationValue, _ one: RemediaLibrarySwitch) -> SettingsRowItem {
            SettingsRowItem(id: id, title: title, kind: .toggle(get: { one.isOn() }, set: { one.set($0) }))
        }
        var rows = rows
        rows.insert(contentsOf: [
            .header("Movie Libraries"),
            toggle("moviesContinueWatching", "Continue Watching", .moviesContinueWatching),
            toggle("moviesCollectionsRow", "Collections Row", .moviesCollectionsRow),
            .header("TV Show Libraries"),
            toggle("showsContinueWatching", "Continue Watching", .showsContinueWatching),
            toggle("showsPosters", "Poster View", .showsPosters),
        ], at: recent + 1)
        return rows
    }

    /// Spoiler-safe episodes, under Details: off as the app comes, and each profile's own. The episodes are a
    /// Jellyfin server's, so with none signed in there is no row. Its reader is where an episode's card is
    /// configured (`RemediaSpoilerSafe.conceals`).
    private static func withSpoilerSafeSwitch(_ rows: [SettingsRowItem]) -> [SettingsRowItem] {
        guard JellyfinSession.account != nil else { return rows }
        var rows = rows
        let row = SettingsRowItem(id: "spoilerSafe", title: "Spoiler-Safe Episodes", kind: .toggle(
            get: { RemediaSpoilerSafe.isOn() }, set: { RemediaSpoilerSafe.set($0) }))
        // The Details group has no other row while Remedia's backend is off, and its caption goes with its last row.
        if let details = rows.firstIndex(where: { $0.id == "hdr_Details" }) {
            rows.insert(row, at: details + 1)
        } else {
            rows.insert(contentsOf: [.header("Details"), row], at: rows.firstIndex { $0.id == "hdr_Extras" } ?? rows.count)
        }
        return rows
    }

    /// A title's clips can be switched off in each of the two places they play by themselves,
    /// each by a switch of its own here in Appearance, on unless switched off.
    /// A group of its own, Teasers, after the page's first group and before Home's. The clips
    /// are a Jellyfin server's, so with none signed in there are no rows. Each row's reader is where
    /// its place's theme player asks whether a clip may play (`RemediaTeasers`).
    private static func withTeaserSwitches(_ rows: [SettingsRowItem]) -> [SettingsRowItem] {
        guard JellyfinSession.account != nil else { return rows }
        var rows = rows
        rows.insert(contentsOf: [
            .header("Teasers"),
            SettingsRowItem(id: "teasersHeroRotation", title: "Hero Rotation", kind: .toggle(
                get: { RemediaTeasers.inHeroRotation }, set: { RemediaTeasers.inHeroRotation = $0 })),
            SettingsRowItem(id: "teasersBackdrop", title: "Backdrop", kind: .toggle(
                get: { RemediaTeasers.inBackdrop }, set: { RemediaTeasers.inBackdrop = $0 })),
        ], at: rows.firstIndex(where: \.isHeader) ?? rows.count)
        return rows
    }

    /// What a server's row says on the right: Connected or Add, and never the server's name or
    /// Seerr's address. The name and the address are still on the server's own page.
    static func connection(_ isConnected: Bool) -> String {
        isConnected ? String(localized: "Connected") : String(localized: "Add")
    }

    /// A Live TV source is one the Live TV Sources page lists. Switched off, it is still listed.
    private static var hasLiveTVSource: Bool { rows(for: .iptv).contains { $0.id.hasPrefix("src_") } }

    static func remediaRows(_ rows: [SettingsRowItem], on page: SettingsPage? = nil,
                            liveTVSource: Bool = true) -> [SettingsRowItem] {
        // With no Live TV source the sidebar has no Live TV, so the page's other rows set
        // nothing. What stays is where a source is added.
        if !liveTVSource, let sources = rows.first(where: { $0.id == "liveTVSources" }) { return [sources] }
        let kept = rows.compactMap { row in
            switch row.id {
            case "cat_photos":
                return RemediaScope.photos ? row : nil
            // The Jellyfin server's row says whether one is connected, and never its name.
            case "jellyfinServer":
                guard case .navigationAction(let page, _, let prepare) = row.kind else { return row }
                return SettingsRowItem(id: row.id, verbatim: row.title, kind: .navigationAction(
                    page, value: { connection(JellyfinSession.account != nil) }, prepare: prepare))
            // iCloud Sync's row says the switch's own state, and when iCloud would not take the sign-ins.
            // A profile with limits has no such row: the switch reaches the other Apple TVs.
            case "iCloudSync":
                return RemediaSyncRow.reachesOtherDevices ? RemediaSyncRow.row(row) : nil
            // Servers is a page with one row: the top page opens what that row opens, and keeps
            // its own left-panel text.
            case "cat_servers":
                let servers = remediaRows(Self.rows(for: .servers))
                guard servers.count == 1 else { return row }
                return SettingsRowItem(id: row.id, verbatim: servers[0].title, kind: servers[0].kind)
            // Live TV has one layout, the Guide, so there is none to choose. With What's On back
            // the row is on Live TV's own page alone: Appearance repeated it.
            case "defaultLayout":
                return RemediaScope.whatsOn && page != .appearance ? row : nil
            // Settings only Remedia's own backend answers.
            case "detailRating", "sendDiagnostics":
                return RemediaScope.backend ? row : nil
            // The tools for reporting a remote problem.
            case "inputDiagnostics", "inputTest":
                return RemediaScope.inputDiagnostics ? row : nil
            default:
                return row
            }
        }
        // A caption goes with the last row under it.
        return kept.indices.filter { !kept[$0].isHeader || ($0 + 1 < kept.count && !kept[$0 + 1].isHeader) }.map { kept[$0] }
    }
}

extension SettingsDescriptorStore {
    /// The left panel's text for the rows only Remedia has, and for one inherited row worded anew here:
    /// the switch of a server's own Live TV (`src_showInLiveTV`). These are asked before the inherited
    /// descriptors, so their text for that row is not shown.
    static let remedia: [String: SettingDescriptor] = [
        "sendLog": SettingDescriptor(
            icon: "paperplane.fill",
            description: "Sends the app's setup and recent log to your Jellyfin server, to look into something that didn't play right. No passwords or tokens."
        ),
        "networksOnHome": SettingDescriptor(
            icon: "rectangle.grid.1x2",
            description: "Select to show or hide the Networks row on Home. Discover lists your networks and studios either way."
        ),
        "seasonalOnHome": SettingDescriptor(
            icon: "gift",
            description: "Select to show or hide Home's section for a holiday that is near, and for your year at its turn. Search shows both either way."
        ),
        "funnelOnHome": SettingDescriptor(
            icon: "sparkles",
            description: "Select to show or hide the Find Something to Watch bar on Home, which asks three questions and offers a few titles to play."
        ),
        "newTitleCards": SettingDescriptor(
            icon: "rectangle.badge.plus",
            description: "Shows a small card in the corner when a movie is added, when a show you are watching gets a new episode, or when something you asked for arrives. It stays a few seconds and needs no press."
        ),
        "teasersHeroRotation": SettingDescriptor(
            icon: "play.rectangle.on.rectangle",
            description: "Plays a title's trailer and theme video in the large picture at the top of a page, once you rest on it for three seconds."
        ),
        "startupVideo": SettingDescriptor(
            icon: "film",
            description: "Plays Remedia's logo video, with its sound, each time the app starts. Off: the app opens without it."
        ),
        "teasersBackdrop": SettingDescriptor(
            icon: "play.rectangle",
            description: "Plays a title's trailer and theme video behind its own page."
        ),
        "collectionsInSidebar": SettingDescriptor(
            icon: "square.stack",
            description: "A movie library's collections, as a row under the library. Off: no row there. The library's own page still has its Collections view."
        ),
        "moviesContinueWatching": SettingDescriptor(
            icon: "play.circle",
            description: "Lists a movie library's own Continue Watching row on its page. Home's row is there either way."
        ),
        "moviesCollectionsRow": SettingDescriptor(
            icon: "square.stack",
            description: "Lists a movie library's collections as a row on its page. Off: no row, and the library's Collections view still lists them."
        ),
        "showsContinueWatching": SettingDescriptor(
            icon: "play.circle",
            description: "Lists a TV show library's own Continue Watching row on its page. Home's row is there either way."
        ),
        "showsPosters": SettingDescriptor(
            icon: "rectangle.portrait.on.rectangle.portrait",
            description: "Shows TV shows as posters, in their library and in every row of shows. Off: wide cards."
        ),
        "timeMachineInSidebar": SettingDescriptor(
            icon: "clock.arrow.circlepath",
            description: "A movie library's films by decade and by year, as a row under the library. Off: no row there, and the Time Machine is not offered."
        ),
        "journeysInSidebar": SettingDescriptor(
            icon: "point.topleft.down.to.point.bottomright.curvepath",
            description: "Your best films of a theme, in the order they were made. On: a row under Movies. Off: a row on the Search page."
        ),
        "spoilerSafe": SettingDescriptor(
            icon: "eye.slash",
            description: "An unwatched episode shows its season's artwork and number, not its picture, title or plot, until you hold Select and choose Reveal Episode. Each profile has its own."
        ),
        "seerr": SettingDescriptor(
            icon: "plus.circle",
            description: "Connect your Seerr server to see titles you don't have yet, and to request them."
        ),
        "seerrURL": SettingDescriptor(
            icon: "globe",
            description: "Your Seerr server's address with its port, like http://192.168.1.100:5055."
        ),
        "seerrPassword": SettingDescriptor(
            icon: "key",
            description: "Asked for when Quick Connect is off on your Jellyfin server, or Seerr is older than 3.4. It is used once and not kept."
        ),
        "seerrConnect": SettingDescriptor(
            icon: "link",
            description: "Signs you in to Seerr with your Jellyfin sign-in."
        ),
        "seerrSignOut": SettingDescriptor(
            icon: "rectangle.portrait.and.arrow.right",
            description: "Signs every user of this Apple TV out of Seerr and forgets its address."
        ),
        "profile": SettingDescriptor(
            icon: "person.crop.circle",
            description: "A user of your Jellyfin server on this Apple TV. Select to set a PIN, or to remove the user from this Apple TV."
        ),
        "profileAlone": SettingDescriptor(
            icon: "person.crop.circle",
            description: "The one user of your Jellyfin server on this Apple TV. Select to choose a picture, which is set on your Jellyfin server too, or to set a PIN that Who's Watching asks for as the app opens."
        ),
        "profileAdd": SettingDescriptor(
            icon: "person.crop.circle.badge.plus",
            description: "Add another user of your Jellyfin server, with a code they enter in Jellyfin or with their name and password. Each has its own Home and the limits set for it in Jellyfin."
        ),
        "profileStart": SettingDescriptor(
            icon: "person.2.circle",
            description: "Ask who is watching each time, or open as one user. A user with a PIN cannot be that user."
        ),
        // The two rows of a Live TV source that is being changed (`RemediaSourceEdit`).
        "editSource": SettingDescriptor(
            icon: "pencil",
            description: "Change this source's name, its address or its login. The connection is checked before anything is saved."
        ),
        "saveSource": SettingDescriptor(
            icon: "checkmark.circle.fill",
            description: "Checks the connection and saves your changes if it works. If it does not, you are told why, and the source stays as it was."
        ),
        // A server's own Live TV says whose it is (`RemediaSourceEdit.sayingWhere`): beside the switch on its
        // page, where the words before said only what Off hides, and beside each row of the list of sources,
        // where nothing was said (`remediaDescriptor`).
        "src_showInLiveTV": SettingDescriptor(
            icon: "tv.and.mediabox",
            description: "These are your server's own channels. Off takes them out of Live TV. The server's libraries stay."
        ),
        "sourceOfAServer": SettingDescriptor(
            icon: "server.rack",
            description: "Your server's own Live TV, listed because you are signed in to it. Select to show or hide it."
        ),
        "sourceAddedHere": SettingDescriptor(
            icon: "list.bullet",
            description: "A source you added. Select to change or remove it."
        ),
    ]

    /// The text for a row of Remedia's, whose id may name what it is about: each saved user's row is
    /// "profile_<id>", and each row of the list of Live TV sources "src_<the source's id>". Of a source the
    /// text says what it is: a server's own Live TV, shown or switched off, or a source added here. The
    /// sources are the ones the list's own builder lists (`SettingsContent.iptv`, in
    /// `SettingsPageModels.swift`): a kind of source added there has a row with no text until it is
    /// listed here too.
    static func remediaDescriptor(for id: String) -> SettingDescriptor? {
        if let ours = remedia[id] ?? (id.hasPrefix("profile_") ? remedia[RemediaProfiles.all.count == 1 ? "profileAlone" : "profile"] : nil) { return ours }
        guard id.hasPrefix("src_") else { return nil }
        let store = LiveTVDataStore.shared
        let listed = store.sources + [JellyfinLiveTVProvider.hiddenSource].compactMap { $0 }
        return listed.first { "src_\($0.id)" == id }
            .flatMap { remedia[$0.sourceType.followsServer ? "sourceOfAServer" : "sourceAddedHere"] }
    }
}
