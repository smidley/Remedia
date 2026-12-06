// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import SwiftUI

/// One track of the Audio or Subtitles panel: its id for the session, and what its row says.
struct VisionTrackChoice: Identifiable, Equatable {
    let id: Int
    let row: RemediaTrackRow

    static func audio(_ tracks: [MediaTrack]) -> [VisionTrackChoice] {
        zip(tracks, RemediaTrackRow.audio(tracks)).map { VisionTrackChoice(id: $0.id, row: $1) }
    }

    static func subtitles(_ tracks: [MediaTrack]) -> [VisionTrackChoice] {
        zip(tracks, RemediaTrackRow.subtitles(tracks)).map { VisionTrackChoice(id: $0.id, row: $1) }
    }
}

/// What the player's Audio and Subtitles panels read and set: a title's or a channel's.
@MainActor
protocol VisionTrackSession: ObservableObject {
    var player: AetherPlayer { get }
    var audioChoices: [VisionTrackChoice] { get }
    var subtitleChoices: [VisionTrackChoice] { get }
    var selectedAudioID: Int? { get }
    var selectedSubtitleID: Int? { get }
    func selectAudio(_ id: Int)
    func selectSubtitle(_ id: Int?)
    /// Where the subtitle Delay is kept: per title or per channel, as on the Apple TV.
    var subtitleDelayKey: String { get }
    /// Search for Subtitles is offered (the server's rights and providers decide).
    var subtitleSearchAvailable: Bool { get }
    func makeSubtitleSearch() -> SubtitleSearchModel?
}

extension VisionTrackSession {
    var subtitleSearchAvailable: Bool { false }
    func makeSubtitleSearch() -> SubtitleSearchModel? { nil }

    /// Steps the Delay by tenths of a second, kept for this title or channel.
    func stepSubtitleDelay(by steps: Int) {
        let value = SubtitleDelay.rounded(player.subtitleDelay + Double(steps) * SubtitleDelay.step)
        player.subtitleDelay = value
        SubtitleDelay.setDelay(value, forKey: subtitleDelayKey)
    }

    /// The Delay this title or channel was left with.
    func loadSubtitleDelay() {
        player.subtitleDelay = SubtitleDelay.delay(forKey: subtitleDelayKey)
    }
}

// MARK: - Buttons

/// Subtitles, Audio and (for a title) Speed, as buttons of the player's controls, each opening its
/// panel in a popover as the Apple TV's rail opens its menus. The controls stay up while one is open.
struct VisionTrackButtons<Session: VisionTrackSession>: View {
    @ObservedObject var session: Session
    @ObservedObject var chrome: VisionChromeTimer
    /// A title's speed; nil on a channel, which has none.
    var speed: VisionPlayback?
    @State private var open: Panel?

    enum Panel: String, Identifiable {
        case subtitles, audio, speed
        var id: Self { self }
    }

    var body: some View {
        Group {
            button(.subtitles, symbol: "captions.bubble", label: String(localized: "Subtitles"))
            button(.audio, symbol: "speaker.wave.2", label: String(localized: "Audio"))
            if speed != nil {
                button(.speed, symbol: "gauge.with.dots.needle.67percent", label: String(localized: "Speed"))
            }
        }
        .onChange(of: open) { _, panel in
            chrome.pause.hold(panel != nil)
            chrome.poke(playing: panel == nil && session.player.state == .playing)
        }
        #if DEBUG
        .task {
            // A walk opens a panel by itself: a simulator cannot be made to tap.
            guard let name = ProcessInfo.processInfo.environment["REMEDIA_VISION_PANE"],
                  let wanted = Panel(rawValue: name) else { return }
            try? await Task.sleep(for: .seconds(1.5))
            open = wanted
        }
        #endif
    }

    private func button(_ panel: Panel, symbol: String, label: String) -> some View {
        Button { open = panel } label: { Image(systemName: symbol) }
            .accessibilityLabel(label)
            .popover(isPresented: Binding(get: { open == panel }, set: { if !$0, open == panel { open = nil } })) {
                switch panel {
                case .subtitles: VisionSubtitlesPanel(session: session, player: session.player) { open = nil }
                case .audio: VisionAudioPanel(session: session, player: session.player) { open = nil }
                case .speed: if let speed { VisionSpeedPanel(session: speed, player: speed.player) { open = nil } }
                }
            }
    }
}

