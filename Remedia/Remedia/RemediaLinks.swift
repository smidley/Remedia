// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaLinks.swift
//  Remedia
//
//  A Top Shelf item or a `remedia://` link waits in `DeepLinkHandler` until the shell is ready
//  (`isShellReady`): a link may open once a server is signed in, which is also when its server
//  can be asked for the title.
//

import Foundation

@MainActor
enum RemediaLinks {
    /// Called each time the signed-in servers are read (`ServerDataStore.reload`): at launch,
    /// after a sign-in or sign-out, and on each return to the app. A link that came first, as
    /// one that opens the app does, is delivered then. `links`, `gate` and `look` are the app's
    /// own unless a test passes others.
    static func serversChanged(signedIn: Bool, links: DeepLinkHandler? = nil, gate: RemediaProfileGate? = nil,
                               look: RemediaNewTitlesLook? = nil) {
        // The saved users follow the sign-in, and the limits of whoever is watching are read again.
        // A user saved just now is one nothing is known of, held to limits until the server says.
        // Seerr's titles and the Apple TV's own Live TV sources follow whatever is saved of a user
        // (`RemediaProfiles.save`), so nothing here has to tell them.
        RemediaProfiles.noteActive()
        // An Apple TV that holds a sign-in is marked as one that had one. Deleted and installed
        // again, Remedia is then not offered the sign-in iCloud holds (`RemediaCloud.signInOnOffer`).
        if JellyfinSession.account != nil { RemediaCloud.signedInHere.set() }
        // A sign-in ends a setup that waited from a phone, and one past its deadline is deleted whenever the app runs.
        RemediaPairingSession.tidy(signedIn: signedIn)
        Task {
            await RemediaProfiles.refreshActive()
            // The server's rating table may have been read too: Seerr's titles are judged by it. And a
            // user the server had said nothing of may by now be signed in to Seerr by itself.
            RemediaSeerr.limitsRead()
            (gate ?? .shared).noteWhetherHeld()
            // A picture the server gave no answer for when it was chosen is sent now, whoever's it is.
            for waiting in RemediaProfiles.all where waiting.unsentPicture != nil { await RemediaProfilePictures.send(for: waiting.id) }
        }
        // Each user's Seerr session is its own, and Seerr's titles are held to the user's limits as last read.
        RemediaSeerr.jellyfinChanged()
        // The shortlist follows the rows: a title watched since it was set aside leaves it.
        RemediaShortlist.followTheServer()
        // The rows are being read: the look for a title added while the app is open follows them.
        (look ?? .shared).follow(signedIn: signedIn)
        // With Content Filtering or Generated Subtitles on, the speech model is fetched now if it is
        // not on the device, and not first when a title that needs it starts.
        if signedIn { SpeechModelStore.shared.prepareIfWanted() }
        guard signedIn else { return }
        // While the app asks who is watching a link waits for a user: the gate says when.
        guard !(gate ?? .shared).isUp else { return }
        (links ?? .shared).isShellReady = true
    }

    /// Whether `now` is the sign-in a link's title was `asked` of. Two users of one server have
    /// one provider id, so the provider itself is compared: a title answered for the user before
    /// is not opened for whoever is watching now. A provider that is a value has no self to
    /// compare, and counts as the same.
    static func isSameSignIn(_ asked: any MediaProvider, _ now: (any MediaProvider)?) -> Bool {
        MediaProviderRegistry.isSameSignIn(asked, now)
    }
}
