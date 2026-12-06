// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import SwiftUI

/// Under the header: the synopsis, a show's season and episodes, the cast and crew, then Related.
struct VisionDetailSections: View {
    @ObservedObject var model: VisionDetailModel
    let width: CGFloat
    @State private var summaryExpanded = false

    var body: some View {
        Group {
            if let error = model.error {
                Label(error, systemImage: "exclamationmark.triangle").font(.footnote).foregroundStyle(.secondary)
                    .padding(.horizontal, VisionMetrics.pageMargin)
            }
            if model.detail != nil || model.shown.overview != nil { summary.padding(.horizontal, VisionMetrics.pageMargin) }
            // The Apple TV's order (`RemediaDetailOrder`): episodes, trailers, extras, the cast, the
            // information, and Related last.
            if model.isSeries { VisionEpisodesSection(model: model, width: width) }
            let rows = model.extraRows
            if !rows.trailers.isEmpty { VisionExtrasRow(title: String(localized: "Trailers"), extras: rows.trailers, model: model, width: width) }
            if !rows.extras.isEmpty { VisionExtrasRow(title: String(localized: "Extras"), extras: rows.extras, model: model, width: width) }
            if let detail = model.detail {
                VisionCastAndCrew(detail: detail, title: model.shown)
                VisionInfoColumns(detail: detail)
            }
            if !model.related.isEmpty { VisionRelatedRail(model: model) }
        }
    }

    @ViewBuilder
    private var summary: some View {
        let episode = model.playTarget.flatMap { EpisodePicker.episodeDescription(for: $0, overview: nil, on: model.shown.kind) }
        let text = episode?.body ?? model.shown.overview ?? ""
        VStack(alignment: .leading, spacing: 8) {
            if let tagline = model.detail?.tagline, !tagline.isEmpty {
                Text(verbatim: tagline).font(.headline).foregroundStyle(.secondary)
            }
            if !text.isEmpty {
                (Text(verbatim: episode.map { $0.prefix + " " } ?? "").bold() + Text(verbatim: text))
                    .lineLimit(summaryExpanded ? nil : 4)
                if text.count > 260 {
                    Button(summaryExpanded ? String(localized: "Less") : String(localized: "More")) { withAnimation { summaryExpanded.toggle() } }
                        .buttonStyle(.borderless)
                }
            }
        }
        .frame(maxWidth: 900, alignment: .leading)
    }
}

/// A show's season picker and its episodes, five across and 16:9, with the number and the name
/// under each picture, and over them the season line (`VisionSeasonLine`) with its ring on the
/// episode up next. The rail rests with that episode just past the middle, as on the Apple TV.
struct VisionEpisodesSection: View {
    @ObservedObject var model: VisionDetailModel
    let width: CGFloat
    @StateObject private var flow = VisionSeasonLineFlow()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var focused: MediaItemRef?
    @State private var pointed: MediaItemRef?

    private var cardWidth: CGFloat {
        VisionDetailRules.episodeCardWidth(pageWidth: width, margin: VisionMetrics.pageMargin, gap: VisionMetrics.tileGap)
    }

