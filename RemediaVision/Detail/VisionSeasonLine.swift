// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import Combine
import SwiftUI

/// The season line over a season's episode cards, as the Apple TV draws it (`RemediaSeasonLineView`):
/// a point over each card, the line between them filled as far as the season is watched, a ring on
/// the episode up next and a smaller dot on any other. The line is one progress bar drawn in pieces,
/// so it fills as one: a single front runs along the cards in one animation (`RemediaSeasonFlow`).
/// The stretches of neighbouring cards meet half way across the gap between them.
struct VisionSeasonLine: Equatable {
    /// The strip over each card that holds its stretch, and the line's centre in it: the Apple TV's.
    static let height: CGFloat = 64
    static let centre: CGFloat = 30
    static let thickness: CGFloat = 4
    /// The point of a watched or next episode, and the smaller dot of any other.
    static let pointSize: CGFloat = 26
    static let dotSize: CGFloat = 14
    /// The Apple TV's `RemediaMotion.flow`: its settle length, easing out, however far the front goes.
    static let flow = Animation.easeOut(duration: 0.35)
    /// A card's tick and its title brighten in the Apple TV's `RemediaMotion.quick`; with Reduce
    /// Motion the change is simply made.
    static func mark(reduced: Bool) -> Animation? { reduced ? nil : .easeOut(duration: 0.2) }

    let ids: [MediaItemRef]
    let points: [RemediaSeasonProgress.Point]
    /// Each card's stretch, measured along the rail from the first card's leading edge.
    let stretches: [RemediaSeasonFlow.Stretch]
    let cardWidth: CGFloat
    /// From one card's leading edge to the next one's.
    let pitch: CGFloat

    init(episodes: [MediaItem], cardWidth: CGFloat, gap: CGFloat) {
        ids = episodes.map(\.id)
        let points = RemediaSeasonProgress.points(for: episodes)
        self.points = points
        self.cardWidth = cardWidth
        pitch = cardWidth + gap
        stretches = points.enumerated().map { index, point in
            let origin = CGFloat(index) * (cardWidth + gap)
            let size = point.isWatched || point.isNext ? Self.pointSize : Self.dotSize
            let middle = origin + cardWidth / 2
            return RemediaSeasonFlow.Stretch(start: origin - (point.startsLine ? 0 : gap / 2),
                                            point: middle - size / 2...middle + size / 2,
                                            end: origin + cardWidth + (point.endsLine ? 0 : gap / 2))
        }
    }

    /// How far along the rail each stretch is filled once it has come to rest.
    var resting: [CGFloat] { zip(stretches, points).map { $0.filled($1) } }

    var nextIndex: Int? { points.firstIndex(where: \.isNext) }

    /// The card the rail rests on at its leading edge, so that the episode up next shows just past
    /// the middle with the ones before it in view: the Apple TV's `RemediaSeasonProgress.leadingIndex`.
    var leadingIndex: Int {
        guard !points.isEmpty else { return 0 }
        return RemediaSeasonProgress.leadingIndex(showing: nextIndex ?? 0, in: 0...points.count - 1,
                                                  across: VisionDetailRules.episodesAcross)
    }

    /// The cards a rail at rest on `leadingIndex` shows: those between the margins and the one that
    /// peeks in at each side (`RemediaSeasonTimeline.arriving`).
    var arriving: ClosedRange<Int> {
        let leading = leadingIndex
        return max(0, leading - 1)...max(0, min(points.count - 1, leading + VisionDetailRules.episodesAcross))
    }

    /// The line arrives (the page opens, or another season is chosen): the cards that come on screen
    /// start empty and fill as one flow; the rest are simply there. nil when nothing moves.
    func drawIn() -> RemediaSeasonFlow.Travel? {
        let rest = resting
        let empty = stretches.indices.map { arriving.contains($0) ? stretches[$0].start : rest[$0] }
        return RemediaSeasonFlow.travel(from: empty, to: rest)
    }

    /// Progress changed under the same episodes: the front runs from the first place that changed
    /// to the last. nil for other episodes, or when nothing moves.
    func change(from old: VisionSeasonLine) -> RemediaSeasonFlow.Travel? {
        guard old.ids == ids else { return nil }
        return RemediaSeasonFlow.travel(from: old.resting, to: resting)
    }

    /// How far stretch `index` shows as filled while the front is at `front`.
    func shown(_ index: Int, travel: RemediaSeasonFlow.Travel?, front: CGFloat) -> CGFloat {
        guard let travel, travel.spans.indices.contains(index), let span = travel.spans[index] else { return resting[index] }
        return min(max(front, span.lowerBound), span.upperBound)
    }
}

