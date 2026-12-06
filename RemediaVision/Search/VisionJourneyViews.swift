// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import SwiftUI

/// The page of journeys: the week's themes, a journey part way first, each with how far along it is.
/// It is the Journeys row of the sidebar; with the row off the journeys are on the Search page.
struct VisionJourneysView: View {
    @EnvironmentObject private var browse: BrowseStore
    @StateObject private var loader = VisionJourneysLoader()
    @Environment(\.visionOpen) private var open

    private var day: Int? { RemediaGenres.day(now: Date(), environment: ProcessInfo.processInfo.environment) }

    var body: some View {
        Group {
            if loader.isLoading {
                ProgressView()
            } else if let error = loader.error {
                VisionErrorView(title: "Couldn't Load", message: error) { await load() }
            } else {
                let shown = VisionJourneysModel.shown(loader.paths, day: day)
                if shown.isEmpty {
                    ContentUnavailableView("No Journeys Yet", systemImage: "point.topleft.down.to.point.bottomright.curvepath",
                                           description: Text("A journey takes a theme's best films in the order they were made."))
                } else {
                    ScrollView {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: VisionMetrics.landscapeWidth), spacing: VisionMetrics.tileGap, alignment: .top)],
                                  spacing: 28) {
                            ForEach(shown, id: \.journey.key) { path in
                                Button { open(.journey(path.journey.key)) } label: {
                                    VisionWayCardView(name: path.journey.name, line: path.progressLine,
                                                      picture: RemediaGenres.picture(of: path.pictures, on: day), width: 380)
                                }
                                .buttonStyle(.plain)
                                .hoverEffect()
                            }
                        }
                        .padding(VisionMetrics.pageMargin)
                    }
                }
            }
        }
        .navigationTitle("Journeys")
        .task(id: browse.sessionGeneration) { await load() }
        .task(id: browse.watchStateRevision) { await load() }
    }

    private func load() async { await loader.load(libraries: browse.sidebarLibraries) }
}

/// One journey: its name and sentence, how many films and which years, how far along you are, Play,
/// and the films in the order they were made.
struct VisionJourneyView: View {
    let key: String
    @EnvironmentObject private var browse: BrowseStore
    @EnvironmentObject private var playback: VisionPlaybackController
    @StateObject private var loader = VisionJourneysLoader()

    private var path: RemediaJourneys.Path? { loader.paths.first { $0.journey.key == key } }

    var body: some View {
        Group {
            if let path {
                page(path)
            } else if loader.isLoading {
                ProgressView()
            } else {
                ContentUnavailableView("Journey Not Found", systemImage: "point.topleft.down.to.point.bottomright.curvepath")
            }
        }
        .navigationTitle(path?.journey.name ?? "")
        .task(id: browse.watchStateRevision) { await loader.load(libraries: browse.sidebarLibraries) }
    }

    private func page(_ path: RemediaJourneys.Path) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 12) {
                    Text(path.journey.name).font(.largeTitle.bold())
                    Text(path.journey.sentence).font(.title3).foregroundStyle(.secondary)
                    Text(path.factsLine).font(.callout)
                    HStack(spacing: 16) {
                        VisionProgressBar(fraction: VisionJourneysModel.progress(of: path), height: 8).frame(width: 240)
                        Text(path.progressLine).font(.callout).foregroundStyle(.secondary)
                    }
                    if let next = path.plays {
                        Button { if IOSPlaybackGate.canPlay(next.ref) { playback.play(next) } } label: {
                            Label(path.playLabel, systemImage: "play.fill").font(.headline).padding(.horizontal, 8)
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(!IOSPlaybackGate.canPlay(next.ref))
                    }
                }
                .padding(.horizontal, VisionMetrics.pageMargin)
                VisionRail(title: String(localized: "In the order they were made"), items: path.stops) { item, width in
                    VisionTileButton(item: item) { VisionPosterCard(item: item, width: width) }
                }
            }
            .padding(.vertical, 28)
        }
    }
}
