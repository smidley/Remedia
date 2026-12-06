// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import AVFoundation
import SwiftUI

/// One row of the queue list: a playlist's or a collection's titles, the one that plays marked.
struct VisionQueueEntry: Identifiable, Equatable {
    /// Its place in the queue: a title can be in a list twice.
    let id: Int
    let title: String
    let eyebrow: String?
    let isCurrent: Bool
    let imageURL: URL?
}

/// What the player's Info, queue and Details panels show, as the Apple TV's rail panes show them.
extension VisionPlayback {
    // MARK: Info

    /// From Beginning: seeks to the start and plays, as the Apple TV's Info card does for every title.
    func playFromBeginning() {
        Task {
            await player.seek(to: 0)
            player.play()
        }
    }

    /// The badges after the Info card's "Genre • runtime" line.
    var infoBadges: [String] { PlayerMediaFacts.infoBadges(of: request.item, hasSubtitles: !subtitleTracks.isEmpty) }

    // MARK: Queue

    /// "Playlist", or the list's own word ("Collection" for a collection's films).
    var queueTitle: String { queueName ?? String(localized: "Playlist") }

    /// A list of one has nothing to pick from.
    var showsQueue: Bool { (queue?.entries.count ?? 0) > 1 }

    var queueEntries: [VisionQueueEntry] {
        guard let queue else { return [] }
        return queue.entries.enumerated().map { place, title in
            let item = queueItems.indices.contains(place) ? queueItems[place] : nil
            let current = place == queue.index
            let eyebrow: String? = if current {
                String(localized: "Watching")
            } else if item?.kind == .movie {
                String(localized: "Movie")
            } else if let season = title.parentIndex, let episode = title.index {
                String(localized: "S\(season) E\(episode)")
            } else {
                nil
            }
            // An episode's own still, a film's wide picture: as the Apple TV's queue row.
            let picture = item.flatMap { $0.kind == .episode ? $0.artwork.thumbnail ?? $0.artwork.backdrop
                                                             : $0.artwork.backdrop ?? $0.artwork.thumbnail }
            return VisionQueueEntry(id: place, title: item?.title ?? title.title ?? "", eyebrow: eyebrow,
                                    isCurrent: current, imageURL: picture)
        }
    }

    // MARK: Season

    /// The episodes panel, for an episode with no queue whose season could be read.
    var showsSeason: Bool { !showsQueue && !seasonEpisodes.isEmpty }

    /// The season's episodes, each marked as the Apple TV's Up Next pane marks it.
    var seasonEntries: [VisionQueueEntry] {
        let listings = seasonEpisodes.map(ProviderPlaybackMetadata.listing(item:))
        return zip(seasonEpisodes, listings).enumerated().map { place, pair in
            let (episode, listing) = pair
            let state = UpNextRowState.state(for: listing, in: listings, currentRatingKey: request.item.ratingKey)
            let eyebrow: String? = switch state {
            case .nowPlaying: String(localized: "Watching")
            case .upNext: String(localized: "Up Next")
            case .watched: String(localized: "Watched")
            case .future: episode.episodeNumber.map { String(localized: "Episode \($0)") }
            }
            return VisionQueueEntry(id: place, title: episode.title, eyebrow: eyebrow, isCurrent: state == .nowPlaying,
                                    imageURL: episode.artwork.thumbnail ?? episode.artwork.backdrop)
        }
    }

    // MARK: Details

    /// The title's facts as the server gives them, how each part reaches the screen, and
    /// `dolbyVision`, the engine's word for how a Dolby Vision picture is shown.
    func detailSections(dolbyVision: DolbyVisionPlayback?) -> [PlayerMediaFacts.Section] {
        let item = request.item
        let modes = StreamingModeInfo(metadata: item, onEngine: route == .aether, toAirPlay: Self.soundGoesToAirPlay)
        return PlayerMediaFacts.sections(metadata: item, modes: modes, dolbyVision: dolbyVision)
    }

    private static var soundGoesToAirPlay: Bool {
        AVAudioSession.sharedInstance().currentRoute.outputs.contains { $0.portType == .airPlay }
    }
}

// MARK: - Buttons

/// Info, the queue (Playlist or Collection) and Details, as buttons of the player's controls,
/// each opening its panel in a popover. The controls stay up while a panel is open.
struct VisionPlayerPaneButtons: View {
    @ObservedObject var session: VisionPlayback
    @ObservedObject var chrome: VisionChromeTimer
    @State private var open: Pane?

    enum Pane: Identifiable {
        case info, queue, season, details
        var id: Self { self }
    }

    var body: some View {
        Group {
            button(.info, symbol: "info.circle", label: String(localized: "Info"))
            if session.showsQueue {
                button(.queue, symbol: "list.number", label: session.queueTitle)
            } else if session.showsSeason {
                button(.season, symbol: "list.number", label: String(localized: "Up Next"))
            }
            button(.details, symbol: "chart.bar.doc.horizontal", label: String(localized: "Details"))
        }
        .onChange(of: open) { _, pane in
            chrome.pause.hold(pane != nil)
            chrome.poke(playing: pane == nil && session.player.state == .playing)
        }
        #if DEBUG
        .task {
            // A walk opens a panel by itself (`playForWalk`): a simulator cannot be made to tap.
            let wanted: Pane? = switch ProcessInfo.processInfo.environment["REMEDIA_VISION_PANE"] {
            case "info": .info
            case "queue": .queue
            case "season": .season
            case "details": .details
            default: nil
            }
            guard let wanted else { return }
            // Before the controls go away with the title playing.
            try? await Task.sleep(for: .seconds(1.5))
            open = wanted
        }
        #endif
    }