// MARK: - Subtitles

/// Off and the tracks, the system's caption Style, Search for Subtitles, and the Delay and Height
/// steppers: the Apple TV's Subtitles menu.
private struct VisionSubtitlesPanel<Session: VisionTrackSession>: View {
    @ObservedObject var session: Session
    @ObservedObject var player: AetherPlayer
    let close: () -> Void
    /// The global Height, the Apple TV's key.
    @AppStorage(CaptionHeight.key) private var heightUnits = 0
    @State private var styleID = CaptionAppearance.activeStyleID
    @State private var search: SubtitleSearchModel?
    private let styles = CaptionAppearance.styles()

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button {
                        session.selectSubtitle(nil)
                        close()
                    } label: {
                        VisionTrackRowView(row: RemediaTrackRow(language: String(localized: "Off"), says: [], format: []),
                                           selected: session.selectedSubtitleID == nil)
                    }
                    ForEach(session.subtitleChoices) { choice in
                        Button {
                            session.selectSubtitle(choice.id)
                            close()
                        } label: {
                            VisionTrackRowView(row: choice.row, selected: choice.id == session.selectedSubtitleID)
                        }
                    }
                }
                if styles.count > 1 || session.subtitleSearchAvailable {
                    Section {
                        if styles.count > 1 {
                            // The system's caption styles, set system-wide as Settings does.
                            Picker("Style", selection: Binding(get: { styleID }, set: {
                                styleID = $0
                                CaptionAppearance.activeStyleID = $0
                            })) {
                                ForEach(styles, id: \.id) { Text($0.name).tag($0.id) }
                            }
                        }
                        if session.subtitleSearchAvailable {
                            Button("Search for Subtitles") { search = session.makeSubtitleSearch() }
                        }
                    }
                }
                Section {
                    Stepper {
                        LabeledContent("Delay", value: SubtitleDelay.formatted(player.subtitleDelay))
                    } onIncrement: {
                        session.stepSubtitleDelay(by: 1)
                    } onDecrement: {
                        session.stepSubtitleDelay(by: -1)
                    }
                    Stepper {
                        LabeledContent("Height", value: CaptionHeight.formatted(heightUnits))
                    } onIncrement: {
                        CaptionHeight.step(by: 1)
                    } onDecrement: {
                        CaptionHeight.step(by: -1)
                    }
                }
            }
            .navigationTitle("Subtitles")
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(isPresented: Binding(get: { search != nil }, set: { if !$0 { search = nil } })) {
                if let search { VisionSubtitleSearchList(model: search, close: close) }
            }
        }
        .frame(width: 480, height: min(VisionPaneSize.factCap, 500 + CGFloat(session.subtitleChoices.count) * 84))
    }
}

/// The server's results; a pick downloads it, reloads at the playhead with it on, and closes.
private struct VisionSubtitleSearchList: View {
    @ObservedObject var model: SubtitleSearchModel
    let close: () -> Void

    var body: some View {
        content
            .navigationTitle("Search Results")
            .onAppear { model.start() }
            .onDisappear { model.cancel() }
    }

