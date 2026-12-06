// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import Combine
import Foundation
import UIKit

/// The Guide's rules, as the Apple TV's Guide keeps them: what the box over the channel column
/// says, which row is lit, which state the page is in, and the one note of a guide link that failed.
enum VisionLiveGuide {
    /// How long a box of the ruler lasts.
    static let slot: TimeInterval = 30 * 60

    /// What the box over the channel column says while `time` is at the grid's left edge, where the
    /// column ends: "Today" while that is in the day `now` is in, and otherwise its weekday. It goes
    /// by the grid's own clock, so past midnight the evening at the left edge says its weekday.
    static func dayBox(atLeftEdge time: Date, now: Date, calendar: Calendar = .current, locale: Locale = .current) -> String {
        calendar.isDate(time, inSameDayAs: now) ? String(localized: "Today") : weekday(of: time, calendar: calendar, locale: locale)
    }

    /// What the half hour that starts at `start` says beside its time: its weekday when it is a day's
    /// first, by the calendar (a day is 23 or 25 hours when the clocks change), and nothing otherwise.
    static func weekday(ofSlotAt start: Date, calendar: Calendar = .current, locale: Locale = .current) -> String? {
        calendar.isDate(start, inSameDayAs: start.addingTimeInterval(-slot)) ? nil : weekday(of: start, calendar: calendar, locale: locale)
    }

    private static func weekday(of time: Date, calendar: Calendar, locale: Locale) -> String {
        time.formatted(Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone).weekday(.abbreviated))
    }

    /// The row of the channel that is playing, which the Guide lights and marks; nil when nothing
    /// plays or the lineup on screen leaves it out.
    static func playingRow(in channels: [UnifiedChannel], playing: UnifiedChannel?) -> Int? {
        guard let playing else { return nil }
        return channels.firstIndex { $0.id == playing.id }
    }

    /// How much of a programme's card at `x`, `width` wide, lies past the window's right edge: the part
    /// cut off square, with the notch, until it is scrolled into view.
    static func rightCut(x: CGFloat, width: CGFloat, windowRight: CGFloat) -> CGFloat {
        RemediaGuideNotch.cut(frame: CGRect(x: x, y: 0, width: width, height: 1), windowRight: windowRight)
    }

    enum State: Equatable {
        case noSource, loading, failed, noChannels, guide
    }

    /// A source that answered before keeps its channels when a later load fails (the store's rule),
    /// so the card is for a first load that failed. A load that is out shows its spinner.
    static func state(hasSources: Bool, channels: Int, isLoading: Bool, error: String?) -> State {
        guard hasSources else { return .noSource }
        if channels > 0 { return .guide }
        if isLoading { return .loading }
        return error == nil ? .noChannels : .failed
    }

    struct Note: Equatable {
        let lead: String
        let why: String
    }

    /// The store lists only a guide link that failed; a source with no guide link is named nowhere.
    /// One source: its name and the reason. Two or more: their names, with the reason when they share one.
    static func note(of issues: [LiveTVDataStore.EPGFetchIssue]) -> Note? {
        guard let first = issues.first else { return nil }
        guard issues.count > 1 else {
            return Note(lead: String(localized: "Guide data unavailable"), why: String(localized: "\(first.sourceName): \(first.reason)"))
        }
        let names = ListFormatter.localizedString(
            byJoining: issues.map(\.sourceName).sorted { $0.localizedStandardCompare($1) == .orderedAscending })
        let oneReason = issues.allSatisfy { $0.reason == first.reason }
        return Note(lead: String(localized: "Guide data unavailable (\(issues.count) sources)"),
                    why: oneReason ? String(localized: "\(names): \(first.reason)") : names)
    }
}

extension VisionSidebarItem {
    /// The sidebar lists Live TV while a source is in use: one of the user's own, or a signed-in
    /// server's own Live TV, as the Apple TV's sidebar does.
    static func showsLiveTV(sources: [LiveTVDataStore.LiveTVSourceInfo]) -> Bool { !sources.isEmpty }
}

// MARK: - Multiview

/// Up to four channels at once, in a window of their own. Each tile is its own player bound to its
/// own engine view; every tile is muted but the one that is heard. The only place more than one
/// player runs.
@MainActor
final class VisionMultiview: ObservableObject {
    static let limit = 4

