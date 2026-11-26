// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaSeerrSource.swift
//  Remedia
//
//  Where the page of a title the library does not have gets its words: the user's Seerr.
//  The app's pages ask a "metadata source" about a title no server has, and the TMDB source
//  asks a server that is off in Remedia. This one stands in its place.
//

import Foundation

@MainActor
final class RemediaSeerrSource: MetadataSource {
    static let shared = RemediaSeerrSource()
    /// What Seerr says of a title is kept this long.
    static let lifetime: TimeInterval = 600
    /// A request made from the app went through. The object is the title's `MediaItemRef`: its
    /// posters on screen turn their plus into the clock.
    static let askedNotification = Notification.Name("remediaSeerrAsked")

    /// A title's details, and how its pictures come.
    nonisolated struct Told: Sendable {
        var details: RemediaSeerrDetails
        let pictures: RemediaSeerrPictures.Way?

        func picture(_ path: String, _ size: String) -> URL? { pictures?.url(path, size: size) }

        /// Whether this Seerr takes a request for some of a series' seasons: its admin's setting,
        /// which its server does not hold a request to (measured on 3.5.2), so the app does.
        var choosesSeasons: Bool { pictures?.partial ?? true }
    }

    private let client: () -> RemediaSeerrClient?
    private let now: () -> Date
    /// By the title's item id.
    private var kept: [String: (told: Told, at: Date)] = [:]
    private var asking: [String: Task<Told, Error>] = [:]
    /// The titles asked for from the app on this connection, by item id, and when. A row is made
    /// of Seerr's lists, which are minutes old: a poster drawn from one still knows.
    private var asked: [String: Date] = [:]
    private var hearing: NSObjectProtocol?

    init(client: (() -> RemediaSeerrClient?)? = nil, now: @escaping () -> Date = Date.init) {
        self.client = client ?? { RemediaSeerr.client }
        self.now = now
        // Another connection's answers are not this one's.
        hearing = NotificationCenter.default.addObserver(forName: RemediaSeerr.changedNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.kept = [:]
                self?.asking = [:]
                self?.asked = [:]
            }
        }
    }

    /// Registers the source under the TMDB source's id.
    static func install() {
        MetadataSourceRegistry.shared.register(shared, id: TMDBMediaMapper.providerID)
    }

    /// What Seerr says of a title. Whoever asks while an answer is on its way waits for that one.
    func told(of ref: MediaItemRef) async throws -> Told {
        let key = ref.itemID
        if let kept = kept[key], now().timeIntervalSince(kept.at) < Self.lifetime { return kept.told }
        if let asking = asking[key] { return try await asking.value }
        guard let client = client(), let title = TMDBMediaMapper.decodeItemID(key) else { throw RemediaSeerrError.signedOut }
        let began = now()
        let path = "\(title.type == .movie ? "movie" : "tv")/\(title.tmdbId)", isSeries = title.type != .movie
        let task = Task { () async throws -> Told in
            async let pictures = RemediaSeerrPictures.way(of: client)
            let details: RemediaSeerrDetails = try await client.get(path)
            // A user with limits has no page for a title over them, whatever led there: as the
            // server answers for one of its own. Judged in here, so whoever waits for this answer
            // is told the same.
            guard RemediaSeerrLimits.shared.judged(details, of: key, isSeries: isSeries) else { throw MediaProviderError.notFound }
            return Told(details: details, pictures: await pictures)
        }
        asking[key] = task
        defer { if asking[key] == task { asking[key] = nil } }
        let told = try await task.value
        // An answer nobody is waiting on any more was asked of a connection that is gone.
        if asking[key] == task { kept[key] = (told, now()) }
        // Seerr's word of the title, asked for after the app's own request, is the newer one: a
        // request Seerr has declined since is one no more, and its posters go back to the plus.
        if !told.details.isRequested, let at = asked[key], at < began { asked[key] = nil }
        return told
    }

    /// The page's own request went through. What is kept of the title says so, so the page
    /// opened again reads Requested without asking Seerr, and its posters say so too.
    ///
    /// `seasons`: the seasons of a series that were asked for, or nil for all that could be.
    func requested(_ ref: MediaItemRef, seasons: [Int]? = nil) {
        asked[ref.itemID] = now()
        NotificationCenter.default.post(name: Self.askedNotification, object: ref)
        kept[ref.itemID]?.told.details.asked(seasons)
    }

    /// Whether the title was asked for from the app, on this connection, and Seerr has not said
    /// since that it is not.
    func wasAsked(_ ref: MediaItemRef) -> Bool { asked[ref.itemID] != nil }

    // MARK: - The page

    func itemDetail(_ ref: MediaItemRef) async throws -> MediaItemDetail {
        let told = try await told(of: ref)
        return told.details.detail(of: ref, isFilm: TMDBMediaMapper.decodeItemID(ref.itemID)?.type == .movie, picture: told.picture)
    }

    /// The rows under such a title: its cast, and a film's directors. No detail goes with them,
    /// so the page has no About row and no Information: both would say what is above them.
    static func rows(under item: MediaItem) async -> BelowFoldContent {
        var content = BelowFoldContent()
        guard item.isMetadataOnly, let told = try? await shared.told(of: item.ref) else { return content }
        content.cast = RemediaSeerrDetails.people(told.details.cast, picture: told.picture)
        content.directors = RemediaSeerrDetails.people(told.details.directors, picture: told.picture)
        return content
    }

    // A Discover page and a search of TMDB ask these. Remedia shows neither.
    func curatedSection(_ section: CuratedSection) async throws -> [MediaItem] { [] }
    func search(_ query: String) async throws -> [MediaItem] { [] }
    func recommendations(for ref: MediaItemRef) async throws -> [MediaItem] { [] }
}
