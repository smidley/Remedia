// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaSeerrLimits.swift
//  Remedia
//
//  What of Seerr's the user who is watching may be shown: only content that the user's rating
//  restrictions in Jellyfin allow, also where it is shown through Seerr.
//
//  Seerr knows nothing of a Jellyfin user's limits, and its lists carry no ratings: only a
//  title's own details do. So each title of a list is judged by its details before a user with
//  limits sees it, and every list Seerr sends passes through `shown`, which hands on only what
//  was judged allowed. A list nobody had judged shows such a user nothing, never everything.
//

import Foundation

nonisolated final class RemediaSeerrLimits: @unchecked Sendable {
    static let shared = RemediaSeerrLimits()

    /// What holds for one user. There is none for a user with no limits whom Seerr lets request
    /// films and series alike: every title is then handed on, and nothing is asked.
    struct Rule: Equatable, Sendable {
        let user: String
        let limits: RemediaProfileLimits
        /// The server's rating table. nil: not read yet, and no title that needs a rating passes.
        let table: RemediaRatingTable?
        /// Whether Seerr lets the user ask for films, and for series.
        let films: Bool
        let series: Bool
        /// Whether Seerr's answers reach the app as Seerr sent them: over https, or from a
        /// server at home. Over plain http away from home they could be changed on the way, so
        /// no title Seerr describes passes.
        var trusted = true
    }

    private let lock = NSLock()
    private var held: Rule?
    /// By a title's item id: whether this user may see it. Kept while the rule holds.
    private var verdicts: [String: Bool] = [:]
    private var judging = 0

    var rule: Rule? { lock.withLock { held } }

    /// Whether each of Seerr's titles is judged by its details before this user sees it.
    var judges: Bool { lock.withLock { held?.limits.judgesTitles ?? false } }

    /// Whether titles are being judged now: a list that is late then is not late for Seerr's sake.
    var isJudging: Bool { lock.withLock { judging > 0 } }

    /// Sets the rule, and says whether it changed. A new rule starts with no title judged.
    @discardableResult
    func set(_ rule: Rule?) -> Bool {
        lock.withLock {
            guard held != rule else { return false }
            held = rule
            verdicts = [:]
            return true
        }
    }

    /// What of a list of Seerr's this user may be shown: all of it with no rule. Under one, a
    /// title of a kind Seerr lets the user ask for, and where titles are judged, only one
    /// judged allowed.
    ///
    /// A title Seerr says is on the server (4 partly, 5 whole) passes as it is. It is never
    /// offered for a request: it is drawn as the server's own item when the server lists it for
    /// this user, and is left out when it does not (`RemediaSeerrRows.placed`). The server is
    /// its judge.
    func shown(_ titles: [RemediaSeerrTitle]) -> [RemediaSeerrTitle] {
        lock.withLock {
            guard let rule = held else { return titles }
            return titles.filter { title in
                if Self.isOnTheServer(title) { return true }
                guard title.isFilm ? rule.films : rule.series else { return false }
                return !rule.limits.judgesTitles || verdicts[title.itemID] == true
            }
        }
    }

    /// The titles of a kind Seerr lets the user ask for, and those on the server, judged or
    /// not: a network's whole list, which its page judges a batch at a time where titles are
    /// judged (`RemediaJudgedList`), and hands over as it is where they are not.
    func ofItsKinds(_ titles: [RemediaSeerrTitle]) -> [RemediaSeerrTitle] {
        lock.withLock {
            guard let rule = held else { return titles }
            return titles.filter { Self.isOnTheServer($0) || ($0.isFilm ? rule.films : rule.series) }
        }
    }

    /// The most titles asked about at once: what one address is asked at once (`RemediaSeerrLists.pagesAtOnce`).
    static let askedAtOnce = 6

    /// Has the titles of a list judged, each by what `details` says of it: one request a title,
    /// for the ones not judged yet. A title Seerr cannot describe is not judged, so it is not
    /// shown, and is asked about again with the next list that holds it.
    // ponytail: a list's titles are asked about each time until they are judged, twenty a page. Keep a title's
    // details for its page too (`RemediaSeerrSource` asks again) if the second request ever shows.
    func judge(_ titles: [RemediaSeerrTitle], with details: @escaping @Sendable (RemediaSeerrTitle) async -> RemediaSeerrDetails?) async {
        var seen = Set<String>()
        let (rule, unjudged) = lock.withLock { () -> (Rule?, [RemediaSeerrTitle]) in
            // A user nothing is known of is allowed no title, so Seerr is asked about none.
            guard let rule = held, rule.limits.judgesTitles, !rule.limits.isUnknown else { return (nil, []) }
            return (rule, titles.filter { title in
                !Self.isOnTheServer(title) && (title.isFilm ? rule.films : rule.series) && verdicts[title.itemID] == nil
                    && seen.insert(title.itemID).inserted
            })
        }
        guard let rule, !unjudged.isEmpty else { return }
        lock.withLock { judging += 1 }
        defer { lock.withLock { judging -= 1 } }
        let found = await withTaskGroup(of: (String, Bool?).self) { group -> [String: Bool] in
            var rest = unjudged.makeIterator(), found: [String: Bool] = [:]
            func ask() {
                guard let title = rest.next() else { return }
                group.addTask { (title.itemID, await details(title).map { Self.allows($0, isSeries: !title.isFilm, under: rule) }) }
            }
            for _ in 0..<Self.askedAtOnce { ask() }
            for await (id, allowed) in group {
                found[id] = allowed
                ask()
            }
            return found
        }
        // A rule that changed while Seerr was asked: these verdicts were another user's, or another limit's.
        lock.withLock { if held == rule { verdicts.merge(found) { _, new in new } } }
    }

    /// Whether this user may see the title Seerr described. The answer is kept: a title's own
    /// page judges it as a list does.
    func judged(_ details: RemediaSeerrDetails, of itemID: String, isSeries: Bool) -> Bool {
        lock.withLock {
            guard let rule = held else { return true }
            let allowed = Self.allows(details, isSeries: isSeries, under: rule)
            if rule.limits.judgesTitles { verdicts[itemID] = allowed }
            return allowed && (isSeries ? rule.series : rule.films)
        }
    }

    /// Whether a request for the title may be sent to Seerr: with no rule, any. Under one, a
    /// kind Seerr lets the user ask for, and where titles are judged, one judged allowed.
    func mayRequest(_ itemID: String, isFilm: Bool) -> Bool {
        lock.withLock {
            guard let rule = held else { return true }
            guard isFilm ? rule.films : rule.series else { return false }
            return !rule.limits.judgesTitles || verdicts[itemID] == true
        }
    }

    /// What a list Seerr can filter by certification is asked for.
    func asks(films: Bool) -> RemediaProfileLimits.SeerrAsk {
        lock.withLock { held.map { $0.limits.seerrAsk(films: films, table: $0.table) } ?? .everything }
    }

    private static func isOnTheServer(_ title: RemediaSeerrTitle) -> Bool { title.status == 4 || title.status == 5 }

    /// A title whose keywords Seerr did not send cannot be held to a tag rule, so it is left out.
    private static func allows(_ details: RemediaSeerrDetails, isSeries: Bool, under rule: Rule) -> Bool {
        guard rule.trusted else { return false }
        let limits = rule.limits
        if details.keywords == nil, !limits.blockedTags.isEmpty || !limits.allowedTags.isEmpty { return false }
        return limits.allows(certifications: details.certifications, keywords: details.keywords ?? [], isSeries: isSeries, table: rule.table)
    }
}
