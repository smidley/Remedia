// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaLibraryListing.swift
//
//  What the genres, the moods, the journeys and the Time Machine's anniversary are worked out
//  from: one listing of each film and TV library the sidebar shows, kept ten minutes.
//

import Foundation

/// Every film and series of the libraries the sidebar shows, each once, as a library page
/// lists them. Kept ten minutes, and dropped when a watch mark changes, as a network's titles
/// are: a page opened after he has watched something asks again and shows the marks as they are.
@MainActor
final class RemediaLibraryListing {
    static let shared = RemediaLibraryListing()
    static let lifetime: TimeInterval = 600

    /// One listing, shared by those who ask at once, and dropped on a watch-state change.
    private let kept = RemediaNetworkTitles()
    private var listed: (key: String, at: Date)?
    private let now: () -> Date
    /// Where the log's line of a listing goes. The app's log unless a test passes another.
    var note: @Sendable (String) -> Void = { DiagLog.notice(.home, $0) }

    init(now: @escaping () -> Date = Date.init) {
        self.now = now
    }

    /// A switch of profile: the listing was the user's before, and so is one still on its way.
    func forget() {
        kept.forgetAll()
        listed = nil
    }

    /// Each title once. Off the main actor: a listing is the whole library, thousands of titles.
    @concurrent
    static func once(_ titles: [RemediaNetworkTitle]) async -> [RemediaNetworkTitle] {
        RemediaNetworks.unique(titles)
    }

    /// The titles of `libraries`. `fresh` asks the server even when a listing is in hand.
    func titles(of server: JellyfinProvider, in libraries: [MediaLibrary], fresh: Bool = false) async throws -> [RemediaNetworkTitle] {
        // Kept for the user it was asked for as: two users of one server have one provider id,
        // and a listing holds one user's watch marks and only what that user may see.
        let key = ([server.id, server.userID] + libraries.map(\.id)).joined(separator: "|")
        let old = fresh || listed.map { $0.key != key || now().timeIntervalSince($0.at) >= Self.lifetime } ?? true
        let note = note, asked = libraries.count == 1 ? "1 library" : "\(libraries.count) libraries"
        let titles = try await kept.answer(of: key, fresh: old) {
            // What a listing costs on an Apple TV is not known, so the log is told: a count and a
            // time, and no title.
            let began = Date()
            func took() -> String { String(format: "%.1f s", Date().timeIntervalSince(began)) }
            do {
                let titles = await Self.once(try await RemediaNetworkCatalog.listing(in: libraries, of: server))
                note("Library listing: \(titles.count) titles of \(asked) in \(took())")
                return .init(titles: titles)
            } catch {
                note("Library listing: not read after \(took())")
                throw error
            }
        }.titles
        if old { listed = (key, now()) }
        return titles
    }
}
