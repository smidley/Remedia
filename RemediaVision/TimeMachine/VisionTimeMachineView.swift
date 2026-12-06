// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import AVFoundation
import SwiftUI

/// A film's cases by decade, as the Time Machine shows them: a decade on a dial, one film a year or every
/// film of the decade, and a line for a film released on this day.
struct VisionTimeMachineView: View {
    let library: MediaLibrary
    @State private var model: VisionTimeMachineModel?
    @State private var server: JellyfinProvider?

    var body: some View {
        Group {
            if let model, let server {
                VisionTimeMachineScreen(model: model, server: server)
            } else {
                ContentUnavailableView("Sign In to Jellyfin", systemImage: "person.crop.circle")
            }
        }
        .navigationTitle("Time Machine")
        .task { make() }
    }

    private func make() {
        guard model == nil, let jellyfin = MediaProviderRegistry.shared.provider(for: library.providerID) as? JellyfinProvider else { return }
        let providerID = library.providerID
        let source = RemediaTimeCatalog(server: jellyfin, visible: [library])
        server = jellyfin
        let machine = VisionTimeMachineModel(
            years: { try await source.years() },
            titles: { try await source.titles(in: $0) },
            today: { await Self.todayLine(source, server: jellyfin) },
            isCurrentUser: { MediaProviderRegistry.shared.provider(for: providerID) as? JellyfinProvider === jellyfin })
        model = machine
        VisionTimeSound.playOnce()
    }

    private static func todayLine(_ source: RemediaTimeCatalog, server: JellyfinProvider) async -> (line: String, fact: String?)? {
        let now = Date()
        guard let movie = try? await RemediaTimeAlmanac.movieToday(source, on: now), let release = movie.releaseDate else { return nil }
        let line = now.formatted(.dateTime.month(.wide).day()) + " · " + movie.title + " (" + release.prefix(4) + ")"
        let dto: JFItem? = try? await server.client.get("Items/\(movie.ref.itemID)")
        return (line, dto.flatMap(RemediaTimeAlmanac.fact))
    }
}

private struct VisionTimeMachineScreen: View {
    @ObservedObject var model: VisionTimeMachineModel
    let server: JellyfinProvider
    @State private var askingYear = false
    @State private var typedYear = ""

    var body: some View {
        VStack(spacing: 28) {
            dial
            Picker("Show", selection: $model.mode) {
                Text("Yearly picks").tag(VisionTimeMachineModel.Mode.yearlyPicks)
                Text("All titles").tag(VisionTimeMachineModel.Mode.allTitles)
            }
            .pickerStyle(.segmented)
            .frame(maxWidth: 420)
            HStack(spacing: 24) {
                Button { Task { await model.step(by: -1) } } label: { Image(systemName: "chevron.left") }
                    .disabled(model.exactYear == nil)
                Button("Go to Year") { askingYear = true }
                Button { Task { await model.step(by: 1) } } label: { Image(systemName: "chevron.right") }
                    .disabled(model.exactYear == nil)
            }
            if let year = model.exactYear { Text(verbatim: String(year)).font(.title.bold()).foregroundStyle(.orange) }
            shelf
            if let today = model.today {
                VStack(spacing: 4) {
                    Text("On this day").font(.caption).foregroundStyle(.secondary)
                    Text(today.line).font(.headline)
                    if let fact = today.fact { Text(fact).font(.callout).foregroundStyle(.secondary) }
                }
            }
        }
        .padding(VisionMetrics.pageMargin)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black.opacity(0.35))
        .task { await model.start() }
        .alert("Go to Year", isPresented: $askingYear) {
            TextField("Year", text: $typedYear).keyboardType(.numberPad)
            Button("Go") { if let year = Int(typedYear) { Task { await model.select(year: year) } }; typedYear = "" }
            Button("Cancel", role: .cancel) { typedYear = "" }
        }
    }

    private var dial: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 32) {
                ForEach(model.decades, id: \.self) { decade in
                    let chosen = decade == model.decade
                    Button { Task { await model.select(decade) } } label: {
                        Text(verbatim: "\(decade)s")
                            .font(chosen ? .largeTitle.bold() : .title3)
                            .foregroundStyle(chosen ? Color.orange : Color.secondary)
                            .padding(.horizontal, 12).padding(.vertical, 8)
                    }
                    .buttonStyle(.plain)
                    .hoverEffect()
                }
            }
            .padding(.horizontal, 8)
        }
        .frame(height: 80)
    }

    @ViewBuilder
    private var shelf: some View {
        if model.failed {
            VisionErrorView(title: "Couldn’t load titles from Jellyfin.", message: "") {
                if let decade = model.decade { await model.select(decade) } else { await model.start() }
            }
        } else if model.isLoading {
            ProgressView().frame(maxHeight: .infinity)
        } else if model.shown.isEmpty {
            ContentUnavailableView("No movies with a release year.", systemImage: "film")
        } else {
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: VisionMetrics.tileGap) {
                    ForEach(model.shown, id: \.id) { title in
                        VisionTimeCase(item: title.item(on: server), year: title.year)
                    }
                }
                .padding(.vertical, 12)
            }
        }
    }
}

/// A poster in a case frame drawn by the format of its release year.
private struct VisionTimeCase: View {
    let item: MediaItem
    let year: Int
    @Environment(\.visionOpen) private var open

    private var format: RemediaCaseFormat { VisionTimeMachineModel.format(forYear: year) }

    var body: some View {
        Button { open(.detail(item)) } label: {
            VStack(spacing: 10) {
                VisionPosterCard(item: item, width: 200, showsCaption: false)
                    .padding(format == .film ? 14 : 8)
                    .background(frame, in: RoundedRectangle(cornerRadius: format == .vhs ? 4 : 12, style: .continuous))
                Text(item.title).font(.callout.weight(.semibold)).lineLimit(1)
                Text(verbatim: "\(year) · \(format.label)").font(.caption).foregroundStyle(.secondary)
            }
            .frame(width: 240)
        }
        .buttonStyle(.plain)
        .hoverEffect()
    }

    private var frame: Color {
        switch format {
        case .film: .black
        case .vhs: Color(white: 0.12)
        case .dvd: Color(white: 0.2)
        case .bluRay: Color(red: 0.1, green: 0.22, blue: 0.4)
        }
    }
}

/// The opening sound, once for each time the screen opens; a test run plays none.
enum VisionTimeSound {
    private static var player: AVAudioPlayer?

    static func playOnce() {
        guard ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil,
              let url = Bundle.main.url(forResource: "RemediaTimeMachineActivate", withExtension: "m4a"),
              let sound = try? AVAudioPlayer(contentsOf: url) else { return }
        // Another app's audio keeps playing: mix with it, as the Apple TV app does, and leave the
        // category so; the player declares its own at its first load.
        let session = AVAudioSession.sharedInstance()
        if session.category == .soloAmbient, session.isOtherAudioPlaying {
            try? session.setCategory(.ambient, mode: .default, options: [])
        }
        player = sound
        sound.play()
    }
}
