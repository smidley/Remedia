// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaNetworkTitles.swift
//
//  What a network's page, Discover, a genre's, a mood's, a holiday's page and the library
//  listing are drawn from, kept while the page is open: one answer at a time, shared by whoever
//  asks while it is on its way, and dropped on a watch-state change or a switch of profile.
//

import Foundation

/// What a network's page is drawn from, kept while the page is open.
@MainActor
final class RemediaNetworkTitles {
    static let shared = RemediaNetworkTitles()

    /// The network's titles, and the rows made of them.
    nonisolated struct Answer: Sendable {
        var titles: [RemediaNetworkTitle]
        var rows: [RemediaNetworkPage.Row] = []
        /// The titles of the page's list, made once for this answer: whoever asks while they are
        /// made waits for the same ones. nil: `titles`.
        var list: Task<[RemediaNetworkTitle], Never>?
    }

    // ponytail: one answer, the last network's. One network's page is open at a time; keep
    // more if two ever are.
    private var kept: (key: String, answer: Answer)?
    /// The page's top picture, from the titles its rows were last made of. Kept apart from the
    /// titles: a watch-state change drops those, and the picture stays until the rows are made again.
    private var top: (key: String, items: [MediaItem])?
    private var asking: [String: Task<Answer, Error>] = [:]
    /// The last order a list was asked for in. A page of the list is a slice of it, so a list is
    /// sorted once for a sort, and not once for each sixty titles the page asks for.
    // ponytail: one order, the last sort's. Going back to a sort sorts again (off the main actor);
    // keep an order for each sort if that shows on a long list.
    var order: (list: Task<[RemediaNetworkTitle], Never>, sort: SortOption, items: Task<[MediaItem], Never>)?
    private var hearing: NSObjectProtocol?
    /// How many times the profile was switched. Rows asked for before a switch and answered
    /// after it were the user before's: whoever asked compares this, and sets nothing.
    private(set) var switches = 0

    init() {
        // A watch-state change brings a page back for its list and its letters, and only then for
        // its rows. What is kept is from before the change, and so is an answer still on its way:
        // whoever asks first now asks the server, and the others wait on that.
        hearing = NotificationCenter.default.addObserver(forName: .watchStateChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.kept = nil
                self?.asking = [:]
                self?.judgedList = nil   // its titles carry their watch state
            }
        }
    }

    /// A switch of profile: everything kept was the user's before, and so is an answer on its way.
    func forgetAll() {
        switches += 1
        kept = nil
        top = nil
        asking = [:]
        order = nil
        judgedList = nil
    }

    /// A page opened anew starts from nothing: what is kept is from the visit before.
    func forget(_ key: String) {
        if kept?.key == key { kept = nil }
        if top?.key == key { top = nil }
        order = nil
        judgedList = nil
    }

    /// The list being judged, for the order a list was last asked in (`RemediaJudgedList`).
    var judgedList: (items: [MediaItem], rule: RemediaSeerrLimits.Rule?, list: RemediaJudgedList)?

    /// The top picture of the page under `key` is these, as they come: Discover's, which its own
    /// rule has chosen (`RemediaDiscoverPage.topPicture`).
    func show(onTop items: [MediaItem], of key: String) {
        top = (key, items)
    }

    /// nil for a library that stands for no network, which keeps the page's own choice.
    func topPicture(of library: MediaLibrary) -> [MediaItem]? {
        top?.key == library.settingsKey ? top?.items : nil
    }

    /// Whether the page under `key` has drawn its rows since it was opened. Read off the top
    /// picture, which is set each time the rows are made and outlives a watch-state change.
    func hasDrawn(_ key: String) -> Bool { top?.key == key }

    /// The answer under `key`. `fresh` asks again even when an answer is kept. Whoever asks
    /// while an answer is on its way waits for that one, so a page that asks for its rows, its
    /// list and its letters at once sends its requests once, and gets all three together.
    func answer(of key: String, fresh: Bool, fetch: @escaping @Sendable () async throws -> Answer) async throws -> Answer {
        if let asking = asking[key] { return try await asking.value }
        if !fresh, let kept, kept.key == key { return kept.answer }
        let task = Task { try await fetch() }
        asking[key] = task
        defer { if asking[key] == task { asking[key] = nil } }
        let answer = try await task.value
        // An answer nobody is waiting on any more was asked for before a watch-state change.
        if asking[key] == task { kept = (key, answer) }
        return answer
    }
}

extension MediaLibrary {
    /// Key in `LibrarySettingsManager`'s hidden and order lists and its
    /// per-library sort. Carries the provider, so the same library id on two
    /// servers gives two keys (`isProviderKey`).
    var settingsKey: String { "\(providerID)/\(id)" }
}

extension Notification.Name {
    /// Posted when the server's data needs to be refreshed (e.g., after playback ends).
    /// Views showing the server's content should refresh their data when receiving this.
    static let watchStateChanged = Notification.Name("watchStateChanged")
}
