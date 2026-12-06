// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaCuts.swift
//  Remedia
//
//  A film kept in several named cuts ("Theatrical", "Director's Cut"): which of its versions are
//  cuts, the order they stand in, whose resume point is whose, and what Play starts.
//
//  A Jellyfin server lists a film's files as its versions, each with a name (what follows " - " in
//  the file's name) and its own running time. One version is the film's own item, and every other
//  is an item of its own. Where a resume point is kept changed with Jellyfin 12.0 (measured on
//  12.4.0, 12.0, 10.11.11, 10.11.0 and 10.10.7, with reports as the app sends them). From 12.0 it
//  is kept on the version's own item, so two cuts each keep their own, and Continue Watching lists
//  the version's own item. Before, it is kept on the film's item whichever version played, so it
//  names no cut.
//

import Foundation
import os

nonisolated struct RemediaCuts: Equatable, Sendable {
    /// One version of the film.
    struct Version: Equatable, Sendable {
        let source: MediaSource
        /// What a page calls it: its cut, or the server's own name where that names no cut.
        let name: String
        /// Its own watch state, where the server keeps one for each version.
        let state: MediaUserState?

        var id: String { source.id }
        /// Its own running time; nil where the server says none.
        var runtime: TimeInterval? { source.duration > 0 ? source.duration : nil }
        /// Its own resume point, by the app's one rule, against its own running time.
        var resume: TimeInterval? {
            guard let state, WatchProgressPolicy.hasResumePoint(offsetSeconds: state.viewOffset, runtimeSeconds: runtime)
            else { return nil }
            return state.viewOffset
        }
    }

    /// What Play starts: which version (nil leaves the choice to the player), and from where.
    struct Start: Equatable, Sendable {
        var sourceID: String?
        var fromBeginning: Bool
        var offset: TimeInterval?
    }

    /// Cuts by running time, the shortest first and an unknown time last; a cut's files together, best first.
    let versions: [Version]
    private(set) var chosenID: String
    /// Whether each version's resume point is known as its own. False on a server that keeps one
    /// point for the film: there no cut is given the point.
    let keepsPoints: Bool

    /// The cut the page shows, and Play starts.
    var chosen: Version { versions.first { $0.id == chosenID } ?? versions[0] }

    mutating func choose(_ id: String) {
        if versions.contains(where: { $0.id == id }) { chosenID = id }
    }

    // MARK: - Which versions are cuts

    /// Words that say how good a file is and nothing of which cut it holds.
    // ponytail: a fixed list. A word it lacks (a release group, "Hybrid") reads as a cut's name, and
    // such a film gets the line of cuts where the plain list of versions would do. Add the word.
    private static let qualityWords: Set<String> = [
        "uhd", "fhd", "qhd", "hd", "sd", "hdr", "hdr10", "hdr10+", "hdr10plus", "dv", "dovi", "sdr", "hlg",
        "hevc", "avc", "av1", "vp9", "mpeg2", "vc1", "xvid", "divx",
        "bluray", "blu-ray", "bdrip", "brrip", "bdremux", "remux", "web", "web-dl", "webdl", "webrip", "hdtv",
        "dvd", "dvdrip", "hddvd",
        "atmos", "truehd", "dts", "dts-hd", "dtshd", "dts-x", "dtsx", "dts:x", "ma", "aac", "ac3", "eac3", "e-ac3",
        "dd", "dd+", "ddp", "flac", "opus", "pcm", "lpcm", "stereo", "mono", "surround",
    ]
    private static let dolbyWords: Set<String> = ["vision", "atmos", "digital", "truehd"]

    private static func saysQuality(_ word: String) -> Bool {
        let word = word.lowercased()
        // 1080p, 4K, 5.1, 10bit, h264 and x265 in their spellings.
        return qualityWords.contains(word)
            || word.range(of: #"^(\d{3,4}[pi]|[248]k|\d\.\d|\d{1,2}-?bit|[hx]\.?26[45])$"#, options: .regularExpression) != nil
    }

    /// The cut a version's name says: the name without its words for quality. "Theatrical 1080p" is
    /// "Theatrical"; "2160p" names no cut.
    static func cut(named name: String?) -> String? {
        let words = (name ?? "").split(whereSeparator: \.isWhitespace)
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "()[]{},")) }
        var kept: [String] = []
        var index = 0
        while index < words.count {
            let word = words[index]
            index += 1
            if word.lowercased() == "dolby", index < words.count, dolbyWords.contains(words[index].lowercased()) {
                index += 1   // "Dolby Vision", "Dolby Atmos"
                continue
            }
            // A mark that stands alone ("Theatrical - 1080p") is no word.
            if !word.contains(where: { $0.isLetter || $0.isNumber }) || saysQuality(word) { continue }
            // "Extended-1080p" keeps "Extended"; "Remux-2160p" keeps nothing.
            let parts = word.split(whereSeparator: { "-_".contains($0) }).map(String.init)
            let left = parts.filter { !saysQuality($0) }
            if left.count == parts.count { kept.append(word) } else if !left.isEmpty { kept.append(left.joined(separator: "-")) }
        }
        return kept.isEmpty ? nil : kept.joined(separator: " ")
    }

    /// A film has named cuts when two of its versions differ in the cut their names say, in any
    /// capitals. Files that differ only in quality are one cut, and so is a film in one version.
    static func areNamed(_ sources: [MediaSource]) -> Bool {
        Set(sources.map { cut(named: $0.versionName)?.lowercased() ?? "" }).count >= 2
    }

    /// The cuts of a film whose versions are `sources`, best first; nil for a film with no named
    /// cuts. `states` is each version's own watch state by its id, or nil where the server keeps
    /// one point for the film. The page starts on the cut that was left part way last, and
    /// otherwise on the best file, which is what Play starts where nothing is chosen.
    /// `own` is the version that is the film's own item. A server stamps that item with the day any
    /// of the film's versions was played (measured on 12.4.0), so where it and another version
    /// carry one date, the other is the one that was played last.
    init?(ranked sources: [MediaSource], states: [String: MediaUserState]?, own: String? = nil) {
        guard Self.areNamed(sources) else { return nil }
        keepsPoints = states != nil
        var cuts: [(key: String, versions: [Version])] = []
        for source in sources {
            let cut = Self.cut(named: source.versionName)
            let version = Version(source: source, name: cut ?? source.versionName ?? "", state: states?[source.id])
            let key = cut?.lowercased() ?? ""
            if let index = cuts.firstIndex(where: { $0.key == key }) {
                cuts[index].versions.append(version)
            } else {
                cuts.append((key, [version]))
            }
        }
        versions = cuts.enumerated().sorted { one, other in
            let (first, second) = (one.element.versions[0].runtime ?? .infinity, other.element.versions[0].runtime ?? .infinity)
            return first != second ? first < second : one.offset < other.offset
        }.flatMap(\.element.versions)
        func viewed(_ version: Version) -> Date { version.state?.lastViewedAt ?? .distantPast }
        let begun = versions.filter { $0.resume != nil }.max { one, other in
            abs(viewed(one).timeIntervalSince(viewed(other))) < 1 ? one.id == own && other.id != own : viewed(one) < viewed(other)
        }
        chosenID = begun?.id ?? sources[0].id
    }

    // MARK: - Asked of the server

    /// Whether a server of this version keeps a resume point for each version of a film: Jellyfin
    /// 12.0 and newer. A version that cannot be read is not trusted with it.
    static func keepsPointsByVersion(_ version: String?) -> Bool {
        guard let parts = version?.split(separator: ".", omittingEmptySubsequences: false).map({ Int($0) }),
              !parts.contains(nil), let major = parts.first ?? nil else { return false }
        return major >= 12
    }

    /// What each server keeps, by its provider's id, once it has said its version.
    fileprivate static let kept = OSAllocatedUnfairLock<[String: Bool]>(initialState: [:])

    /// A film's cuts, with each one's own resume point where the server keeps one; nil for anything
    /// but a film in named cuts. Each version but the title's own is asked for by itself: a listing
    /// by several versions' ids answers with the one film. When one of them is not answered, no cut is
    /// given a point: a cut that was begun must not read as one nobody began.
    static func load(_ detail: MediaItemDetail, from provider: any MediaProvider) async -> RemediaCuts? {
        let sources = VersionRanking.ordered(detail.mediaSources)
        guard detail.item.kind == .movie, areNamed(sources) else { return nil }
        guard let jellyfin = provider as? JellyfinProvider, await jellyfin.remediaKeepsPointsByVersion() else {
            return RemediaCuts(ranked: sources, states: nil)
        }
        let own = detail.item.ref.itemID
        let states = await withTaskGroup(of: (String, MediaUserState?).self) { group -> [String: MediaUserState]? in
            for source in sources where source.id != own {
                group.addTask { (source.id, await jellyfin.remediaState(ofVersion: source.id)) }
            }
            var states: [String: MediaUserState]? = [own: detail.item.userState]
            for await (id, state) in group {
                if let state { states?[id] = state } else { states = nil }
            }
            return states
        }
        return RemediaCuts(ranked: sources, states: states, own: own)
    }

    /// What Play starts for `item`. A film in named cuts, on a server that keeps a point for each
    /// version, starts the cut that was asked for from that cut's own point, and with none asked
    /// for, the cut that was left part way. Anything else is left as it was asked: `asked`, from
    /// the title's own point. Asks the server only about a film that has, or may have, several versions.
    static func start(of item: MediaItem, asked: String?, fromBeginning: Bool,
                      provider: any MediaProvider) async -> Start {
        let asIs = Start(sourceID: asked, fromBeginning: fromBeginning, offset: nil)
        guard item.kind == .movie, asked != nil || (item.versionCount ?? 0) >= 2,
              let jellyfin = provider as? JellyfinProvider, await jellyfin.remediaKeepsPointsByVersion(),
              let detail = try? await jellyfin.fullDetail(for: item.ref),
              let cuts = await load(detail, from: jellyfin), cuts.keepsPoints else { return asIs }
        let version: Version
        if let asked {
            guard let named = cuts.versions.first(where: { $0.id == asked }) else { return asIs }
            version = named
        } else {
            // With no cut left part way the player picks the file, as it does for any film.
            guard cuts.chosen.resume != nil else { return asIs }
            version = cuts.chosen
        }
        return start(of: version, fromBeginning: fromBeginning)
    }

    /// What Play starts for a cut that is known: that version, from its own point. By the rule the
    /// page says Resume by, a point too small or too late to resume starts the cut over.
    static func start(of version: Version, fromBeginning: Bool) -> Start {
        guard !fromBeginning, let point = version.resume else { return Start(sourceID: version.id, fromBeginning: true, offset: nil) }
        return Start(sourceID: version.id, fromBeginning: false, offset: point)
    }
}

