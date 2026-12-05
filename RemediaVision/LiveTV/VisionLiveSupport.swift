// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import SwiftUI

// Live TV's pieces shared by the Guide, the programme sheet, the recordings and the player:
// adapted from the Mac's Live TV support for look and pinch.

/// A channel's logo as it came, on a tile chosen from the logo itself (`RemediaLogoTile`): pearl
/// behind dark ink, charcoal behind light ink, mid grey behind both, and none for a badge that is its
/// own ground. Shown once its tile is chosen, so a logo never changes ground after it appears.
struct VisionLiveLogo: View {
    let url: URL?
    @State private var shown: (image: UIImage, tile: RemediaLogoTile)?

    init(url: URL?) {
        self.url = url
        let image = url.flatMap(VisionArtworkCache.shared.cachedImage(for:))
        _shown = State(initialValue: image.flatMap { image in VisionLiveGuide.keptTile(for: image).map { (image, $0) } })
    }

    var body: some View {
        ZStack {
            if let shown {
                if let grey = shown.tile.grey {
                    RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color(white: grey))
                    Image(uiImage: shown.image).resizable().scaledToFit().scaleEffect(VisionLiveGuide.logoFit)
                } else {
                    Image(uiImage: shown.image).resizable().scaledToFit()
                }
            }
        }
        .accessibilityHidden(true)
        .task(id: url) {
            guard let url else { shown = nil; return }
            let image: UIImage? = if let cached = VisionArtworkCache.shared.cachedImage(for: url) {
                cached
            } else {
                await VisionArtworkCache.shared.image(for: url)
            }
            guard let image else { shown = nil; return }
            let tile = await VisionLiveGuide.tile(for: image)
            guard !Task.isCancelled else { return }
            shown = (image, tile)
        }
    }
}

extension RemediaLogoTile {
    /// The tile's grey, or nil where the logo is its own ground.
    var grey: Double? {
        switch self {
        case .pearl: Self.pearlGrey
        case .charcoal: Self.charcoalGrey
        case .mid: Self.midGrey
        case .own: nil
        }
    }
}

extension VisionLiveGuide {
    /// How large a logo is drawn on its tile, so ink that fills the picture is not at the tile's edge.
    static let logoFit: CGFloat = 0.885

    /// Each picture's tile, kept with the picture: a picture the artwork cache reads anew is chosen anew.
    nonisolated(unsafe) private static let tiles = NSCache<UIImage, NSNumber>()

    /// The tile chosen for `image`, once one has been.
    nonisolated static func keptTile(for image: UIImage) -> RemediaLogoTile? {
        tiles.object(forKey: image).flatMap { RemediaLogoTile(rawValue: $0.intValue) }
    }

    /// The tile for `image`: kept, or chosen off the main thread and kept.
    @concurrent
    nonisolated static func tile(for image: UIImage) async -> RemediaLogoTile {
        if let kept = keptTile(for: image) { return kept }
        let tile = image.cgImage.map(RemediaLogoTile.tile(for:)) ?? .own
        tiles.setObject(NSNumber(value: tile.rawValue), forKey: image)
        return tile
    }
}

/// A programme's wide art: declared, or its icon once measured wide.
struct VisionLiveWideArt: ViewModifier {
    let program: UnifiedProgram?
    @Binding var url: URL?

    func body(content: Content) -> some View {
        content.task(id: program?.id) {
            url = EPGImageClassifier.shared.wideArt(for: program)
            guard url == nil, let icon = program?.iconURL else { return }
            let kind = await EPGImageClassifier.shared.classify(icon) {
                await VisionArtworkCache.shared.image(for: icon)?.size
            }
            if kind == .landscape, !Task.isCancelled { url = icon }
        }
    }
}

// MARK: - Recording

extension View {
    /// The record choices dialog and the failure alert for `recorder`.
    func visionLiveRecorder(_ recorder: LiveRecorder) -> some View {
        modifier(VisionLiveRecorderPresenter(recorder: recorder))
    }
}

private struct VisionLiveRecorderPresenter: ViewModifier {
    @ObservedObject var recorder: LiveRecorder

