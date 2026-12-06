// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import SwiftUI

/// Find Something to Watch: three questions, then up to three titles to play, with Another Three,
/// Back and Home under each step. A question that comes back shows its answer ticked.
struct VisionFunnelView: View {
    @EnvironmentObject private var browse: BrowseStore
    @EnvironmentObject private var playback: VisionPlaybackController
    @Environment(\.dismiss) private var dismiss
    @State private var model: VisionFunnelModel?

    var body: some View {
        Group {
            if let model { VisionFunnelPage(model: model, close: { dismiss() }) } else { ProgressView() }
        }
        .navigationTitle("Find Something to Watch")
        .task { make() }
        .onChange(of: browse.watchStateRevision) { model?.stale() }
    }

    private func make() {
        guard model == nil, let server = VisionHomeExtras.server else { return }
        let browse = browse
        model = VisionFunnelModel(load: {
            try await RemediaLibraryListing.shared.titles(of: server, in: RemediaNetworkCatalog.libraries(browse.sidebarLibraries, of: server))
        }, episodes: { ref in try await server.allEpisodes(of: ref) })
    }
}

private struct VisionFunnelPage: View {
    @ObservedObject var model: VisionFunnelModel
    let close: () -> Void
    @EnvironmentObject private var playback: VisionPlaybackController

    var body: some View {
        VStack(spacing: 28) {
            Spacer(minLength: 0)
            Text(heading).font(.largeTitle.bold()).multilineTextAlignment(.center)
            if let explanation { Text(explanation).font(.title3).foregroundStyle(.secondary).multilineTextAlignment(.center) }
            content
            HStack(spacing: 16) {
                if model.step != .kind { Button("Back") { model.goBack() } }
                if model.step == .results, !model.isLoading {
                    if model.failed { Button("Try Again") { model.findPicks() } }
                    else if model.hasMore { Button("Another three") { model.findPicks() } }
                    Button("Change choices") { model.changeChoices() }
                }
                Button("Home") { close() }
            }
            .buttonStyle(.bordered)
            Spacer(minLength: 0)
        }
        .padding(VisionMetrics.pageMargin)
        .frame(maxWidth: .infinity)
        .animation(.easeInOut(duration: 0.2), value: model.step)
    }

    private var heading: String {
        switch model.step {
        case .kind: String(localized: "What would you like to watch?")
        case .time: String(localized: "How much time do you have?")
        case .mood: String(localized: "What are you in the mood for?")
        case .results: String(localized: "Your picks")
        }
    }

    private var explanation: String? {
        switch model.step {
        case .kind, .mood: nil
        case .time: model.choices.kind == .show ? String(localized: "Enough time for the first episode.") : nil
        case .results:
            if model.isLoading { String(localized: "Finding your picks…") }
            else if model.failed { String(localized: "Couldn't load your picks. Try again.") }
            else if model.picks.isEmpty { String(localized: "No more matches. Try a different mood or a longer time.") }
            else { String(localized: "Unwatched and ready to play.") }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch model.step {
        case .kind:
            row {
                answer(String(localized: "Movie"), "film", model.isChosen(kind: .movie)) { model.chooseKind(.movie) }
                answer(String(localized: "Show"), "tv", model.isChosen(kind: .show)) { model.chooseKind(.show) }
            }
        case .time:
            row {
                ForEach(model.choices.kind == .movie ? [90, 120] : [30, 60], id: \.self) { minutes in
                    answer(String(localized: "Up to \(minutes) minutes"), "clock", model.isChosen(minutes: minutes)) { model.chooseTime(minutes) }
                }
                answer(String(localized: "Any length"), "infinity", model.isChosen(minutes: nil)) { model.chooseTime(nil) }
            }
        case .mood:
            row {
                answer(String(localized: "Feel-Good"), "sun.max", model.isChosen(mood: .feelGood)) { model.chooseMood(.feelGood) }
                answer(String(localized: "Edge of Your Seat"), "bolt", model.isChosen(mood: .suspense)) { model.chooseMood(.suspense) }
                answer(String(localized: "Surprise me"), "sparkles", model.isChosen(mood: .any)) { model.chooseMood(.any) }
            }
        case .results:
            if model.isLoading {
                ProgressView().controlSize(.large)
            } else {
                row {
                    ForEach(model.picks, id: \.playable.ref) { pick in
                        Button { play(pick) } label: { pickCard(pick) }
                            .buttonStyle(.plain)
                            .hoverEffect()
                    }
                }
            }
        }
    }

    private func row(@ViewBuilder _ content: () -> some View) -> some View {
        HStack(spacing: 28) { content() }
    }

    private func answer(_ title: String, _ symbol: String, _ chosen: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 14) {
                Image(systemName: symbol).font(.system(size: 44))
                Text(title).font(.title3.weight(.semibold)).multilineTextAlignment(.center)
            }
            .frame(width: 260, height: 190)
            .overlay(alignment: .topTrailing) {
                if chosen { Image(systemName: "checkmark.circle.fill").font(.title2).padding(14) }
            }
            .glassBackgroundEffect()
        }
        .buttonStyle(.plain)
        .hoverEffect()
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }

    private func pickCard(_ pick: RemediaDecisionFunnel.Pick) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            VisionItemArtwork(item: pick.title.item, kind: .backdrop, width: 360, aspectRatio: 16 / 9)
                .frame(width: 360, height: 203)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            Text(pick.title.item.title).font(.headline).lineLimit(1)
            Text(VisionFunnelModel.reason(for: pick)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
        }
        .frame(width: 360, alignment: .leading)
    }

    private func play(_ pick: RemediaDecisionFunnel.Pick) {
        guard IOSPlaybackGate.canPlay(pick.playable.ref) else { return }
        playback.play(pick.playable)
    }
}