    private func button(_ pane: Pane, symbol: String, label: String) -> some View {
        Button { open = pane } label: { Image(systemName: symbol) }
            .accessibilityLabel(label)
            .popover(isPresented: Binding(get: { open == pane }, set: { if !$0, open == pane { open = nil } })) {
                switch pane {
                case .info: VisionInfoPanel(session: session) { open = nil }
                case .queue:
                    VisionListPanel(title: session.queueTitle, entries: session.queueEntries) { entry in
                        if !entry.isCurrent { session.playEntry(at: entry.id) }
                        open = nil
                    }
                case .season:
                    VisionListPanel(title: String(localized: "Up Next"), entries: session.seasonEntries) { entry in
                        if !entry.isCurrent { session.playEpisode(session.seasonEpisodes[entry.id]) }
                        open = nil
                    }
                case .details: VisionDetailsPanel(session: session)
                }
            }
    }
}

// MARK: - Info

private struct VisionInfoPanel: View {
    @ObservedObject var session: VisionPlayback
    let close: () -> Void

    private var item: TitleMetadata { session.request.item }

    var body: some View {
        HStack(alignment: .top, spacing: 20) {
            if let poster = session.nowPlaying?.item.artworkURL {
                AsyncImage(url: poster) { $0.resizable().aspectRatio(contentMode: .fill) } placeholder: {
                    Color.secondary.opacity(0.2)
                }
                .frame(width: 120, height: 180)
                .clipShape(RoundedRectangle(cornerRadius: 14))
            }
            VStack(alignment: .leading, spacing: 10) {
                Text(item.type == "episode" ? (item.grandparentTitle ?? item.displayTitle) : item.displayTitle)
                    .font(.title3.bold())
                    .lineLimit(2)
                if let summary = item.summary, !summary.isEmpty {
                    ScrollView { Text(summary).font(.callout).frame(maxWidth: .infinity, alignment: .leading) }
                        .frame(maxHeight: 160)
                }
                HStack(spacing: 10) {
                    let words = [item.Genre?.first?.tag, item.duration.map { String(localized: "\($0 / 60000) min") }].compactMap { $0 }
                    if !words.isEmpty { Text(words.joined(separator: " • ")).font(.callout).foregroundStyle(.secondary) }
                    ForEach(session.infoBadges, id: \.self) { badge in
                        Text(badge).font(.caption.weight(.semibold))
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .overlay(RoundedRectangle(cornerRadius: 4).stroke(.secondary))
                    }
                }
                Button {
                    session.playFromBeginning()
                    close()
                } label: {
                    Label("From Beginning", systemImage: "play.fill")
                }
                .padding(.top, 4)
            }
        }
        .padding(24)
        .frame(width: 560, alignment: .leading)
    }
}

// MARK: - Queue

/// A list to pick from: a playlist's or collection's titles, or the season's episodes.
private struct VisionListPanel: View {
    let title: String
    let entries: [VisionQueueEntry]
    let pick: (VisionQueueEntry) -> Void

    var body: some View {
        NavigationStack {
            ScrollViewReader { list in
                List(entries) { entry in
                    Button { pick(entry) } label: { VisionQueueRow(entry: entry) }
                        .id(entry.id)
                }
                .onAppear { if let current = entries.first(where: \.isCurrent) { list.scrollTo(current.id, anchor: .center) } }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
        }
        // As tall as its rows, up to a cap.
        .frame(width: 460, height: min(VisionPaneSize.listCap, VisionPaneSize.listChrome + CGFloat(entries.count) * VisionPaneSize.row))
    }
}

/// What a panel's height is worked out from: a List sizes to the space it is given, not to its rows.
enum VisionPaneSize {
    static let row: CGFloat = 96
    static let listChrome: CGFloat = 150
    static let listCap: CGFloat = 560
    static let factRow: CGFloat = 56
    static let factSection: CGFloat = 70
    static let factCap: CGFloat = 620
}

private struct VisionQueueRow: View {
    let entry: VisionQueueEntry

    var body: some View {
        HStack(spacing: 14) {
            AsyncImage(url: entry.imageURL) { $0.resizable().aspectRatio(contentMode: .fill) } placeholder: {
                Color.secondary.opacity(0.2)
            }
            .frame(width: 128, height: 72)
            .clipShape(RoundedRectangle(cornerRadius: 8))
            VStack(alignment: .leading, spacing: 4) {
                if let eyebrow = entry.eyebrow {
                    Text(eyebrow).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                }
                Text(entry.title).lineLimit(2)
            }
            Spacer(minLength: 0)
            if entry.isCurrent { Image(systemName: "speaker.wave.2.fill").foregroundStyle(.secondary) }
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Details

private struct VisionDetailsPanel: View {
    @ObservedObject var session: VisionPlayback

    var body: some View {
        let sections = session.detailSections(dolbyVision: session.player.dolbyVisionPlayback)
        List(sections, id: \.title) { section in
            Section(section.title) {
                ForEach(Array(section.rows.enumerated()), id: \.offset) { _, row in
                    LabeledContent(row.label ?? "", value: row.value)
                }
            }
        }
        .frame(width: 520, height: min(VisionPaneSize.factCap, sections.reduce(60) { height, section in
            height + VisionPaneSize.factSection + CGFloat(section.rows.count) * VisionPaneSize.factRow
        }))
    }
}
