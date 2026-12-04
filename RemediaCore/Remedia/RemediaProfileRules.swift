// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaProfileRules.swift
//  Remedia
//
//  The rules of a profile switch that every app shares: when the app asks who is watching, and
//  what a switch does besides making another saved user the sign-in. Each app draws its own
//  Who's Watching screen and gives the switch its own hooks.
//

import Foundation

/// What a profile switch must do beside the sign-in, given by each app.
struct RemediaProfileHooks {
    /// Read the servers again: the user's sign-in was not changed after all.
    var reload: () -> Void
    /// Empty everything the app keeps by server and not by user.
    var forget: () -> Void
    /// Stop drawing a kept copy of the user before's rows.
    var stopKeep: () -> Void
}

@MainActor
enum RemediaProfileRules {
    enum Outcome: Equatable {
        case entered
        /// The user's sign-in is dead: its password signs it in again.
        case dead
        /// The server knows the user and is not letting it in right now.
        case refused
    }

    /// How long the app may be away before coming back asks who is watching.
    static let away: TimeInterval = 30

    /// With two users or more, or one with a PIN: a lone user with no PIN opens straight in.
    static func asksAtAStart(users: [String]? = nil,
                             hasPIN: @MainActor (String) -> Bool = { RemediaProfilePIN.has($0) }) -> Bool {
        let users = users ?? RemediaProfiles.all.map(\.id)
        return users.count > 1 || users.first.map(hasPIN) == true
    }

    /// Makes `userID` the user who is watching. The server is asked about the user first, with
    /// the user's own token, for `patience` seconds at most. Where the user is not entered, the
    /// app stays as it was.
    static func enter(_ userID: String, patience: TimeInterval, hooks: RemediaProfileHooks,
                      closesWhatIsOpen: () -> Void, onEntered: () -> Void, note: (String) -> Void) async -> Outcome {
        let began = Date()
        // The request is not cancelled when `patience` runs out: an answer that lands later
        // still brings the user's limits up to date.
        let asking = Task { await RemediaProfiles.ask(userID) }
        let answer = await RemediaSeerrLists.first(asking, before: Task { try? await Task.sleep(for: .seconds(patience)) })
        var said = ""
        switch answer {
        case .dead?:
            note("Profile switch: not entered, the sign-in is dead")
            return .dead
        case .refused?:
            note("Profile switch: not entered, the server refuses the user for now")
            return .refused
        // No answer is not a refusal: the user is entered with its limits as last read, and
        // Home is what it is on any start with the server away.
        case .unreachable?: said = ", the server gave no answer"
        case nil: said = ", the server gave no answer in time"
        case .fine?: break
        }
        guard userID != JellyfinSession.account?.userID else { return .entered }
        closesWhatIsOpen()
        // Nothing waits between the emptying and the new sign-in, so no load of the user
        // before can put a row back in that moment.
        hooks.forget()
        hooks.stopKeep()
        do {
            try await RemediaProfiles.enter(userID)
        } catch {
            // No token for that user: the app is still the user before, whose rows come back.
            hooks.reload()
            note("Profile switch: not entered, no sign-in is kept for the user")
            return .dead
        }
        // Live TV applies its rule for a user with limits when it is told the sign-in changed.
        LiveTVDataStore.shared.profileRestrictionsChanged()
        onEntered()
        // What a switch costs is not known, so the log is told: a time, and no name.
        note("Profile switch: entered in " + String(format: "%.1f s", Date().timeIntervalSince(began)) + said)
        return .entered
    }

    /// What every app keeps by server and not by user, in the stores that live in `RemediaCore`.
    /// Each app's `forget` hook calls it beside its own stores.
    static func forgetShared() {
        // The server's Live TV holds the old user's token, and is only added when none is there.
        JellyfinLiveTVProvider.sync(nil)
        // The Genres row, the Moods row and the Journeys row, and the listing of the libraries
        // they are made of.
        RemediaGenreStore.shared.forget()
        RemediaLibraryListing.shared.forget()
        RemediaNetworkTitles.shared.forgetAll()
        RemediaCollectionsLists.shared.forgetAll()
        // The Seerr session, and what Seerr's lists and a title's page kept under it.
        RemediaSeerr.putAway()
    }
}
