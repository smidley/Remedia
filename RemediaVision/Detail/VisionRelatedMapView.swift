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

/// Where the related titles stand, as on the Apple TV (`RemediaRelatedMapViewController.slots`): in
/// each column, top to bottom, which neighbour stands there and how far down the middle's edge its
/// line ends. The two beside the middle are filled first, so two titles are a pair and not a corner.
enum VisionRelatedMapSlots {
    static func column(left: Bool, count: Int) -> [(index: Int, end: CGFloat)?] {
        let order = left ? [2, 0, 4] : [3, 1, 5]
        return zip(order, [0.22, 0.5, 0.78]).map { index, end in index < count ? (index, end) : nil }
    }
}

/// The line from a related title's poster to the middle, with the word for why it is there, as the
/// Apple TV draws it (`RemediaRelatedMapLink`). The line of the title in focus or under the pointer
/// is lit, and as it is lit a short light runs once along it, from the middle to the poster.
nonisolated struct VisionRelatedMapLink {
    let from: CGPoint
    let to: CGPoint

    /// `tile` and `middle` are the two posters' frames, and `end` how far down the middle's edge the
    /// line ends, as a share of its height.
    init(from tile: CGRect, to middle: CGRect, end: CGFloat) {
        let left = tile.midX < middle.midX
        from = CGPoint(x: left ? tile.maxX : tile.minX, y: tile.midY)
        to = CGPoint(x: left ? middle.minX : middle.maxX, y: middle.minY + middle.height * end)
    }

    private var half: CGFloat { (from.x + to.x) / 2 }

    /// The curve, with a small ring at each end.
    var line: Path {
        var path = Path()
        path.move(to: from)
        path.addCurve(to: to, control1: CGPoint(x: half, y: from.y), control2: CGPoint(x: half, y: to.y))
        for point in [from, to] { path.addEllipse(in: CGRect(x: point.x - 4, y: point.y - 4, width: 8, height: 8)) }
        return path
    }

    /// The same curve the other way round: the light runs from the middle to the poster.
    var traced: Path {
        var path = Path()
        path.move(to: to)
        path.addCurve(to: from, control1: CGPoint(x: half, y: to.y), control2: CGPoint(x: half, y: from.y))
        return path
    }

    /// Where the word stands, and how wide it may be: never wider than the room between the posters.
    var wordCentre: CGPoint { CGPoint(x: half, y: (from.y + to.y) / 2) }
    var wordRoom: CGFloat { max(0, abs(to.x - from.x) - 16) }

    /// How much of the line the light covers at `progress` (0 to 1): a piece a quarter of the line
    /// long, whose head reaches the end as its tail leaves the start (`RemediaMotion.trace`).
    static func trace(at progress: CGFloat) -> (start: CGFloat, end: CGFloat) {
        let piece: CGFloat = 0.25
        let head = progress * (1 + piece)
        return (min(1, max(0, head - piece)), min(1, max(0, head)))
    }
}

/// The light on its way along a line: a shape whose progress animates.
nonisolated private struct VisionTraceShape: Shape {
    let path: Path
    var progress: CGFloat

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let trim = VisionRelatedMapLink.trace(at: progress)
        return path.trimmedPath(from: trim.start, to: trim.end)
    }
}

/// One link drawn: its line, the light, and its word on a pill.
private struct VisionRelatedMapLinkView: View {
    let link: VisionRelatedMapLink
    let word: String
    let lit: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var progress: CGFloat = 0