    private var line: VisionSeasonLine {
        VisionSeasonLine(episodes: model.episodes, cardWidth: cardWidth, gap: VisionMetrics.tileGap)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            picker.padding(.horizontal, VisionMetrics.pageMargin)
            if model.episodesSeasonKey != model.seasonKey {
                ProgressView().frame(maxWidth: .infinity).padding()
            } else if model.episodes.isEmpty {
                Text("No Episodes").foregroundStyle(.secondary).padding(.horizontal, VisionMetrics.pageMargin)
            } else {
                ScrollViewReader { proxy in
                    ScrollView(.horizontal) {
                        LazyHStack(alignment: .top, spacing: VisionMetrics.tileGap) {
                            ForEach(Array(model.episodes.enumerated()), id: \.element.id) { index, episode in
                                card(episode, at: index)
                            }
                        }
                        .padding(.vertical, 12)
                    }
                    .contentMargins(.horizontal, VisionMetrics.pageMargin, for: .scrollContent)
                    .scrollIndicators(.hidden)
                    .onAppear { arrive(proxy) }
                    .onChange(of: model.episodesSeasonKey) { arrive(proxy) }
                    .onChange(of: line) { flow.show(line, reduceMotion: reduceMotion) }
                }
            }
        }
    }

    private func card(_ episode: MediaItem, at index: Int) -> some View {
        // The flow's own line while it shows these episodes: its front belongs to it.
        let flowing = flow.line?.ids == line.ids
        let shown = flowing ? flow.line ?? line : line
        let marked = focused == episode.id || pointed == episode.id
        return VStack(alignment: .leading, spacing: 0) {
            Color.clear
                .frame(width: cardWidth, height: VisionSeasonLine.height)
                .overlay {
                    if shown.points.indices.contains(index) {
                        VisionSeasonStretchView(line: shown, index: index, travel: flowing ? flow.travel : nil,
                                                front: flow.front, marked: marked)
                    }
                }
            VisionEpisodeCard(episode: episode, point: shown.points.indices.contains(index) ? shown.points[index] : .init(),
                              width: cardWidth, marked: marked)
                .focused($focused, equals: episode.id)
                .onHover { inside in
                    if inside { pointed = episode.id } else if pointed == episode.id { pointed = nil }
                }
        }
        .id(episode.id)
    }

    /// The line draws in and the rail rests where the Apple TV's does.
    private func arrive(_ proxy: ScrollViewProxy) {
        let line = line
        flow.show(line, reduceMotion: reduceMotion)
        if line.ids.indices.contains(line.leadingIndex) { proxy.scrollTo(line.ids[line.leadingIndex], anchor: .leading) }
    }

    @ViewBuilder
    private var picker: some View {
        if model.seasons.count > 1 {
            Picker("Season", selection: $model.seasonKey) {
                ForEach(model.seasons) { Text(verbatim: label($0)).tag(Optional($0.ref)) }
            }
            .pickerStyle(.menu)
            .fixedSize()
        } else {
            Text(verbatim: model.currentSeason.map(label) ?? String(localized: "Episodes")).font(.title2.bold())
                .accessibilityAddTraits(.isHeader)
        }
    }

    private func label(_ season: MediaItem) -> String {
        guard let index = season.seasonNumber else { return season.displayTitle }
        return index == 0 ? String(localized: "Specials") : String(localized: "Season \(index)")
    }
}

/// One episode: the picture, whole, with a tick once it is watched and a play mark on the one to
/// watch next; under it the number and the name, which brighten while the card is in focus or under
/// the pointer (the Apple TV's `RemediaEpisodeCardCell`). Its progress is on the season line over it.
struct VisionEpisodeCard: View {
    let episode: MediaItem
    let point: RemediaSeasonProgress.Point
    let width: CGFloat
    var marked = false
    @Environment(\.visionActions) private var actions
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var title: String { episode.episodeNumber.map { "\($0). \(episode.displayTitle)" } ?? episode.displayTitle }
    private var detail: String? { episode.timeLeftText ?? episode.runtimeText }

    var body: some View {
        // A server the gate refuses opens the episode's page instead.
        Button { IOSPlaybackGate.canPlay(episode.ref) ? actions.playNow(episode) : actions.open(episode) } label: {
            VStack(alignment: .leading, spacing: 8) {
                VisionItemArtwork(item: episode, kind: .thumb, width: width, aspectRatio: 16 / 9)
                    .frame(width: width, height: width * 9 / 16)
                    .overlay(alignment: .topTrailing) {
                        if point.isWatched { mark("checkmark") } else if point.isNext { mark("play.fill") }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                Text(verbatim: title).font(.callout.weight(.semibold)).lineLimit(1)
                    .opacity(marked ? 1 : 0.75)
                    .animation(VisionSeasonLine.mark(reduced: reduceMotion), value: marked)
                if let detail { Text(verbatim: detail).font(.caption).foregroundStyle(.secondary) }
            }
            .frame(width: width, alignment: .leading)
        }
        .buttonStyle(.plain)
        .contentShape(.hoverEffect, RoundedRectangle(cornerRadius: 14, style: .continuous))
        .hoverEffect()
        .contextMenu { VisionItemMenu(item: episode) }
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel([point.isNext ? String(localized: "Up Next") : nil, title, detail].compactMap { $0 }.joined(separator: ", "))
        .accessibilityValue(episode.watchStateDescription)
    }

    /// The marks stand on the bare picture, so their discs are dark enough for a white symbol.
    private func mark(_ symbol: String) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 14, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: 30, height: 30)
            .background(.black.opacity(0.55), in: Circle())
            .padding(10)
    }
}

/// Cast & Crew: the cast, a divider, then the crew; twelve people at most. At the heading's end,
/// where the profile watching has seen the person under the pointer or in focus (`VisionCastSeenModel`).
struct VisionCastAndCrew: View {
    let detail: MediaItemDetail
    let title: MediaItem
    @EnvironmentObject private var browse: BrowseStore
    @Environment(\.visionOpen) private var open
    @StateObject private var seen = VisionCastSeenModel()
    @FocusState private var focused: String?

