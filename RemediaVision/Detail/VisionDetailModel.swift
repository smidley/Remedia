// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import Combine
import SwiftUI

/// A title's page: its details, a show's seasons and episodes, what is related, a film's cuts and
/// what Seerr can still be asked for.
@MainActor
final class VisionDetailModel: ObservableObject {
    let item: MediaItem
    private let providerFor: (MediaItemRef) throws -> any MediaProvider

    @Published private(set) var detail: MediaItemDetail?
    @Published private(set) var seasons: [MediaItem] = []
    @Published var seasonKey: MediaItemRef?
    @Published private(set) var episodes: [MediaItem] = []
    @Published private(set) var episodesSeasonKey: MediaItemRef?
    @Published private(set) var seasonExtras: [MediaItemDetail.Extra] = []
    @Published private(set) var related: [MediaItem] = []
    @Published private(set) var reasons: [MediaItemRef: RemediaRelatedReason] = [:]
    @Published var cuts: RemediaCuts?
    /// Seerr's word of a show the library has in part, for Request More Seasons….
    @Published private(set) var more: VisionRequestModel?
    @Published private(set) var error: String?
    private(set) var loadedRevision: Int?

    init(item: MediaItem, providerFor: @escaping (MediaItemRef) throws -> any MediaProvider) {
        self.item = item
        self.providerFor = providerFor
    }

    var shown: MediaItem { detail?.item ?? item }
    var isSeries: Bool { shown.kind == .show || shown.kind == .season }
    var currentSeason: MediaItem? { seasons.first { $0.ref == seasonKey } }

    /// The page's title with the chosen cut's own running time and resume point.
    var playItem: MediaItem {
        guard let cuts else { return shown }
        return shown.remedia(as: cuts.chosen, keepingPoints: cuts.keepsPoints)
    }

    /// Movies and episodes play themselves; a show plays On Deck, then the next episode of the loaded season.
    var playTarget: MediaItem? {
        if shown.isPlayable { return playItem }
        if shown.kind == .show, let next = detail?.nextEpisode { return next }
        guard episodesSeasonKey != nil else { return nil }
        return MediaItem.nextUp(in: episodes)
    }

    var nextEpisodeID: MediaItemRef? {
        if let next = detail?.nextEpisode, episodes.contains(where: { $0.id == next.id }) { return next.id }
        return VisionDetailRules.nextEpisode(in: episodes)
    }

    /// The Related row's tiles and where its divider stands.
    var dividerPlace: Int? { RemediaTitleCollections.dividerPlace(in: related) }

    func load(revision: Int) async {
        do {
            if item.isMetadataOnly {
                detail = try await RemediaSeerrSource.shared.itemDetail(item.ref)
                error = nil
                loadedRevision = revision
                return
            }
            let provider = try providerFor(item.ref)
            let loaded = try await provider.fullDetail(for: item.ref)
            detail = loaded
            error = nil
            switch loaded.item.kind {
            case .show:
                seasons = try await provider.children(of: loaded.item.ref).filter { $0.kind == .season }.sortedByNumber()
                let keep = seasons.contains { $0.ref == seasonKey }
                await selectSeason(keep ? seasonKey : initialSeasonKey(show: loaded))
            case .season:
                seasons = [loaded.item]
                await selectSeason(loaded.item.ref)
            default:
                break
            }
            loadedRevision = revision
            cuts = await RemediaCuts.load(loaded, from: provider).map { fresh in
                var fresh = fresh
                if let chosen = cuts?.chosen.id { fresh.choose(chosen) }
                return fresh
            }
            if related.isEmpty, loaded.item.kind == .movie || loaded.item.kind == .show {
                if let content = try? await RemediaTitleCollections.related(of: loaded.item, from: provider) {
                    related = content.items
                    reasons = RemediaRelatedReason.reasons(in: content, relativeTo: loaded)
                }
            }
            await learnMore(show: loaded.item)
        } catch let error where isCancellationError(error) {
            return
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func learnMore(show: MediaItem) async {
        guard show.kind == .show, RemediaSeerr.client != nil, let seerrs = VisionSeerrOffer.seerrItem(for: show) else { return }
        let request = VisionRequestModel(item: seerrs)
        await request.learn()
        more = request
    }

    /// Selecting a new season loads it through `.task(id: seasonKey)`; the same season reloads here so watch state repaints.
    private func selectSeason(_ key: MediaItemRef?) async {
        if key == seasonKey { await loadEpisodes(force: true) } else { seasonKey = key }
    }

    private func initialSeasonKey(show: MediaItemDetail) -> MediaItemRef? {
        if let key = show.nextEpisode?.parentRef, seasons.contains(where: { $0.ref == key }) { return key }
        let real = seasons.filter { ($0.seasonNumber ?? 0) > 0 }
        return (real.first { !$0.countsAsWatched } ?? real.first ?? seasons.first)?.ref
    }

    func loadEpisodes(force: Bool = false) async {
        guard let key = seasonKey, force || episodesSeasonKey != key,
              let season = seasons.first(where: { $0.ref == key }) else { return }
        do {
            let loaded = try await providerFor(season.ref).children(of: season.ref).sortedByNumber()
            guard seasonKey == key else { return }
            episodes = loaded
            episodesSeasonKey = key
        } catch let error where isCancellationError(error) {
        } catch {
            self.error = error.localizedDescription
        }
    }

    func loadSeasonExtras() async {
        seasonExtras = []
        guard shown.kind == .show, let key = seasonKey else { return }
        let loaded = try? await providerFor(key).fullDetail(for: key).extras
        if seasonKey == key { seasonExtras = loaded ?? [] }
    }
}