    var body: some View {
        ZStack {
            link.line.stroke(.white.opacity(lit ? 0.8 : 0.28), lineWidth: 2)
            VisionTraceShape(path: link.traced, progress: progress)
                .stroke(.white, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                .shadow(color: .white.opacity(0.9), radius: 6)
            Text(verbatim: word)
                .font(.callout.weight(.medium))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .foregroundStyle(lit ? Color(red: 0.04, green: 0.05, blue: 0.11) : .white.opacity(0.82))
                .padding(.horizontal, 18)
                .frame(height: 42)
                .background(lit ? Color.white : Color(red: 0.12, green: 0.125, blue: 0.2).opacity(0.92), in: Capsule())
                .overlay(Capsule().stroke(.white.opacity(lit ? 1 : 0.22), lineWidth: 1.5))
                .frame(maxWidth: link.wordRoom)
                .fixedSize(horizontal: false, vertical: true)
                .position(link.wordCentre)
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: lit)
        .onChange(of: lit, initial: true) { _, on in
            // Only the line lit now finishes its light; one that goes out stops its own.
            var still = Transaction()
            still.disablesAnimations = true
            withTransaction(still) { progress = 0 }
            guard on, !reduceMotion else { return }
            withAnimation(.easeOut(duration: 0.35)) { progress = 1 }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Where each poster is, for the lines to find.
private struct VisionRelatedMapFrames: PreferenceKey {
    static let defaultValue: [String: Anchor<CGRect>] = [:]
    static func reduce(value: inout [String: Anchor<CGRect>], nextValue: () -> [String: Anchor<CGRect>]) {
        value.merge(nextValue()) { $1 }
    }
}

struct VisionRelatedMapView: View {
    @StateObject private var model: VisionRelatedMapModel
    @EnvironmentObject private var browse: BrowseStore
    @Environment(\.visionOpen) private var open
    @Environment(\.visionSelect) private var select
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focused: MediaItemRef?
    @State private var pointed: MediaItemRef?

    private static let middleKey = "middle"
    /// A related title's poster; a slot of the Apple TV's is as tall.
    private static let posterWidth: CGFloat = 90
    private static let rowHeight: CGFloat = posterWidth * 1.5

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
                HStack(alignment: .center, spacing: 150) {
                    column(left: true)
                    middle
                    column(left: false)
                }
                .backgroundPreferenceValue(VisionRelatedMapFrames.self) { frames in
                    GeometryReader { space in links(frames, in: space) }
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

    /// The lines go under every poster.
    @ViewBuilder
    private func links(_ frames: [String: Anchor<CGRect>], in space: GeometryProxy) -> some View {
        if let middle = frames[Self.middleKey].map({ space[$0] }) {
            let lit = focused ?? pointed
            ForEach([true, false], id: \.self) { left in
                ForEach(VisionRelatedMapSlots.column(left: left, count: model.neighbours.count).compactMap { $0 }, id: \.index) { slot in
                    let neighbour = model.neighbours[slot.index]
                    if let tile = frames[key(neighbour.item.ref)].map({ space[$0] }) {
                        VisionRelatedMapLinkView(link: VisionRelatedMapLink(from: tile, to: middle, end: slot.end),
                                                 word: neighbour.why.word, lit: lit == neighbour.item.ref)
                    }
                }
            }
        }
    }

    private func key(_ ref: MediaItemRef) -> String { "\(ref.providerID)|\(ref.itemID)" }

    private var middle: some View {
        VStack(spacing: 10) {
            Button { open(.detail(model.middle)) } label: {
                VisionPosterCard(item: model.middle, width: 240, showsCaption: false)
                    .anchorPreference(key: VisionRelatedMapFrames.self, value: .bounds) { [Self.middleKey: $0] }
            }
            .buttonStyle(.plain)
            .hoverEffect()
            Text(model.middle.displayTitle).font(.headline).lineLimit(2).multilineTextAlignment(.center)
            Text(RemediaRelatedMap.facts(of: model.middle)).font(.caption).foregroundStyle(.secondary)
            Text("Explore").font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
        }
        .frame(width: 260)
    }

    /// A column of three places, top to bottom; a place with no title keeps its room.
    private func column(left: Bool) -> some View {
        VStack(spacing: 20) {
            ForEach(Array(VisionRelatedMapSlots.column(left: left, count: model.neighbours.count).enumerated()), id: \.offset) { _, slot in
                if let slot {
                    row(model.neighbours[slot.index], left: left)
                } else {
                    Color.clear.frame(width: 282, height: Self.rowHeight)
                }
            }
        }
    }

    /// The poster stands nearest the middle, its name and why it is there on the far side.
    private func row(_ neighbour: RemediaRelatedMap.Neighbour, left: Bool) -> some View {
        Button { Task { await model.choose(neighbour) } } label: {
            HStack(spacing: 12) {
                if !left { poster(neighbour) }
                VStack(alignment: left ? .trailing : .leading, spacing: 4) {
                    Text(neighbour.item.displayTitle).font(.callout.weight(.semibold)).lineLimit(2)
                    Text(neighbour.why.sentence).font(.caption2).foregroundStyle(.secondary).lineLimit(2)
                }
                .multilineTextAlignment(left ? .trailing : .leading)
                .frame(width: 180, alignment: left ? .trailing : .leading)
                if left { poster(neighbour) }
            }
            .frame(height: Self.rowHeight)
        }
        .buttonStyle(.plain)
        .hoverEffect()
        .focused($focused, equals: neighbour.item.ref)
        .onHover { inside in
            if inside { pointed = neighbour.item.ref } else if pointed == neighbour.item.ref { pointed = nil }
        }
        .accessibilityElement(children: .combine)
        .accessibilityHint(Text(verbatim: neighbour.why.word))
    }

    private func poster(_ neighbour: RemediaRelatedMap.Neighbour) -> some View {
        VisionPosterCard(item: neighbour.item, width: Self.posterWidth, showsCaption: false)
            .anchorPreference(key: VisionRelatedMapFrames.self, value: .bounds) { [key(neighbour.item.ref): $0] }
    }
}
