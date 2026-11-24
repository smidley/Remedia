// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaGuideUpdate.swift
//  Remedia
//
//  A guide update that leaves the main thread alone.
//
//  The Live TV store is a main-actor object. After the first six hours it fills the guide out to
//  eight days in half-day chunks, about fifteen of them after the first visit to Live TV, and
//  reads the next hours again every half hour. Each of those merged the chunk into the whole
//  guide on the main thread, and the write then looked at every programme of every channel for an
//  event slot, with two regular expressions each. It wrote, and looked, also when no source had
//  sent anything, and when what the sources sent was what the guide held.
//
//  Four things change that, each a marked line of `LiveTVDataStore.swift`:
//
//  - An update that brought nothing writes nothing (`mergeEPG`).
//  - Nor does an update that leaves the guide as it was (`mergeEPG`). That is the half-hourly read
//    on most evenings: the programmes the guide holds, read anew. Written, they had every screen
//    that watches the guide drawn again, and the Guide made its programmes and its rows again.
//    So the merge hands a channel it leaves as it was the very array the guide had
//    (`merging`, below, off the main thread). Two arrays that are the same storage are equal at
//    once: the store sees that nothing changed with one look at each channel, and when some
//    channels did change, whoever holds the guide against the one before, as SwiftUI does for the
//    Guide, goes through those channels alone.
//  - The merge is made off the main thread and written back on it (`merged`, called in
//    `mergeEPG`). Another write can land while it is being made: a second update, a source taken
//    away. The store counts its writes (`remediaEPGWrites`, in `epg`'s `didSet`), and a merge made
//    from a guide that was written since is made again from the guide as it then is, so no write
//    is lost.
//  - The write of an update looks for event slots in what arrived, not in the whole guide
//    (`remediaArriving`, set around the write in `mergeEPG` and read in `rememberEventSlots`).
//    The store only ever adds to the channels it has seen an event slot on, and everything a
//    merge adds to the guide is in what arrived, so nothing is missed. An update that is not
//    written added nothing. A full load, and a source taken away, look through the whole guide
//    as before.
//
//  A title's first letter is not looked at before a regular expression is run: that would have
//  to know the wording of the store's two patterns, and a half-day chunk is a few thousand titles.
//
//  This file and the store are in `RemediaCore/`, which the iPhone and Mac apps share.
//

import Foundation

nonisolated enum RemediaGuideUpdate {

    /// `incoming` merged into `store`'s guide for `from..<to`, made off the main thread. nil when
    /// a full load began meanwhile or the update was cancelled: `mergeEPG` gives up then, as it
    /// does when either happened during its fetch.
    @MainActor
    static func merged(_ incoming: [String: [UnifiedProgram]], from: Date, to: Date,
                       into store: LiveTVDataStore) async -> [String: [UnifiedProgram]]? {
        while true {
            let (guide, written) = (store.epg, store.remediaEPGWrites)
            let merged = await merging(incoming, into: guide, from: from, to: to, telling: onMerge)
            guard !store.isLoadingEPG, !Task.isCancelled else { return nil }
            // Written while the merge was made: what was made is of a guide that is gone.
            if store.remediaEPGWrites == written { return merged }
        }
    }

    @concurrent
    private static func merging(_ incoming: [String: [UnifiedProgram]], into guide: [String: [UnifiedProgram]],
                                from: Date, to: Date,
                                telling: (@Sendable () -> Void)?) async -> [String: [UnifiedProgram]] {
        telling?()
        var merged = LiveTVDataStore.merging(incoming, into: guide, from: from, to: to)
        // A channel the update leaves as it was keeps the array it had: the same storage, so equal
        // at once, where a new array of the same programmes is gone through programme by programme.
        for id in incoming.keys { if let had = guide[id], merged[id] == had { merged[id] = had } }
        return merged
    }

    /// A source listed as one whose guide failed (`epgIssues`) is listed no longer once an update
    /// brought one of its channels a programme that is on now: its rows have a guide again. One
    /// marked line of `mergeEPG`. So the Guide's note of a failed guide link clears by itself as
    /// soon as the link works again.
    ///
    /// Before, the list was what the last full load of the guide found, and stood until the next, up to
    /// six hours on. A link that failed once and answered the store's next read of the next hours,
    /// half an hour later, had its rows filled and was still said to have failed. The later hours the
    /// store fills in after a full load are no guide for now: an update that brought only those
    /// leaves the list as it is, since the source's rows still say they have no guide.
    ///
    /// It is asked of what arrived, before `mergeEPG` looks whether the guide changed. A link that
    /// came back with a programme that had not begun has rows with a guide once that programme is
    /// on, and the read that finds it on brings nothing the guide lacks, so nothing is written then.
    @MainActor
    static func cameBack(_ arrived: [String: [UnifiedProgram]], in store: LiveTVDataStore, now: Date = Date()) {
        let listed = Set(store.epgIssues.map(\.sourceId))
        guard !listed.isEmpty else { return }
        // Only the listed sources' channels are looked at, each until one of its programmes is on now.
        func isOnNow(_ channel: UnifiedChannel) -> Bool {
            arrived[channel.id]?.contains { $0.startTime <= now && $0.endTime > now } ?? false
        }
        let back = Set(store.channels.lazy.filter { listed.contains($0.sourceId) && isOnNow($0) }.map(\.sourceId))
        if !back.isEmpty { store.epgIssues.removeAll { back.contains($0.sourceId) } }
    }

    /// What a write of the guide looks through for event slots, as it was handed over.
    @MainActor
    static func looked(through guide: [String: [UnifiedProgram]]) -> [String: [UnifiedProgram]] {
        onLook?(guide)
        return guide
    }

    /// For a test: told that a merge is being made, on the thread that makes it.
    @MainActor static var onMerge: (@Sendable () -> Void)?
    /// For a test: told what a write of the guide looked through for event slots.
    @MainActor static var onLook: (([String: [UnifiedProgram]]) -> Void)?
}
