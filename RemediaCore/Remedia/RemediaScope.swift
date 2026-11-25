// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaScope.swift
//  Remedia
//
//  What Remedia leaves out. The code behind each switch stays in the tree: a switch only keeps
//  its feature off the screen. Each use is one `if` or one filter, at the point where the app
//  reads a list or builds a screen.
//

import Foundation

nonisolated enum RemediaScope {
    /// Music libraries, and with them the music player.
    static let music = false
    /// Photo libraries, and with them the photo viewer, its settings and the pictures in a folder.
    static let photos = false
    /// Remedia's own backend: the TMDB proxy and the Insights API (`TMDBConfig`, `InsightsConfig`),
    /// which point at placeholders. Off: the settings only it answers are left out (the detail
    /// page's rating source, Send Diagnostics). Turning it on means pointing both at real hosts
    /// and the catalog's "Automatic" for the hero's choice back to "Trending".
    static let backend = false
    /// The Live TV card on the first screen, which adds a Live TV source of the user's own (an
    /// M3U playlist, an Xtream Codes account, a Dispatcharr server). Off: a new install is offered
    /// one thing, its Jellyfin server, whose own Live TV arrives with the sign-in. Such a source
    /// is still added under Settings, Live TV, Live TV Sources.
    static let liveTVOnSetup = false
    /// Deleting a file from the server.
    /// Off: no menu of the Apple TV app offers Delete, not even to an account its server
    /// lets delete, and the server is not asked. On: it is offered in the long-press menu of a
    /// tile and of an episode, and nowhere else. The iPhone and Mac apps, which are not being
    /// built, do not read this: they still delete through `BrowseStore.delete`.
    static let deleteMedia = false
    /// The Quality button on the rail of the player for a movie or an episode, which changes the
    /// stream's quality while a title is watched. Off: a title plays at the
    /// quality set in Settings, Playback (Streaming Quality, at home and away), and nothing in the
    /// player changes it. Live TV's player is another screen: there the same button opens a
    /// channel's other streams, and stays.
    static let qualityInPlayer = false
    /// What's On, Live TV's other layout: rows of cards of what is on now. Off: Live TV is always
    /// the Guide, whatever layout an older build saved, and neither Settings nor the sidebar's
    /// Live TV row offers a layout. Multiview's Add More still lists What's On's rows. The iPhone
    /// and Mac apps, which are not being built, do not read this: they still offer both.
    static let whatsOn = false
    /// Settings, About's two tools for reporting a remote problem: Input Diagnostics, which shows
    /// every press on screen, and Run Input Test. Off: neither row is listed,
    /// and a diagnostics switch an older build left on shows nothing.
    static let inputDiagnostics = false
    /// The card on the first screen that sets an Apple TV up from a phone, through the pairing
    /// service. On. Off: no card, no code, and no request to that service.
    static let pairing = true

    /// The libraries the app lists, out of a server's.
    static func listed(_ libraries: [MediaLibrary]) -> [MediaLibrary] {
        libraries.filter { ($0.kind != .music || music) && ($0.kind != .photos || photos) }
    }

    /// The kinds of library a server is asked for a Recently Added row of, out of `kinds`: none
    /// the app hides, whose row would be fetched at every read of the servers and never shown.
    static func listed(_ kinds: Set<MediaLibrary.LibraryKind>) -> Set<MediaLibrary.LibraryKind> {
        kinds.filter { ($0 != .music || music) && ($0 != .photos || photos) }
    }

    /// A folder's contents as the app lists them. A Home Videos library that mixes clips and
    /// pictures is browsed by folder.
    static func listed(_ entries: [FolderEntry]) -> [FolderEntry] {
        entries.filter { if case .photo = $0.content { photos } else { true } }
    }

    /// A folder listing that holds only what `listed` keeps.
    @MainActor static func listed(_ folders: any FolderProvider) -> any FolderProvider {
        photos ? folders : ListedFolders(all: folders)
    }
}

private struct ListedFolders: FolderProvider {
    let all: any FolderProvider

    func folderPage(in library: MediaLibrary, folder: MediaItemRef?, page: Page) async throws -> FolderPage {
        var page = page
        while true {
            let found = try await all.folderPage(in: library, folder: folder, page: page)
            let listed = RemediaScope.listed(found.entries)
            // A page of nothing but pictures would read as an empty folder: ask for the next one.
            guard listed.isEmpty, let next = found.nextPage, next.offset > page.offset else {
                return FolderPage(entries: listed, nextPage: found.nextPage)
            }
            page = next
        }
    }
}

extension CloudSync {
    /// What iCloud Sync carries for this device, and the Apple TV's Seerr. The Jellyfin sign-in
    /// is carried and never taken by a look: `SyncedAccountKind.remediaJellyfin`.
    static var syncedAccountKinds: [SyncedAccountKind] {
        accountKinds.map { $0.kind == SyncedAccountKind.jellyfin.kind ? .remediaJellyfin : $0 } + [.remediaSeerr]
    }
}
