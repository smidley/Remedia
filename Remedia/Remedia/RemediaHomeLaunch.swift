// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaHomeLaunch.swift
//  Remedia
//
//  Home at launch. Home showed its rows as soon as
//  the servers had been read, and the picture popped in after them; looked at before that read, it
//  said its library was empty. Remedia's film covers a launch's first seconds (`RemediaLaunchClip`),
//  and on a slow start, when Home is not ready by the end of the film, it shows its Loading until
//  its rows and its big picture can come together.
//

import Foundation

@MainActor
enum RemediaHomeLaunch {
    /// How long Home's rows wait for its big picture. A picture the backdrop loads, or fails to,
    /// ends the wait sooner. A test sets its own.
    static var pictureWait: Duration = .milliseconds(3500)

    /// Whether the servers' first read is still to begin. The store lists the servers signed in from
    /// its start (`ServerDataStore.init`) and reads them once the launch has made their providers
    /// (`ContentView`'s set-up makes them, then reads), so until then Home has nothing to show. Home
    /// took that for an empty library and gave its button focus.
    static func readIsDue(_ servers: ServerDataStore, providers: MediaProviderRegistry = .shared) -> Bool {
        servers.isSignedIn && providers.secondaryProviders.isEmpty
    }
}
