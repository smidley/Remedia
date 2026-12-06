// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import Combine
import SwiftUI

/// When the pause screen shows, as on the Apple TV (`UniversalPlayerViewModel.pauseScreenSchedule`):
/// after 10 s paused the details come up over the paused picture, at 30 s the title's art fades in
/// under them, and at 2 min it settles into a dimmer, quieter state. Any input drops it, and while
/// still paused the time starts again from then; playing drops it. A panel open over the picture
/// keeps it off.
@MainActor
final class VisionPauseScreen: ObservableObject {
    enum Tier: Equatable { case frame, info, art, dimmed }

    @Published private(set) var tier = Tier.frame
    /// The Apple TV's times; a `var` only so a test can shorten them.
    var schedule: [(delay: TimeInterval, tier: Tier)] = [(10, .info), (30, .art), (120, .dimmed)]

    /// tvOS's Reduce Motion, unless a test says otherwise.
    var reduceMotion: () -> Bool = { UIAccessibility.isReduceMotionEnabled }

    /// How the screen moves to `tier`: in over 1.5 s, each later tier over 1.2 s, and away over
    /// 0.5 s, as on the Apple TV. With Reduce Motion each change is simply made.
    static func animation(to tier: Tier, reduced: Bool) -> Animation? {
        guard !reduced else { return nil }
        switch tier {
        case .frame: return .easeOut(duration: 0.5)
        case .info: return .easeInOut(duration: 1.5)
        case .art, .dimmed: return .easeInOut(duration: 1.2)
        }
    }

    private var paused = false
    private var held = false
    private var steps: Task<Void, Never>?

    /// The title paused, or stopped being paused.
    func follow(paused: Bool) {
        self.paused = paused
        restart()
    }

    /// Any control input, or a tap on the picture.
    func input() { restart() }

    /// A panel opened over the picture, or closed.
    func hold(_ open: Bool) {
        held = open
        restart()
    }

    func stop() {
        steps?.cancel()
        steps = nil
        if tier != .frame { withAnimation(Self.animation(to: .frame, reduced: reduceMotion())) { tier = .frame } }
    }

    private func restart() {
        stop()
        guard paused, !held else { return }
        let schedule = schedule
        steps = Task { [weak self] in
            var waited: TimeInterval = 0
            for step in schedule {
                try? await Task.sleep(for: .seconds(step.delay - waited))
                waited = step.delay
                guard !Task.isCancelled, let self else { return }
                withAnimation(Self.animation(to: step.tier, reduced: self.reduceMotion())) { self.tier = step.tier }
            }
        }
    }
}

/// What the pause screen says and shows of a title: the Apple TV's `PauseScreenText`, the title's
/// logo (the show's, for an episode) and its backdrop.
struct VisionPauseContent: Equatable {
    let title: String
    let detailLine: String?
    let synopsis: String?
    let logo: URL?
    let art: URL?

    init(metadata: TitleMetadata, item: MediaItem?) {
        title = PauseScreenText.title(for: metadata)
        detailLine = PauseScreenText.detailLine(for: metadata)
        synopsis = PauseScreenText.synopsis(for: metadata)
        logo = item.flatMap { $0.artwork.logo ?? $0.grandparentArtwork?.logo }
        art = item.flatMap { item in
            (item.artwork.backdrop ?? item.grandparentArtwork?.backdrop).map {
                MediaProviderRegistry.shared.provider(for: item.ref.providerID)?.imageURL($0, width: 1920, height: 1080) ?? $0
            }
        }
    }
}

/// The pause screen over the paused picture: the clock at the top, and at the bottom left the logo
/// or the title, the episode or the year and rating, the synopsis, and how long is left with when
/// it ends. Takes no touch: a tap on the picture goes on to the player, which drops it.
struct VisionPauseScreenView: View {
    let content: VisionPauseContent
    let tier: VisionPauseScreen.Tier
    let position: Double
    let duration: Double

    @State private var logo: UIImage?
    @State private var art: UIImage?
    @State private var risen = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var dimmed: Bool { tier == .dimmed }

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            if let art, tier != .info {
                Image(uiImage: art).resizable().scaledToFill().transition(.opacity)
            }
            if dimmed { Color.black.opacity(0.34) }
            LinearGradient(colors: [.black.opacity(0.85), .black.opacity(0.35), .clear],
                           startPoint: .bottomLeading, endPoint: .topTrailing)
                .opacity(dimmed ? 0.85 : 1)
            TimelineView(.everyMinute) { context in
                VStack(alignment: .leading, spacing: 18) {
                    heading
                    if !dimmed, let line = content.detailLine {
                        Text(verbatim: line).font(.title3.weight(.semibold)).foregroundStyle(.white.opacity(0.85))
                    }
                    if !dimmed, let synopsis = content.synopsis {
                        Text(verbatim: synopsis).font(.body).foregroundStyle(.white.opacity(0.8)).lineLimit(5)
                    }
                    timeRow(now: context.date)
                }
                .frame(maxWidth: 560, alignment: .leading)
                .padding(40)
                .opacity(risen ? 1 : 0)
                .offset(y: risen ? 0 : 16)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                .overlay(alignment: .topTrailing) {
                    Text(context.date.formatted(date: .omitted, time: .shortened))
                        .font(.title3.weight(.medium)).foregroundStyle(.white.opacity(0.85)).padding(32)
                }
            }
        }
        .clipped()
        .allowsHitTesting(false)
        .animation(VisionPauseScreen.animation(to: tier, reduced: reduceMotion), value: tier)
        .animation(reduceMotion ? nil : .easeInOut(duration: 1.2), value: art != nil)
        .accessibilityElement(children: .combine)
        .task(id: content.logo) { logo = await load(content.logo) }
        .task(id: content.art) { art = await load(content.art) }
        .onAppear { withAnimation(reduceMotion ? nil : .easeOut(duration: 0.6).delay(0.25)) { risen = true } }
    }

    @ViewBuilder
    private var heading: some View {
        if let logo {
            Image(uiImage: logo).resizable().scaledToFit()
                .frame(maxWidth: dimmed ? 260 : 320, maxHeight: dimmed ? 48 : 60, alignment: .leading)
                .accessibilityLabel(Text(verbatim: content.title))
        } else {
            Text(verbatim: content.title).font(dimmed ? .largeTitle.bold() : .extraLargeTitle.bold()).foregroundStyle(.white)
                .lineLimit(2)
        }
    }

    @ViewBuilder
    private func timeRow(now: Date) -> some View {
        if let line = PauseScreenText.timeLine(position: position, duration: duration, now: now) {
            HStack(spacing: 14) {
                Capsule().fill(.white.opacity(0.25)).frame(width: 110, height: 4)
                    .overlay(alignment: .leading) {
                        Capsule().fill(.white).frame(width: 110 * PauseScreenText.progress(position: position, duration: duration))
                    }
                Text(verbatim: line).font(.callout.weight(.medium)).foregroundStyle(.white.opacity(0.85))
            }
        }
    }

    private func load(_ url: URL?) async -> UIImage? {
        guard let url else { return nil }
        if let cached = VisionArtworkCache.shared.cachedImage(for: url) { return cached }
        return await VisionArtworkCache.shared.image(for: url)
    }
}