extension JellyfinProvider {
    /// Whether this server keeps a resume point for each version of a film. Asked once of a server
    /// while the app runs; a server that does not answer is asked again the next time.
    func remediaKeepsPointsByVersion() async -> Bool {
        let id = id
        if let kept = RemediaCuts.kept.withLock({ $0[id] }) { return kept }
        guard let info: JFPublicSystemInfo = try? await client.get("System/Info/Public") else { return false }
        let keeps = RemediaCuts.keepsPointsByVersion(info.version)
        RemediaCuts.kept.withLock { $0[id] = keeps }
        return keeps
    }

    /// A version's own watch state, from its own item; nil when the server does not answer.
    func remediaState(ofVersion id: String) async -> MediaUserState? {
        guard let item: JFItem = try? await client.get("Items/\(id)") else { return nil }
        return JellyfinMediaMapper.userState(item)
    }
}

nonisolated extension MediaItem {
    /// This film as one of its cuts: with the cut's own running time, and its own watch state where
    /// that is known. What a page's Play button reads, so it says Resume for the cut it starts.
    func remedia(as version: RemediaCuts.Version, keepingPoints: Bool) -> MediaItem {
        var copy = MediaItem(
            ref: ref, kind: kind, title: title, sortTitle: sortTitle, overview: overview, year: year,
            releaseDate: releaseDate, contentRating: contentRating, runtime: version.runtime ?? runtime, isMusic: isMusic,
            parentRef: parentRef, grandparentRef: grandparentRef, seriesTitle: seriesTitle,
            episodeNumber: episodeNumber, seasonNumber: seasonNumber, childProgress: childProgress,
            userState: keepingPoints ? MediaUserState(isPlayed: version.state?.isPlayed ?? userState.isPlayed,
                                                      viewOffset: version.state?.viewOffset ?? 0,
                                                      isFavorite: userState.isFavorite,
                                                      lastViewedAt: version.state?.lastViewedAt) : userState,
            artwork: artwork, parentArtwork: parentArtwork, grandparentArtwork: grandparentArtwork,
            versionCount: versionCount, editionTitle: editionTitle, identity: identity, genres: genres,
            externalIDs: externalIDs, libraryID: libraryID, collectionSize: collectionSize)
        copy.isRequested = isRequested
        copy.addedAt = addedAt
        return copy
    }
}