    @ViewBuilder
    private var content: some View {
        switch model.phase {
        case .searching:
            ProgressView("Searching…").frame(maxWidth: .infinity, maxHeight: .infinity)
        case .downloading:
            ProgressView("Downloading Subtitles…").frame(maxWidth: .infinity, maxHeight: .infinity)
        case .failed:
            ContentUnavailableView("Search Failed", systemImage: "exclamationmark.triangle")
        case .results(let results) where results.isEmpty:
            ContentUnavailableView("No Subtitles Found", systemImage: "captions.bubble")
        case .results(let results):
            List(results) { result in
                Button { model.choose(result, done: close) } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(result.displayTitle).lineLimit(2)
                        if !result.detail.isEmpty {
                            Text(result.detail).font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
    }
}

// MARK: - Audio

/// Enhance Dialogue and Reduce Loud Sounds where the engine plays the sound, the tracks, and the
/// Delay: the Apple TV's audio menu, in its order.
private struct VisionAudioPanel<Session: VisionTrackSession>: View {
    @ObservedObject var session: Session
    @ObservedObject var player: AetherPlayer
    let close: () -> Void
    /// One offset for every title, the Apple TV's key.
    @AppStorage(AudioSync.key) private var syncMs = 0

    var body: some View {
        NavigationStack {
            List {
                if player.canAdjustAudio {
                    Section {
                        Toggle("Enhance Dialogue", isOn: adjustment(\.enhanceDialogue))
                        Toggle("Reduce Loud Sounds", isOn: adjustment(\.reduceLoudSounds))
                    }
                }
                if !session.audioChoices.isEmpty {
                    Section {
                        ForEach(session.audioChoices) { choice in
                            Button {
                                session.selectAudio(choice.id)
                                close()
                            } label: {
                                VisionTrackRowView(row: choice.row, selected: choice.id == session.selectedAudioID)
                            }
                        }
                    } header: {
                        if player.canAdjustAudio { Text("Audio Track") }
                    }
                }
                Section {
                    Stepper {
                        LabeledContent("Delay", value: AudioSync.formatted(max(-AudioSync.maxMs, min(AudioSync.maxMs, syncMs))))
                    } onIncrement: {
                        player.stepAudioDelay(by: 1)
                    } onDecrement: {
                        player.stepAudioDelay(by: -1)
                    }
                }
            }
            .navigationTitle(player.canAdjustAudio ? String(localized: "Audio Adjustments") : String(localized: "Audio Track"))
            .navigationBarTitleDisplayMode(.inline)
        }
        .frame(width: 480, height: min(VisionPaneSize.factCap,
                                        (player.canAdjustAudio ? 440 : 260) + CGFloat(session.audioChoices.count) * 84))
    }

    private func adjustment(_ path: WritableKeyPath<AetherPlayer.AudioAdjustments, Bool>) -> Binding<Bool> {
        Binding(get: { player.audioAdjustments[keyPath: path] }, set: {
            var adjustments = player.audioAdjustments
            adjustments[keyPath: path] = $0
            player.setAudioAdjustments(adjustments)
        })
    }
}

// MARK: - Speed

private struct VisionSpeedPanel: View {
    @ObservedObject var session: VisionPlayback
    @ObservedObject var player: AetherPlayer
    let close: () -> Void

    var body: some View {
        NavigationStack {
            List(VisionPlayback.speeds, id: \.self) { speed in
                Button {
                    session.setSpeed(speed)
                    close()
                } label: {
                    VisionTrackRowView(row: RemediaTrackRow(language: speed.formatted(.number.precision(.fractionLength(0...2))) + "x",
                                                            says: [], format: []),
                                       selected: speed == player.rate)
                }
            }
            .navigationTitle("Speed")
            .navigationBarTitleDisplayMode(.inline)
        }
        .frame(width: 320, height: 460)
    }
}

// MARK: - A track's row

/// A track in three parts, as the Apple TV's rows: the language in the strongest type, what tells it
/// apart under it, and its format in outlined badges beside the language, or under it where they do
/// not fit. The track in use is ticked.
struct VisionTrackRowView: View {
    let row: RemediaTrackRow
    let selected: Bool

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: "checkmark").font(.callout.weight(.semibold)).opacity(selected ? 1 : 0)
            VStack(alignment: .leading, spacing: 4) {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline) {
                        language
                        Spacer(minLength: 12)
                        badges
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        language
                        badges
                    }
                }
                if let detail = row.detail {
                    Text(detail).font(.subheadline).foregroundStyle(.secondary)
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var language: some View { Text(row.language).font(.headline).lineLimit(1) }

    private var badges: some View {
        HStack(spacing: 6) {
            ForEach(row.format, id: \.self) { word in
                Text(word).font(.caption.weight(.bold)).fixedSize()
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .overlay(RoundedRectangle(cornerRadius: 4).stroke(.secondary))
            }
        }
    }
}