    func body(content: Content) -> some View {
        content
            .confirmationDialog(
                recorder.offer.map { String(localized: "Record \($0.program.displayTitle)") } ?? "",
                isPresented: Binding(get: { recorder.offer != nil }, set: { if !$0 { recorder.offer = nil } }),
                titleVisibility: .visible,
                presenting: recorder.offer
            ) { offer in
                ForEach(offer.options) { option in
                    Button(option.title) { recorder.record(option, offer: offer) }
                }
            }
            .alert(
                recorder.failure?.title ?? "",
                isPresented: Binding(get: { recorder.failure != nil }, set: { if !$0 { recorder.failure = nil } }),
                presenting: recorder.failure
            ) { _ in
                Button("OK", role: .cancel) {}
            } message: { failure in
                Text(failure.message)
            }
    }
}

/// `LiveMenu.sections` as a long-press menu.
struct VisionLiveMenuContent: View {
    let sections: [[LiveMenuAction]]

    var body: some View {
        ForEach(sections.indices, id: \.self) { index in
            Section {
                ForEach(sections[index]) { action in
                    Button(role: action.isDestructive ? .destructive : nil, action: action.perform) {
                        Label(action.title, systemImage: action.systemImage)
                    }
                }
            }
        }
    }
}

/// The record button of a programme: Record, or a menu to stop or cancel what is set.
struct VisionLiveRecordControl: View {
    let channel: UnifiedChannel
    let program: UnifiedProgram
    @ObservedObject var recorder: LiveRecorder
    @ObservedObject private var store = LiveTVDataStore.shared

    var body: some View {
        if program.endTime > Date(), store.canRecord(channel) {
            if let recording = store.activeRecording(for: program) {
                Menu {
                    Button(recording.status == .recording ? String(localized: "Stop Recording") : String(localized: "Cancel Recording"),
                           systemImage: "stop.circle", role: .destructive) { recorder.cancel(recording) }
                    if recording.ruleIsSeries {
                        Button("Cancel Series", systemImage: "square.stack.3d.up.slash", role: .destructive) {
                            recorder.cancelSeries(of: recording)
                        }
                    }
                } label: {
                    Label(recording.status == .recording ? String(localized: "Recording") : String(localized: "Scheduled"), systemImage: "record.circle.fill")
                        .frame(maxWidth: .infinity)
                }
                .tint(.red)
            } else {
                Button { recorder.offerRecording(program, on: channel) } label: {
                    Label("Record", systemImage: "record.circle").frame(maxWidth: .infinity)
                }
                .disabled(recorder.isLoadingOptions)
            }
        }
    }
}

// MARK: - Programme sheet

/// What a programme is, with Watch, Record and Favorite. The presenter plays once the sheet is gone.
struct VisionLiveProgrammeSheet: View {
    let selection: LiveProgrammeSelection
    let onWatch: (UnifiedChannel) -> Void
    @ObservedObject private var store = LiveTVDataStore.shared
    @StateObject private var recorder = LiveRecorder()
    @Environment(\.dismiss) private var dismiss
    @State private var wideArt: URL?