    private var providerID: String { title.ref.providerID }

    var body: some View {
        let credits = VisionDetailRules.credits(of: detail)
        if !(credits.cast + credits.crew).isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .bottom) {
                    Text("Cast & Crew").font(.title2.bold()).accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 24)
                    VisionCastSeenLine(model: seen)
                }
                .frame(minHeight: 99, alignment: .bottom)
                .padding(.horizontal, VisionMetrics.pageMargin)
                .onAppear { seen.show(title: title) }
                .onChange(of: title.ref) { seen.show(title: title) }
                .onChange(of: focused) { _, id in
                    if let id, let person = (credits.cast + credits.crew).first(where: { $0.id == id }) { seen.follow(person) }
                }
                ScrollView(.horizontal) {
                    LazyHStack(alignment: .top, spacing: VisionMetrics.tileGap) {
                        ForEach(credits.cast) { person($0, role: $0.role) }
                        if !credits.cast.isEmpty, !credits.crew.isEmpty {
                            Rectangle().fill(.white.opacity(0.4)).frame(width: 3, height: 130).padding(.horizontal, 20)
                                .accessibilityHidden(true)
                        }
                        ForEach(credits.crew) { person($0, role: $0.role ?? String(localized: "Director")) }
                    }
                    .padding(.vertical, 12)
                }
                .contentMargins(.horizontal, VisionMetrics.pageMargin, for: .scrollContent)
                .scrollIndicators(.hidden)
            }
        }
    }

    private func person(_ person: MediaPerson, role: String?) -> some View {
        Button { open(.person(person, providerID: providerID)) } label: {
            VStack(spacing: 8) {
                VisionImage(url: browse.imageURL(person.imageURL, providerID: providerID, width: 240, height: 240))
                    .overlay { if person.imageURL == nil { Image(systemName: "person.fill").font(.title).foregroundStyle(.secondary) } }
                    .frame(width: 120, height: 120)
                    .clipShape(Circle())
                Text(verbatim: person.name).font(.caption.weight(.semibold)).lineLimit(1)
                if let role { Text(verbatim: role).font(.caption2).foregroundStyle(.secondary).lineLimit(1) }
            }
            .frame(width: 140)
        }
        .buttonStyle(.plain)
        .contentShape(.hoverEffect, Circle())
        .hoverEffect()
        .focused($focused, equals: person.id)
        // A pointer that leaves a person empties the line, unless it has moved on to another already.
        .onHover { inside in
            if inside { seen.follow(person) } else if seen.wanted?.id == person.id { seen.follow(nil) }
        }
        // The eyes give no hover, and a pinch opens the person: the menu and VoiceOver ask for the line.
        .contextMenu {
            Button("Where You've Seen Them", systemImage: "eye") { seen.follow(person) }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAction(named: Text("Where You've Seen Them")) { seen.follow(person) }
    }
}

/// Information, Languages and Accessibility, in three columns at the foot of a title's page
/// (`RemediaInfoColumns`), on a faint band as the Apple TV draws it.
struct VisionInfoColumns: View {
    let detail: MediaItemDetail

    var body: some View {
        HStack(alignment: .top, spacing: 48) {
            ForEach(RemediaInfoColumns.columns(of: detail), id: \.title) { column in
                VStack(alignment: .leading, spacing: 14) {
                    Text(verbatim: column.title).font(.title3.bold()).foregroundStyle(.secondary)
                        .accessibilityAddTraits(.isHeader)
                    ForEach(Array(column.rows.enumerated()), id: \.offset) { _, row in
                        VStack(alignment: .leading, spacing: 1) {
                            if !row.label.isEmpty { Text(verbatim: row.label).foregroundStyle(.tertiary) }
                            Text(verbatim: row.value).foregroundStyle(.secondary)
                        }
                        .font(.callout.weight(.medium))
                        .accessibilityElement(children: .combine)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)
            }
        }
        .padding(.horizontal, VisionMetrics.pageMargin)
        .padding(.vertical, 32)
        .background(.black.opacity(0.2))
    }
}

/// Trailers, or Extras: a row of 16:9 tiles, four across, each its title and length under it.
/// Select plays the extra; a YouTube trailer asks first, then opens YouTube.
struct VisionExtrasRow: View {
    let title: String
    let extras: [MediaItemDetail.Extra]
    @ObservedObject var model: VisionDetailModel
    let width: CGFloat
    @EnvironmentObject private var browse: BrowseStore
    @Environment(\.visionActions) private var actions
    @Environment(\.openURL) private var openURL
    @State private var youTubeID: String?
    @State private var preparing: String?

