// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import MediaPlayer
import UIKit

/// What the system's remote commands ask the player to do.
enum VisionRemoteCommand: Equatable, Sendable {
    case play
    case pause
    case togglePlayPause
    case skip(Double)
    case seek(Double)
    /// Channel Up (1) or Down (-1), from next and previous track, for Live TV.
    case channel(Int)
}

/// The system Now Playing card and its remote commands, for the one session the controller holds.
/// The only owner: the engine's own Now Playing session stays off.
@MainActor
final class VisionNowPlaying {
    struct Item: Equatable {
        var title: String
        /// The show for an episode, the year for a film, the channel for a programme.
        var artist: String?
        /// "S2, E5" for an episode.
        var album: String?
        var artworkURL: URL?
        var isLive: Bool
    }

    /// Everything the card shows at one moment; the system runs the clock on between updates.
    struct State: Equatable {
        var item: Item
        var elapsed: Double
        var duration: Double
        var isPlaying: Bool
    }

    static func item(_ title: TitleMetadata, artworkURL: URL?) -> Item {
        if title.type == "episode" {
            return Item(title: title.displayTitle, artist: title.grandparentTitle, album: title.episodeCode,
                        artworkURL: artworkURL, isLive: false)
        }
        return Item(title: title.displayTitle, artist: title.year.map(String.init), album: nil,
                    artworkURL: artworkURL, isLive: false)
    }

    static func item(channel: UnifiedChannel, programme: UnifiedProgram?) -> Item {
        Item(title: programme?.displayTitle ?? channel.name, artist: programme == nil ? nil : channel.name,
             album: nil, artworkURL: channel.logoURL, isLive: true)
    }

    /// The info dictionary for `state`. A live stream has no duration or elapsed time: the
    /// system draws a live indicator instead of a scrubber.
    static func info(_ state: State, artwork: MPMediaItemArtwork? = nil) -> [String: Any] {
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: state.item.title,
            MPNowPlayingInfoPropertyIsLiveStream: state.item.isLive,
            MPNowPlayingInfoPropertyPlaybackRate: state.isPlaying ? 1.0 : 0.0,
            MPNowPlayingInfoPropertyDefaultPlaybackRate: 1.0,
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.video.rawValue,
        ]
        if let artist = state.item.artist { info[MPMediaItemPropertyArtist] = artist }
        if let album = state.item.album { info[MPMediaItemPropertyAlbumTitle] = album }
        if let artwork { info[MPMediaItemPropertyArtwork] = artwork }
        if !state.item.isLive, state.duration > 0 {
            info[MPMediaItemPropertyPlaybackDuration] = state.duration
            info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = state.elapsed
        }
        return info
    }

    /// Now Playing's picture of `image`. MediaPlayer asks it for the picture on a queue of its own,
    /// so the handler is made outside the main actor and touches nothing but the image.
    nonisolated static func artwork(_ image: UIImage) -> MPMediaItemArtwork {
        MPMediaItemArtwork(boundsSize: image.size) { _ in image }
    }

    /// Runs `body` on the main actor: in place on the main thread, else on the next turn there.
    /// A command handler MediaPlayer calls on another thread then never traps.
    nonisolated static func onMain(_ body: @escaping @MainActor @Sendable () -> Void) {
        if Thread.isMainThread {
            MainActor.assumeIsolated(body)
        } else {
            Task { @MainActor in body() }
        }
    }

    private(set) var state: State?
    private var artwork: MPMediaItemArtwork?
    private var artworkURL: URL?
    private var artworkTask: Task<Void, Never>?
    private var targets: [(MPRemoteCommand, Any)] = []
    private var handle: (@MainActor @Sendable (VisionRemoteCommand) -> Void)?

    /// Registers the commands, each handed to `handle`. Live TV gets no position command.
    func start(live: Bool, skipBack: Double, skipForward: Double,
               handle: @escaping @MainActor @Sendable (VisionRemoteCommand) -> Void) {
        stop()
        let center = MPRemoteCommandCenter.shared()
        center.skipBackwardCommand.preferredIntervals = [NSNumber(value: skipBack)]
        center.skipForwardCommand.preferredIntervals = [NSNumber(value: skipForward)]
        add(center.playCommand) { _ in .play }
        add(center.pauseCommand) { _ in .pause }
        add(center.togglePlayPauseCommand) { _ in .togglePlayPause }
        add(center.skipBackwardCommand) { _ in .skip(-skipBack) }
        add(center.skipForwardCommand) { _ in .skip(skipForward) }
        if live {
            add(center.nextTrackCommand) { _ in .channel(1) }
            add(center.previousTrackCommand) { _ in .channel(-1) }
        } else {
            add(center.changePlaybackPositionCommand) { event in
                (event as? MPChangePlaybackPositionCommandEvent).map { .seek($0.positionTime) }
            }
        }
        self.handle = handle
    }

    /// Writes the card; a new artwork URL loads its picture and adds it.
    func update(_ newState: State) {
        guard handle != nil else { return }
        state = newState
        if newState.item.artworkURL != artworkURL {
            artworkURL = newState.item.artworkURL
            artwork = nil
            loadArtwork(newState.item.artworkURL)
        }
        publish()
    }

    /// Clears the card and removes every command.
    func stop() {
        artworkTask?.cancel()
        artworkTask = nil
        artwork = nil
        artworkURL = nil
        state = nil
        handle = nil
        for (command, target) in targets {
            command.removeTarget(target)
            command.isEnabled = false
        }
        targets = []
        MPRemoteCommandCenter.shared().changePlaybackPositionCommand.isEnabled = false
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        MPNowPlayingInfoCenter.default().playbackState = .stopped
    }

    private func publish() {
        guard let state else { return }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = Self.info(state, artwork: artwork)
        MPNowPlayingInfoCenter.default().playbackState = state.isPlaying ? .playing : .paused
    }

    private func loadArtwork(_ url: URL?) {
        artworkTask?.cancel()
        guard let url else { return }
        artworkTask = Task { [weak self] in
            guard let image = await VisionArtworkCache.shared.image(for: url), !Task.isCancelled,
                  let self, self.artworkURL == url else { return }
            self.artwork = Self.artwork(image)
            self.publish()
        }
    }

    /// The handler is `@Sendable`, so it is not the main actor's: it reads the event where
    /// MediaPlayer calls it and hands the command to the main actor.
    private func add(_ command: MPRemoteCommand,
                     _ read: @escaping @Sendable (MPRemoteCommandEvent) -> VisionRemoteCommand?) {
        command.isEnabled = true
        let target = command.addTarget { @Sendable [weak self] event in
            guard let action = read(event) else { return .commandFailed }
            Self.onMain { self?.handle?(action) }
            return .success
        }
        targets.append((command, target))
    }
}
