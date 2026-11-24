//
//  RemediaJudgedList.swift
//  Remedia
//
//  A network's, a studio's All Titles for a user with limits: a large studio's titles are checked
//  and shown too, a batch at a time, and more as the list is scrolled through.
//
//  The list is every title, sorted, Seerr's among the library's. Each of Seerr's has to be judged
//  against the user's limits (one request a title) before it is shown, and a network can list
//  thousands. So the list is judged in its own order, a page's worth at a time, only as far as a
//  page asks: a title over the limit is left out, and the titles after it move up.
//
//  The grid places titles by position, so `total` is an upper bound while the list is judged (the
//  titles shown so far and every one not judged yet), and comes down as it is: the grid takes a
//  smaller total from a later page. A page far down the list judges everything before it first.
//

import Foundation

@MainActor
final class RemediaJudgedList {
    /// The whole list, in the page's order.
    private let source: [MediaItem]
    /// Judges a run of the list's titles; whether one may be shown is `shows` afterwards.
    private let judge: @MainActor ([MediaItem]) async -> Void
    private let shows: @MainActor (MediaItem) -> Bool
    /// The titles judged so far that may be shown, in order.
    private var shown: [MediaItem] = []
    /// How far into `source` is judged.
    private var next = 0
    /// The run being judged: whoever asks meanwhile waits for it.
    private var judging: Task<Void, Never>?

    init(_ source: [MediaItem], judge: @escaping @MainActor ([MediaItem]) async -> Void,
         shows: @escaping @MainActor (MediaItem) -> Bool) {
        self.source = source
        self.judge = judge
        self.shows = shows
    }

    /// The page at `page.offset` of the titles that may be shown, judged as far as it needs.
    func page(_ page: Page) async -> PagedResult<MediaItem> {
        let wanted = page.offset + page.limit
        while shown.count < wanted, next < source.count {
            if let judging {
                await judging.value
                continue
            }
            let end = min(next + max(page.limit, 1), source.count)
            let run = Array(source[next..<end])
            let task = Task { @MainActor in
                await self.judge(run)
                self.shown += run.filter(self.shows)
                self.next = end
                self.judging = nil
            }
            judging = task
            await task.value
        }
        let items = Array(shown.dropFirst(page.offset).prefix(page.limit))
        let total = shown.count + (source.count - next)
        let reached = page.offset + items.count
        return PagedResult(items: items, total: total, nextPage: reached < total ? Page(offset: reached, limit: page.limit) : nil)
    }
}
