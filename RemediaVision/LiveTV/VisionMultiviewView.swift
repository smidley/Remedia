// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import SwiftUI

extension VisionMultiview {
    /// The window the grid opens in.
    static let windowID = "multiview"
}

/// Up to four channels in a two-by-two grid. A tap on a tile makes it the one that is heard;
/// long-press removes it. Exit closes the grid, asking first with two channels or more while Confirm
/// Exit Multiview is on. The system's close button cannot be held back: it stops every tile.
struct VisionMultiviewView: View {
    @EnvironmentObject private var multiview: VisionMultiview
    @Environment(\.dismissWindow) private var dismissWindow
    @State private var askingToExit = false

    private let columns = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]

    var body: some View {
        Group {
            if multiview.tiles.isEmpty {
                ContentUnavailableView("No Channels", systemImage: "rectangle.split.2x2",
                                       description: Text("Long-press a channel in the Guide and choose Add to Multiview."))
            } else {
                LazyVGrid(columns: columns, spacing: 12) {
                    ForEach(multiview.tiles) { tile in
                        VisionMultiviewTile(tile: tile, player: tile.player, isHeard: tile.id == multiview.heardID)
                            .onTapGesture { multiview.hear(tile.id) }
                            .contextMenu {
                                Button("Remove", systemImage: "xmark", role: .destructive) { multiview.remove(tile.id) }
                            }
                    }
                }
                .padding(12)
            }
        }
        .toolbar {
            if !multiview.tiles.isEmpty {
                ToolbarItem(placement: .bottomOrnament) {
                    Button("Exit Multiview", systemImage: "xmark") {
                        if multiview.asksBeforeExit { askingToExit = true } else { multiview.closeAll() }
                    }
                }
            }
        }
        .alert("Do you want to exit Multiview?", isPresented: $askingToExit) {
            Button("Cancel", role: .cancel) {}
            Button("Exit") { multiview.closeAll() }
        }
        .onDisappear { multiview.closeAll() }
        // A closed window can end its scene with no onDisappear: its disconnect ends the grid too.
        .background { VisionSceneGoneProbe { _ in multiview.closeAll() } }
        .onChange(of: multiview.tiles.isEmpty) { _, empty in
            if empty { dismissWindow(id: VisionMultiview.windowID) }
        }
    }
}

private struct VisionMultiviewTile: View {
    @ObservedObject var tile: VisionMultiview.Tile
    @ObservedObject var player: AetherPlayer
    let isHeard: Bool
    @ObservedObject private var store = LiveTVDataStore.shared

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: 16, style: .continuous) }

    var body: some View {
        ZStack {
            VisionPlayerSurface(surface: tile.surface)
            if let notice = tile.notice {
                failure(notice)
            } else if case .failed(let message) = player.state {
                failure(message)
            } else if player.state == .loading || player.isBuffering {
                ProgressView()
            }
            VStack {
                Spacer()
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(tile.channel.numberAndName).font(.callout.weight(.semibold))
                        if let programme = store.getCurrentProgram(for: tile.channel) {
                            Text(programme.displayTitle).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .lineLimit(1)
                    Spacer(minLength: 0)
                    Image(systemName: isHeard ? "speaker.wave.2.fill" : "speaker.slash.fill")
                        .foregroundStyle(isHeard ? .primary : .secondary)
                }
                .padding(12)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .padding(10)
            }
        }
        .aspectRatio(16 / 9, contentMode: .fit)
        .clipShape(shape)
        .overlay { if isHeard { shape.strokeBorder(.white.opacity(0.85), lineWidth: 3) } }
        .contentShape(.hoverEffect, shape)
        .hoverEffect(.highlight)
        .accessibilityElement(children: .combine)
        .accessibilityValue(isHeard ? String(localized: "Heard") : String(localized: "Muted"))
        .accessibilityAddTraits(.isButton)
        .task { tile.begin() }
    }

    private func failure(_ message: String) -> some View {
        VStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
            Text(message).font(.caption).multilineTextAlignment(.center)
            Button("Try Again", action: tile.retry)
        }
        .padding(16)
    }
}
