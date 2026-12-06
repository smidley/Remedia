// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import SwiftUI

/// Full-width hero: one title's wide art with its logo, a line of facts and Play and Details.
/// It moves on by itself every eight seconds while Home is showing; the dots choose a title.
/// A title on screen for a short while plays its clips over its picture (`VisionClipPreview`): the
/// picture stays on that title while a clip shows, and moves on once its clips are over.
struct VisionHomeHero: View {
    let items: [MediaItem]
    @State private var index = 0
    @StateObject private var preview = VisionClipPreview(place: .topPicture)
    /// On screen: in the page, and scrolled into view.
    @State private var appeared = false
    @State private var inView = true
    @Environment(\.visionOpen) private var open
    @Environment(\.visionActions) private var actions
    @Environment(\.scenePhase) private var scenePhase

    private var current: MediaItem? { items[safe: index] ?? items.first }

    var body: some View {
        if let current {
            ZStack(alignment: .bottomLeading) {
                VisionItemArtwork(item: current, kind: .backdrop, width: 1400, aspectRatio: 16 / 9)
                    .id(current.id)
                    .transition(.opacity)
                VisionClipView(backdrop: preview.backdrop)
                LinearGradient(stops: [.init(color: .clear, location: 0.35), .init(color: .black.opacity(0.75), location: 1)],
                               startPoint: .top, endPoint: .bottom)
                controls(for: current)
                if items.count > 1 { dots }
            }
            .frame(height: 460)
            .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
            .padding(.horizontal, VisionMetrics.pageMargin)
            .environment(\.colorScheme, .dark)
            .contentShape(.rect)
            .onTapGesture { open(.detail(current)) }
            .visionContextMenu(current)
            .onAppear { appeared = true }
            .onDisappear { appeared = false }
            .onScrollVisibilityChange(threshold: 0.5) { inView = $0 }
            .onChange(of: "\(current.id)|\(resting)", initial: true) { preview.show(current.ref, onScreen: resting) }
            .onChange(of: preview.finished) { advance() }
            .task(id: "\(index)|\(items.count)|\(scenePhase == .active)|\(preview.holds)") {
                guard Self.rotates(count: items.count, active: scenePhase == .active, holding: preview.holds) else { return }
                try? await Task.sleep(for: .seconds(8))
                guard !Task.isCancelled else { return }
                advance()
            }
        }
    }

    /// Rested on: on screen in a window in front. The title's clips play only then.
    private var resting: Bool { appeared && inView && scenePhase == .active }

    /// Whether the picture moves on by itself: more than one title, the window in front, and no clip
    /// holding the picture on its title.
    static func rotates(count: Int, active: Bool, holding: Bool) -> Bool { count > 1 && active && !holding }

    private func advance() {
        guard items.count > 1 else { return }
        withAnimation(.easeInOut(duration: 0.5)) { index = (index + 1) % items.count }
    }

    private func controls(for item: MediaItem) -> some View {
        let facts = [item.episodeCode ?? item.year.map(String.init), item.genres?.first].compactMap { $0 }.joined(separator: " · ")
        return VStack(alignment: .leading, spacing: 14) {
            VisionResolvedLogo(item: item, fallbackTitle: item.showTitle, maxWidth: 420, maxHeight: 130,
                               fallbackFont: .largeTitle.bold(), alignment: .bottomLeading, textAlignment: .leading)
            if !facts.isEmpty { Text(facts).font(.title3.weight(.medium)).foregroundStyle(.white.opacity(0.85)) }
            HStack(spacing: 14) {
                if IOSPlaybackGate.canPlay(item.ref) {
                    Button { actions.play(item) } label: {
                        Label(item.isInProgress ? String(localized: "Resume") : String(localized: "Play"), systemImage: "play.fill")
                    }
                    .buttonStyle(.borderedProminent)
                }
                Button { open(.detail(item)) } label: { Label("Details", systemImage: "info.circle") }
                if preview.showsSoundButton { VisionSoundButton(on: preview.sound) { preview.soundPressed() } }
            }
            .controlSize(.large)
        }
        .padding(32)
    }

    private var dots: some View {
        HStack(spacing: 6) {
            ForEach(items.indices, id: \.self) { position in
                Button { withAnimation(.easeInOut(duration: 0.5)) { index = position } } label: {
                    Circle().fill(.white.opacity(position == index ? 1 : 0.4)).frame(width: 10, height: 10).padding(10)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(items[position].displayTitle)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
        .padding(.trailing, 24)
        .padding(.bottom, 12)
    }
}
