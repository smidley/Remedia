// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaNetworkLogos.swift
//  Remedia
//
//  A network's logo, which its tile and its page show in place of its name in text.
//  The logos are TMDB's, in white as Seerr's
//  own Discover page shows them. The app asks the user's Seerr which file a network's logo is,
//  once a week, and keeps the answer: TMDB changes the files, so none is carried in the app.
//  With no Seerr connected, and for a network Seerr has no logo for, the name stays in type.
//
//  A Jellyfin server has pictures of its own for studios. They are no use here: each is a
//  coloured card in a style of its own, many are years old, and the list they come from has
//  none for Disney+, Prime Video, Apple TV, Paramount+ or Peacock.
//

import UIKit

@MainActor
final class RemediaNetworkLogos {
    static let shared = RemediaNetworkLogos()

    static let key = "remediaNetworkLogos"
    /// An answer is good for this long, "no logo" included.
    static let lifetime: TimeInterval = 7 * 24 * 3600
    /// Posted by a store whose logos changed, or whose Seerr came or went. Its object is the store.
    static let changedNotification = Notification.Name("remedia.networkLogos.changed")
    /// Seerr's word on relaying pictures is read again this often when nothing else is asked.
    private static let relayLifetime: TimeInterval = 600

    private struct Logo: Codable, Equatable {
        /// nil: Seerr has no logo for it.
        let path: String?
        let asked: Date
    }

    private struct Kept: Codable, Equatable {
        /// By network key.
        var logos: [String: Logo] = [:]
        /// Seerr hands pictures out itself (its Enable Image Caching). nil until this connection
        /// has said: TMDB's picture site is used only while Seerr does not, so until then
        /// no picture has an address.
        var relays: Bool?
    }

    private let defaults: RemediaKeptRecords   // files under Caches for the app (RemediaKeptFiles), a test's suite for a test
    private let cached: (URL) -> UIImage?
    private let load: (URL) async -> UIImage?
    private let now: () -> Date
    private var kept: Kept
    /// The Seerr the app is connected to. Read when the connection may have changed, not at
    /// every tile: reading the connection reads the Keychain.
    private var seerr: URL?
    private var relayAsked: Date?
    /// The networks being asked about now.
    private var asking: Set<String> = []

    /// `cached` and `picture` are the app's image cache, unless a test passes others.
    init(defaults: UserDefaults = .standard,
         cached: ((URL) -> UIImage?)? = nil,
         picture: ((URL) async -> UIImage?)? = nil,
         now: @escaping () -> Date = Date.init) {
        self.defaults = RemediaKeptFiles.records(for: defaults)
        self.cached = cached ?? { ImageCacheManager.shared.cachedImage(for: $0) }
        self.load = picture ?? { await ImageCacheManager.shared.image(for: $0) }
        self.now = now
        kept = self.defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(Kept.self, from: $0) } ?? Kept()
        seerr = RemediaSeerr.account?.serverURL
    }

    /// The white logo's address, while Seerr is connected, has given one, and has said whether
    /// it relays pictures.
    func url(for network: RemediaNetwork) -> URL? {
        guard let seerr, let relays = kept.relays, let path = kept.logos[network.key]?.path else { return nil }
        return RemediaSeerrPictures.url(path, size: RemediaSeerrPictures.whiteLogo, seerr: seerr, relays: relays)
    }

    /// The logo, if it is in memory already.
    func cachedPicture(for network: RemediaNetwork) -> UIImage? {
        url(for: network).flatMap(cached)
    }

    /// The logo, loaded. nil with no address, and when it will not load.
    func picture(for network: RemediaNetwork) async -> UIImage? {
        guard let url = url(for: network) else { return nil }
        return await load(url)
    }

    /// Seerr was connected or signed out: the tiles look again now. Whether pictures are relayed
    /// is the connection's to say, so it is not known again until asked.
    func connectionChanged() {
        seerr = RemediaSeerr.account?.serverURL
        relayAsked = nil
        kept.relays = nil
        save()
        NotificationCenter.default.post(name: Self.changedNotification, object: self)
    }

    private func save() {
        if let data = try? JSONEncoder().encode(kept) { defaults.set(data, forKey: Self.key) }
    }

    /// Asks Seerr about the networks not asked about this week, all at once, and whether it
    /// relays pictures. An answer that fails records nothing, so it is asked for again.
    func refresh(for networks: [RemediaNetwork]) async {
        seerr = RemediaSeerr.account?.serverURL
        guard seerr != nil, !networks.isEmpty, let client = RemediaSeerr.client else { return }
        let at = now()
        let due = networks.filter { network in
            guard !asking.contains(network.key) else { return false }
            guard let logo = kept.logos[network.key] else { return true }
            return at.timeIntervalSince(logo.asked) >= Self.lifetime
        }
        let relayIsDue = relayAsked.map { at.timeIntervalSince($0) >= Self.relayLifetime } ?? true
        guard !due.isEmpty || relayIsDue else { return }

        asking.formUnion(due.map(\.key))
        async let way = RemediaSeerrPictures.way(of: client)
        let answers = await Self.logos(of: due, from: client)
        let relayed = await way?.relays
        asking.subtract(due.map(\.key))

        var next = kept
        // What is no file name is kept as "no logo".
        for (key, path) in answers {
            next.logos[key] = Logo(path: path.flatMap { RemediaSeerrPictures.isFileName($0) ? $0 : nil }, asked: at)
        }
        if let relayed {
            next.relays = relayed
            relayAsked = at
        }
        guard next != kept else { return }
        kept = next
        save()
        NotificationCenter.default.post(name: Self.changedNotification, object: self)
    }

    // MARK: - Seerr's answers

    private nonisolated struct Answer: Decodable, Sendable {
        let logoPath: String?
    }

    /// Each network's logo file, for the networks Seerr answered about.
    private static func logos(of networks: [RemediaNetwork], from client: RemediaSeerrClient) async -> [(key: String, path: String?)] {
        await withTaskGroup(of: (key: String, path: String?)?.self) { group in
            for network in networks {
                group.addTask {
                    guard let answer: Answer = try? await client.get(network.seerrPath) else { return nil }
                    return (network.key, answer.logoPath)
                }
            }
            var found: [(key: String, path: String?)] = []
            for await answer in group {
                if let answer { found.append(answer) }
            }
            return found
        }
    }
}
