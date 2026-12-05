// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import Combine
import SwiftUI

/// The related map's state: a trail of titles, the last one in the middle, and the (up to six)
/// titles round it with the reason each is there.
@MainActor
final class VisionRelatedMapModel: ObservableObject {
    typealias Load = @MainActor (MediaItem) async throws -> [RemediaRelatedMap.Neighbour]

    enum State: Equatable { case loading, loaded, failed }

    @Published private(set) var trail: [MediaItem]
    @Published private(set) var neighbours: [RemediaRelatedMap.Neighbour] = []
    @Published private(set) var state = State.loading
    private let load: Load
    /// A title that was the middle is not asked for again within a visit.
    private var kept: [MediaItemRef: [RemediaRelatedMap.Neighbour]] = [:]

    init(start: MediaItem, load: @escaping Load) {
        trail = [start]
        self.load = load
    }

    var middle: MediaItem { trail[trail.count - 1] }

    func refresh() async {
        let title = middle
        if let held = kept[title.ref] {
            neighbours = held
            state = .loaded
            return
        }
        state = .loading
        do {
            let found = try await load(title)
            guard middle.ref == title.ref else { return }
            kept[title.ref] = found
            neighbours = found
            state = .loaded
        } catch {
            guard middle.ref == title.ref else { return }
            neighbours = []
            state = .failed
        }
    }

    /// A related title becomes the middle, with its own related titles round it.
    func choose(_ neighbour: RemediaRelatedMap.Neighbour) async {
        trail.append(neighbour.item)
        await refresh()
    }

    /// Back one title; false from the first, where the map closes.
    func back() async -> Bool {
        guard trail.count > 1 else { return false }
        trail.removeLast()
        await refresh()
        return true
    }
}

struct VisionRelatedMapView: View {
    @StateObject private var model: VisionRelatedMapModel
    @EnvironmentObject private var browse: BrowseStore
    @Environment(\.visionOpen) private var open
    @Environment(\.visionSelect) private var select
    @Environment(\.dismiss) private var dismiss

    init(item: MediaItem) {
        _model = StateObject(wrappedValue: VisionRelatedMapModel(start: item) { title in
            guard let provider = MediaProviderRegistry.shared.provider(for: title.ref.providerID) else { throw MediaProviderError.notFound }
            return try await RemediaRelatedMap.load(around: title, from: provider).neighbours
        })
    }

    var body: some View {
        VStack(spacing: 24) {
            switch model.state {
            case .loading: ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            case .failed:
                ContentUnavailableView("Couldn't load related titles.", systemImage: "exclamationmark.triangle")
            case .loaded where model.neighbours.isEmpty:
                middle
                Text("Nothing related yet.").foregroundStyle(.secondary)
            case .loaded:
                HStack(alignment: .center, spacing: 32) {
                    column(Array(model.neighbours.enumerated().filter { $0.offset % 2 == 0 }.map(\.element)))
                    middle
                    column(Array(model.neighbours.enumerated().filter { $0.offset % 2 == 1 }.map(\.element)))
                }
            }
            HStack(spacing: 16) {
                if model.trail.count > 1 {
                    Button { Task { if !(await model.back()) { dismiss() } } } label: { Label("Back", systemImage: "chevron.backward") }
                }
                Button { select(.home) } label: { Label("Home", systemImage: "house") }
            }
            .buttonStyle(.bordered)
        }
        .padding(VisionMetrics.pageMargin)
        .navigationTitle(model.middle.title)
        .task { await model.refresh() }
    }

    private var middle: some View {
        VStack(spacing: 10) {
            Button { open(.detail(model.middle)) } label: {
                VisionPosterCard(item: model.middle, width: 240, showsCaption: false)
            }
            .buttonStyle(.plain)
            .hoverEffect()
            Text(model.middle.displayTitle).font(.headline).lineLimit(2).multilineTextAlignment(.center)
            Text(RemediaRelatedMap.facts(of: model.middle)).font(.caption).foregroundStyle(.secondary)
            Text("Explore").font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
        }
        .frame(width: 260)
    }

    private func column(_ items: [RemediaRelatedMap.Neighbour]) -> some View {
        VStack(spacing: 20) {
            ForEach(items, id: \.item.ref) { neighbour in
                Button { Task { await model.choose(neighbour) } } label: {
                    HStack(spacing: 12) {
                        VisionPosterCard(item: neighbour.item, width: 90, showsCaption: false)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(neighbour.item.displayTitle).font(.callout.weight(.semibold)).lineLimit(2)
                            Text(neighbour.why.word).font(.caption.weight(.semibold)).foregroundStyle(.tint)
                            Text(neighbour.why.sentence).font(.caption2).foregroundStyle(.secondary).lineLimit(2)
                        }
                        .frame(width: 180, alignment: .leading)
                    }
                }
                .buttonStyle(.plain)
                .hoverEffect()
            }
        }
    }
}
