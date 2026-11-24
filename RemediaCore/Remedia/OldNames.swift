// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  OldNames.swift
//  Remedia
//
//  The names builds before the rename saved data under, and two kept as they were. Every old
//  spelling the app still reads is here and nowhere else, so nobody is signed out and nothing
//  saved is lost. `OldNamesTests` pins each value: an old name is what an older build wrote,
//  and changing one here loses what was saved under it.
//

import Foundation

nonisolated enum OldNames {
    /// The Keychain service every item was kept under: sign-ins, PINs, Seerr's cookies, Live TV
    /// logins, the mark that Remedia was signed in here. `KeychainHelper` moves its items to the
    /// new service at its first use in each launch, and still reads it for an item that did not move.
    static let keychainService = "com.rivulet.plex"

    /// Keychain items that are copied to the new service and kept under the old one as well: the
    /// mark that Remedia was signed in here (`RemediaKeychainMark.key`). Builds before the rename
    /// read the old name alone, and the Keychain outlives a deleted app, so without the old copy
    /// such a build installed after a deletion would take the Apple TV for a new one and offer the
    /// iCloud card, one press round a PIN and a child's limits.
    static let keptUnderBothNames: Set<String> = ["remediaSignedInHere"]

    /// The prefix of Home's own row ids in a saved order, as in "rivulet.continueWatching".
    /// `HomeRowOrder.savedKeys` maps it to the new prefix as the order is read, since iCloud can
    /// carry the old spelling back from an Apple TV still on an older build.
    static let homeRowPrefix = "rivulet."

    /// Folders in Caches that older builds wrote: the artwork cache, and the cache of Plex's rows.
    /// Removed at launch. The artwork is fetched again, and nothing reads the other.
    static let cacheFolders = ["PlexImageCache", "PlexCache"]

    /// Kept as it is: the key of the device id the Jellyfin server knows this device by (sent as
    /// `DeviceId`). A new key would make the server list the device as a new one.
    static let deviceIDKey = "plexClientIdentifier"

    /// Kept as it is: the prefix of each title's saved subtitle delay (`subtitleDelayByMedia`),
    /// so the delays saved before the rename still apply.
    static let subtitleDelayPrefix = "plex:"
}
