// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import Combine
import SwiftUI

enum VisionJourneysModel {
    /// How far along a journey is, 0 to 1: the films watched over its films.
    static func progress(of path: RemediaJourneys.Path) -> Double {
        path.stops.isEmpty ? 0 : Double(path.watched) / Double(path.stops.count)
    }

    /// The journeys the week shows, a journey part way first, as the page lists them.
    static func shown(_ paths: [RemediaJourneys.Path], day: Int?, now: Date = Date()) -> [RemediaJourneys.Path] {
        let keys = RemediaJourneys.shown(paths, week: RemediaJourneys.week(ofDay: day), now: now)
        return paths.filter { keys.contains($0.journey.key) }
    }
}

/// Reads the library's journeys from the one listing of it the genres and moods are made of.
@MainActor
final class VisionJourneysLoader: ObservableObject {
    @Published private(set) var paths: [RemediaJourneys.Path] = []
    @Published private(set) var isLoading = true
    @Published private(set) var error: String?

    func load(libraries all: [MediaLibrary]) async {
        guard let server = VisionHomeExtras.server else {
            isLoading = false
            return
        }
        do {
            let listing = try await RemediaLibraryListing.shared.titles(of: server, in: RemediaNetworkCatalog.libraries(all, of: server))
            paths = await Self.paths(from: listing)
            error = nil
        } catch where isCancellationError(error) {
            return
        } catch {
            if paths.isEmpty { self.error = error.localizedDescription }
        }
        isLoading = false
    }

    @concurrent
    private static func paths(from listing: [RemediaNetworkTitle]) async -> [RemediaJourneys.Path] {
        RemediaJourneys.paths(from: listing)
    }
}