/// The line's motion: one front for every stretch of the line. Each stretch reads it, so they all
/// move on one clock and one curve.
@MainActor
final class VisionSeasonLineFlow: ObservableObject {
    @Published private(set) var line: VisionSeasonLine?
    @Published private(set) var travel: RemediaSeasonFlow.Travel?
    @Published private(set) var front: CGFloat = 0

    /// Shows `line`. A line of other episodes draws in; the same episodes with other progress move
    /// there from what they showed. With Reduce Motion each stretch is simply there.
    func show(_ line: VisionSeasonLine, reduceMotion: Bool) {
        guard line != self.line else { return }
        let old = self.line
        self.line = line
        let travel = reduceMotion ? nil : (old.flatMap(line.change(from:)) ?? (old?.ids == line.ids ? nil : line.drawIn()))
        self.travel = travel
        guard let travel else { return }
        front = travel.from
        // The front starts from where it is on the next turn, so the stretches lay out empty first.
        DispatchQueue.main.async { [weak self] in
            guard let self, self.travel == travel else { return }
            withAnimation(VisionSeasonLine.flow) { self.front = travel.to }
        }
    }
}

/// One card's stretch of the line, in the strip over the card. It reaches half the gap past the
/// card on each side, so neighbouring stretches meet; the front is its only animated value.
struct VisionSeasonStretchView: View, Animatable {
    let line: VisionSeasonLine
    let index: Int
    let travel: RemediaSeasonFlow.Travel?
    var front: CGFloat
    /// The card holds focus or is under the pointer: a tick runs down from the point toward the card.
    let marked: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var animatableData: CGFloat {
        get { front }
        set { front = newValue }
    }

    private static let filled = Color.white.opacity(0.9)
    private static let unfilled = Color.white.opacity(0.25)

    var body: some View {
        let stretch = line.stretches[index]
        let point = line.points[index]
        // This view's x 0 is the rail's `left`.
        let left = CGFloat(index) * line.pitch - (line.pitch - line.cardWidth) / 2
        let fill = line.shown(index, travel: travel, front: front)
        let parts = stretch.parts(filledTo: fill)
        let y = VisionSeasonLine.centre - VisionSeasonLine.thickness / 2
        let dot = CGRect(x: stretch.point.lowerBound - left, y: VisionSeasonLine.centre - pointWidth(stretch) / 2,
                         width: pointWidth(stretch), height: pointWidth(stretch))
        return ZStack(alignment: .topLeading) {
            Canvas { [thickness = VisionSeasonLine.thickness, filled = Self.filled, unfilled = Self.unfilled] context, _ in
                func bar(_ from: CGFloat, _ width: CGFloat, _ colour: Color) {
                    guard width > 0 else { return }
                    context.fill(Path(CGRect(x: from - left, y: y, width: width, height: thickness)),
                                 with: .color(colour))
                }
                bar(stretch.start, stretch.point.lowerBound - stretch.start, unfilled)
                bar(stretch.point.upperBound, stretch.end - stretch.point.upperBound, unfilled)
                // A watched episode's point is filled over its place on the line; the next one's is a ring.
                let ring = point.isNext && !point.isWatched
                if ring {
                    context.stroke(Path(ellipseIn: dot.insetBy(dx: 1.5, dy: 1.5)), with: .color(filled), lineWidth: 3)
                } else {
                    context.fill(Path(ellipseIn: dot), with: .color(point.isWatched ? unfilled : .white.opacity(0.45)))
                }
                bar(stretch.start, parts.before, filled)
                bar(stretch.point.upperBound, parts.after, filled)
                if parts.point > 0 {
                    context.fill(Path(ellipseIn: dot), with: .color(filled))
                    let tick = Text(Image(systemName: "checkmark")).font(.system(size: 12, weight: .heavy))
                        .foregroundColor(.black.opacity(0.8))
                    context.draw(context.resolve(tick), at: CGPoint(x: dot.midX, y: dot.midY))
                }
            }
            // From just under the point to just over the card.
            Capsule()
                .fill(Self.filled)
                .frame(width: 3, height: VisionSeasonLine.height - 2 - (dot.maxY + 4))
                .scaleEffect(x: 1, y: marked ? 1 : 0.01, anchor: .top)
                .opacity(marked ? 1 : 0)
                .offset(x: dot.midX - 1.5, y: dot.maxY + 4)
                .animation(VisionSeasonLine.mark(reduced: reduceMotion), value: marked)
        }
        .frame(width: line.pitch, height: VisionSeasonLine.height, alignment: .topLeading)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func pointWidth(_ stretch: RemediaSeasonFlow.Stretch) -> CGFloat { stretch.point.upperBound - stretch.point.lowerBound }
}