    private var cardWidth: CGFloat {
        VisionDetailRules.cardWidth(across: VisionDetailRules.extrasAcross, pageWidth: width,
                                    margin: VisionMetrics.pageMargin, gap: VisionMetrics.tileGap)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(verbatim: title).font(.title2.bold()).padding(.horizontal, VisionMetrics.pageMargin)
                .accessibilityAddTraits(.isHeader)
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: VisionMetrics.tileGap) {
                    ForEach(extras) { tile($0) }
                }
                .padding(.vertical, 12)
            }
            .contentMargins(.horizontal, VisionMetrics.pageMargin, for: .scrollContent)
            .scrollIndicators(.hidden)
        }
        .confirmationDialog(String(localized: "Open in YouTube"), isPresented: Binding(
            get: { youTubeID != nil }, set: { if !$0 { youTubeID = nil } }), titleVisibility: .visible) {
            Button(String(localized: "Open in YouTube")) { youTubeID.map(openYouTube) }
            Button(String(localized: "Cancel"), role: .cancel) {}
        } message: {
            Text("This trailer plays in the YouTube app.")
        }
    }

    private func tile(_ extra: MediaItemDetail.Extra) -> some View {
        Button { tapped(extra) } label: {
            VStack(alignment: .leading, spacing: 8) {
                VisionImage(url: browse.imageURL(extra.thumbnailURL, providerID: extra.providerID,
                                                 width: Int(cardWidth * 2), height: Int(cardWidth * 2 * 9 / 16)))
                    .frame(width: cardWidth, height: cardWidth * 9 / 16)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay { if preparing == extra.id { ProgressView() } }
                Text(verbatim: extra.title).font(.callout.weight(.semibold)).lineLimit(1)
                if let time = VisionDetailRules.extraTime(extra) {
                    Label(time, systemImage: "play.fill").font(.caption).foregroundStyle(.secondary)
                }
            }
            .frame(width: cardWidth, alignment: .leading)
        }
        .buttonStyle(.plain)
        .contentShape(.hoverEffect, RoundedRectangle(cornerRadius: 14, style: .continuous))
        .hoverEffect()
        .accessibilityElement(children: .combine)
    }

    private func tapped(_ extra: MediaItemDetail.Extra) {
        if let id = VisionDetailRules.youTubeID(of: extra) { youTubeID = id; return }
        guard preparing == nil else { return }
        preparing = extra.id
        Task {
            defer { preparing = nil }
            if let item = await model.playable(extra) { actions.playNow(item) }
        }
    }

    /// The YouTube app, else the trailer on the web.
    private func openYouTube(_ videoID: String) {
        guard let app = YouTubeTrailer.appURL(videoID: videoID) else { return }
        openURL(app) { opened in
            if !opened, let web = YouTubeTrailer.webURL(videoID: videoID) { openURL(web) }
        }
    }
}

/// Related, last under a title: the collections it is in first, a divider, then the other titles,
/// each with the reason it is there.
struct VisionRelatedRail: View {
    @ObservedObject var model: VisionDetailModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Related").font(.title2.bold()).padding(.horizontal, VisionMetrics.pageMargin).accessibilityAddTraits(.isHeader)
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: VisionMetrics.tileGap) {
                    ForEach(Array(model.related.enumerated()), id: \.element.id) { index, item in
                        if index == model.dividerPlace {
                            Rectangle().fill(.white.opacity(0.4)).frame(width: 2, height: 200).padding(.horizontal, 12)
                                .accessibilityHidden(true)
                        }
                        VStack(alignment: .leading, spacing: 6) {
                            VisionTileButton(item: item) { VisionPosterCard(item: item, width: VisionMetrics.posterWidth) }
                            if let reason = model.reasons[item.ref] {
                                Text(reason.text).font(.caption2).foregroundStyle(.secondary).lineLimit(2)
                                    .frame(width: VisionMetrics.posterWidth, alignment: .leading)
                            }
                        }
                    }
                }
                .padding(.vertical, 12)
            }
            .contentMargins(.horizontal, VisionMetrics.pageMargin, for: .scrollContent)
            .scrollIndicators(.hidden)
        }
    }
}