    @MainActor
    final class Tile: ObservableObject, Identifiable {
        let channel: UnifiedChannel
        let player = AetherPlayer()
        let surface = AetherPlayer.makeRenderSurface()
        @Published private(set) var notice: String?
        private let tuner = VisionLiveTuner()
        private var loadTask: Task<Void, Never>?
        var id: String { channel.id }

        init(channel: UnifiedChannel, muted: Bool) {
            self.channel = channel
            player.setMuted(muted)
            player.bind(surface: surface)
        }

        /// Tunes the channel; the tile's view starts it once it is on screen.
        func begin() {
            guard loadTask == nil else { return }
            loadTask = Task { await load() }
        }

        func retry() {
            loadTask?.cancel()
            loadTask = Task { await load() }
        }

        private func load() async {
            notice = nil
            guard let stream = await tuner.tune(channel) else {
                if !Task.isCancelled { notice = tuner.notice }
                return
            }
            do {
                try await player.loadLive(url: stream.url, headers: stream.headers)
                // A load builds a new pipeline: the tile's mute is set on it again.
                player.setMuted(player.isMuted)
            } catch {
                guard !Task.isCancelled, !isCancellationError(error) else { return }
                await tuner.loadFailed(stream, channel: channel)
                if !Task.isCancelled { notice = tuner.notice }
            }
        }

        func end() {
            loadTask?.cancel()
            tuner.stop()
            player.unbind(surface: surface)
            player.stop()
        }
    }

    @Published private(set) var tiles: [Tile] = []
    @Published private(set) var heardID: String?
    private var counted = false

    /// Confirm Exit Multiview, on unless switched off, on the Apple TV's key.
    static let confirmExitKey = "confirmExitMultiview"

    /// Exit asks first, so one press can't end every stream: with two channels or more, while
    /// Confirm Exit Multiview is on.
    var asksBeforeExit: Bool {
        tiles.count > 1 && (UserDefaults.standard.object(forKey: Self.confirmExitKey) as? Bool ?? true)
    }

    /// Adds a channel; false when the grid is full or already has it. The first tile is heard.
    @discardableResult
    func add(_ channel: UnifiedChannel) -> Bool {
        guard tiles.count < Self.limit, !tiles.contains(where: { $0.id == channel.id }) else { return false }
        tiles.append(Tile(channel: channel, muted: heardID != nil))
        if heardID == nil { heardID = channel.id }
        if !counted {
            counted = true
            LiveTVDataStore.shared.remediaLiveScreen(true)
        }
        return true
    }

    /// Makes `id` the one tile that is heard.
    func hear(_ id: String) {
        guard tiles.contains(where: { $0.id == id }) else { return }
        heardID = id
        for tile in tiles { tile.player.setMuted(tile.id != id) }
    }

    func remove(_ id: String) {
        guard let index = tiles.firstIndex(where: { $0.id == id }) else { return }
        tiles.remove(at: index).end()
        if tiles.isEmpty {
            closeAll()
        } else if heardID == id, let first = tiles.first {
            hear(first.id)
        }
    }

    func closeAll() {
        tiles.forEach { $0.end() }
        tiles = []
        heardID = nil
        if counted {
            counted = false
            LiveTVDataStore.shared.remediaLiveScreen(false)
        }
    }
}

/// The channels the Guide lists, and the next or previous one in that order: the player's
/// Channel Up and Down follow the lineup on screen, wrapping at the ends.
enum VisionLiveLineup {
    static let filterKey = "visionLiveTVGuideFilter"
    static let favoritesFilter = "Favorites"

    /// The filtered lineup. A filter whose channels vanished falls back to all.
    static func channels(all: [UnifiedChannel], favorites: [UnifiedChannel], filter: String) -> [UnifiedChannel] {
        if filter == favoritesFilter { return favorites.isEmpty ? all : favorites }
        guard !filter.isEmpty else { return all }
        let matching = all.filter { $0.groupTitle?.trimmingCharacters(in: .whitespacesAndNewlines) == filter }
        return matching.isEmpty ? all : matching
    }

    /// The channel `offset` places along `lineup`, wrapping. Nil when it has no other, or `channel` is not in it.
    static func neighbour(of channel: UnifiedChannel, offset: Int, in lineup: [UnifiedChannel]) -> UnifiedChannel? {
        guard lineup.count > 1, let index = lineup.firstIndex(where: { $0.id == channel.id }) else { return nil }
        return lineup[((index + offset) % lineup.count + lineup.count) % lineup.count]
    }
}
