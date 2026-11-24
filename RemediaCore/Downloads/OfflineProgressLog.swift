// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2025-2026 Bain Gurley

import Foundation

/// Progress that could not reach the server, replayed on the next connection.
nonisolated struct OfflineProgressLog: Codable, Sendable, Equatable {
    nonisolated struct Entry: Codable, Sendable, Equatable {
        /// The server, as `DownloadRecord.providerID` names it.
        var providerID: String
        var profileID: String?
        var accountID: String? = nil
        var itemID: String
        var sourceID: String? = nil
        var offsetMs: Int
        var durationMs: Int?
        var watched: Bool
        var at: Date

        init(providerID: String, profileID: String?, accountID: String? = nil, itemID: String, sourceID: String? = nil,
             offsetMs: Int, durationMs: Int?, watched: Bool, at: Date) {
            self.providerID = providerID
            self.profileID = profileID
            self.accountID = accountID
            self.itemID = itemID
            self.sourceID = sourceID
            self.offsetMs = offsetMs
            self.durationMs = durationMs
            self.watched = watched
            self.at = at
        }
    }

    var entries: [Entry] = []

    /// One entry per server, profile, account and item: the latest position, watched if ever watched.
    mutating func record(_ entry: Entry) {
        guard let i = entries.firstIndex(where: {
            $0.providerID == entry.providerID && $0.profileID == entry.profileID && $0.accountID == entry.accountID
                && $0.itemID == entry.itemID
        }) else {
            entries.append(entry)
            return
        }
        let old = entries[i]
        var merged = entry.at >= old.at ? entry : old
        merged.watched = old.watched || entry.watched
        entries[i] = merged
    }

    /// False when the server saw a view at or after this entry, so a later view is never overwritten.
    static func shouldReplay(_ entry: Entry, serverLastViewedAt: Date?) -> Bool {
        guard let serverLastViewedAt else { return true }
        return serverLastViewedAt < entry.at
    }

    /// Where a downloaded item resumes: the server's offset, unless an unsent entry is newer than its last view.
    static func resumeOffsetMs(serverOffsetMs: Int?, serverLastViewedAt: Date?, pending: Entry?) -> Int? {
        if let pending, shouldReplay(pending, serverLastViewedAt: serverLastViewedAt) { return pending.offsetMs }
        return serverOffsetMs
    }

    /// What to do with an entry whose send failed.
    enum Verdict: Equatable {
        /// Give up on the entry.
        case drop
        /// Keep the entry for the next run and go on with the rest.
        case keep
        /// The server is out of reach or refused us: keep everything and end the run.
        case stop
    }

    static func verdict(for error: Error) -> Verdict {
        if error is URLError || error is CancellationError { return .stop }
        switch error as? MediaProviderError {
        case .unreachable?, .unauthorized?: return .stop
        case .backendSpecific?: return .keep
        default: return .drop
        }
    }

    /// Sends `entries` in order and returns whether any was sent. A transport error stops the run
    /// and keeps the rest, a 5xx keeps that entry, and any other failure drops it.
    static func replay(
        _ entries: [Entry],
        isolation: isolated (any Actor)? = #isolation,
        serverLastViewedAt: (Entry) async throws -> Date?,
        send: (Entry) async throws -> Void,
        remove: (Entry) -> Void
    ) async -> Bool {
        var sent = false
        for entry in entries {
            do {
                if shouldReplay(entry, serverLastViewedAt: try await serverLastViewedAt(entry)) {
                    try await send(entry)
                    sent = true
                }
            } catch {
                switch verdict(for: error) {
                case .stop: return sent
                case .keep: continue
                case .drop: break
                }
            }
            remove(entry)
        }
        return sent
    }

    static func load(from url: URL) -> OfflineProgressLog {
        DownloadsJSONFile.load(OfflineProgressLog.self, from: url) ?? OfflineProgressLog()
    }

    func save(to url: URL) throws {
        try DownloadsJSONFile.save(self, to: url)
    }
}

/// Replaying a Jellyfin account's entries through the provider.
nonisolated enum ProviderProgressReplay {
    /// The entries that belong to this server, account and profile.
    static func due(_ entries: [OfflineProgressLog.Entry], providerID: String, accountID: String?,
                    profileID: String?) -> [OfflineProgressLog.Entry] {
        entries.filter { $0.providerID == providerID && $0.accountID == accountID && $0.profileID == profileID }
    }

    /// Sends each entry's position, then marks it played when it was watched, unless the server saw a
    /// later view. Returns whether anything was sent.
    static func replay(
        _ entries: [OfflineProgressLog.Entry],
        isolation: isolated (any Actor)? = #isolation,
        provider: any MediaProvider,
        remove: (OfflineProgressLog.Entry) -> Void
    ) async -> Bool {
        func ref(_ entry: OfflineProgressLog.Entry) -> MediaItemRef {
            MediaItemRef(providerID: provider.id, itemID: entry.itemID)
        }
        return await OfflineProgressLog.replay(
            entries,
            serverLastViewedAt: { try await provider.fullDetail(for: ref($0)).item.userState.lastViewedAt },
            send: { entry in
                try await provider.updateProgress(ref(entry), position: TimeInterval(entry.offsetMs) / 1000)
                if entry.watched { try await provider.markPlayed(ref(entry)) }
            },
            remove: remove)
    }
}