    private var channel: UnifiedChannel { selection.channel }
    private var program: UnifiedProgram? { selection.program }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if let url = wideArt ?? program?.posterURL {
                    VisionImage(url: url)
                        .aspectRatio(16 / 9, contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                }
                header
                actions
                if let description = program?.description, !description.isEmpty {
                    Text(description).foregroundStyle(.secondary)
                }
            }
            .padding(32)
        }
        .frame(width: 620, height: 640)
        .overlay(alignment: .topTrailing) {
            Button { dismiss() } label: { Image(systemName: "xmark") }
                .buttonBorderShape(.circle)
                .padding(20)
                .accessibilityLabel("Close")
        }
        .modifier(VisionLiveWideArt(program: program, url: $wideArt))
        .visionLiveRecorder(recorder)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                VisionLiveLogo(url: channel.logoURL).frame(width: 52, height: 30)
                Text(channel.numberAndName).font(.headline).foregroundStyle(.secondary)
            }
            Text(program?.displayTitle ?? channel.name).font(.largeTitle.bold())
            if let subtitle = program?.subtitle, !subtitle.isEmpty, subtitle != program?.title {
                Text(subtitle).font(.title3)
            }
            if let program {
                Text(VisionLiveGuide.details(program)).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var actions: some View {
        let airing = program?.isCurrentlyAiring ?? true
        let isFavorite = store.isFavorite(channel)
        return VStack(spacing: 12) {
            Button {
                onWatch(channel)
                dismiss()
            } label: {
                Label(airing ? String(localized: "Watch") : String(localized: "Watch \(channel.name) Live"), systemImage: "play.fill")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            HStack(spacing: 12) {
                if let program { VisionLiveRecordControl(channel: channel, program: program, recorder: recorder) }
                Button { store.toggleFavorite(channel) } label: {
                    Label(isFavorite ? String(localized: "Favorite") : String(localized: "Add to Favorites"), systemImage: isFavorite ? "star.fill" : "star")
                        .frame(maxWidth: .infinity)
                }
                .accessibilityLabel(isFavorite ? String(localized: "Remove from Favorites") : String(localized: "Add to Favorites"))
            }
        }
        .controlSize(.large)
    }
}

extension VisionLiveGuide {
    /// The day when not today, the times, the episode, the year and the rating.
    static func details(_ program: UnifiedProgram) -> String {
        var parts = [program.timeRange]
        if !Calendar.current.isDateInToday(program.startTime) {
            parts.insert(program.startTime.formatted(.dateTime.weekday(.wide)), at: 0)
        }
        if let episode = program.episodeNumber, !episode.isEmpty { parts.append(episode) }
        if let year = program.year { parts.append(String(year)) }
        if let rating = program.contentRating, !rating.isEmpty { parts.append(rating) }
        return parts.joined(separator: " · ")
    }
}

// MARK: - Recordings

/// What is scheduled or recording now, and the series rules behind them, across every source that
/// records. A finished recording is deleted on the server that made it: this page offers no delete.
struct VisionLiveRecordingsView: View {
    @ObservedObject private var store = LiveTVDataStore.shared
    @StateObject private var recorder = LiveRecorder()
    @State private var rules: [LiveTVRecordingRule] = []
    @State private var isLoading = true

    private var upcoming: [LiveTVScheduledRecording] {
        store.scheduledRecordings
            .filter { $0.status == .scheduled || $0.status == .recording }
            .sorted { $0.startTime < $1.startTime }
    }

    var body: some View {
        List {
            Section("Upcoming") {
                if upcoming.isEmpty, !isLoading {
                    Text("Nothing is scheduled. Long-press a programme in the Guide to record it.")
                        .foregroundStyle(.secondary)
                }
                ForEach(upcoming) { recording in
                    row(recording)
                        .contextMenu {
                            Button(recording.status == .recording ? String(localized: "Stop Recording") : String(localized: "Cancel Recording"),
                                   systemImage: "stop.circle", role: .destructive) { recorder.cancel(recording) }
                            if recording.ruleIsSeries {
                                Button("Cancel Series", systemImage: "square.stack.3d.up.slash", role: .destructive) {
                                    recorder.cancelSeries(of: recording)
                                }
                            }
                        }
                }
            }
            if !rules.isEmpty {
                Section("Series and Rules") {
                    ForEach(rules) { rule in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(rule.title)
                            if let detail = rule.detail, !detail.isEmpty {
                                Text(detail).font(.subheadline).foregroundStyle(.secondary)
                            }
                        }
                        .contextMenu {
                            Button("Delete Rule", systemImage: "trash", role: .destructive) {
                                recorder.delete(rule) { Task { await reload() } }
                            }
                        }
                    }
                }
            }
        }
        .overlay {
            if isLoading, upcoming.isEmpty, rules.isEmpty { ProgressView() }
        }
        .navigationTitle("Recordings")
        .refreshable { await reload() }
        .task { await reload() }
        .onChange(of: store.scheduledRecordings) { Task { rules = await store.recordingRules() } }
        .visionLiveRecorder(recorder)
    }

    private func reload() async {
        await store.refreshScheduledRecordings()
        rules = await store.recordingRules()
        isLoading = false
    }

    private func row(_ recording: LiveTVScheduledRecording) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(recording.title)
                if let subtitle = recording.subtitle, !subtitle.isEmpty { Text(subtitle).font(.subheadline) }
                Text(detail(recording)).font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            if recording.status == .recording {
                Label("REC", systemImage: "record.circle.fill")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.red)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityValue(recording.status == .recording ? String(localized: "Recording now") : "")
    }

    private func detail(_ recording: LiveTVScheduledRecording) -> String {
        let day = Calendar.current.isDateInToday(recording.startTime)
            ? String(localized: "Today")
            : recording.startTime.formatted(.dateTime.weekday(.wide).month().day())
        let time = Date.FormatStyle.dateTime.hour().minute()
        let range = String(localized: "\(recording.startTime.formatted(time)) to \(recording.endTime.formatted(time))")
        return [day, range, recording.channelName].compactMap { $0 }.joined(separator: " · ")
    }
}
