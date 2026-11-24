// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaPlaybackLine.swift
//  Remedia
//
//  What the log says of a title that plays, so that a log sent from an Apple TV shows whether
//  the title played as its format. Two lines, written together:
//
//      Playing: matroska; hevc Main 10 10-bit 3840x2160 23.976 fps, Dolby Vision 7 FEL; Apple's
//          player, VideoToolbox HEVC (HW), shown as Profile 8.1 (converted), FEL folded; TV takes
//          Dolby Vision, HDR10, HLG, in HDR, 24 Hz
//      Playing sound 1 of 3: truehd Dolby TrueHD + Dolby Atmos 8 ch 7.1, TRUEHD → FLAC bridge,
//          without its Atmos; out HDMIOutput 8 ch, rendered as surround
//
//  The first is what the engine found in the file, who decodes the picture, what it is shown
//  as, and what the TV takes and is doing. The second is the sound track that plays, how it
//  leaves, and what tvOS says of the sound output. Everything else the log holds about a
//  title's format (`Selected:`, `Session`, the playback history) is the server's word for the
//  file, which is also what the badges show: a wrong badge and a wrong playback read the same.
//
//  They are written about two seconds after a title's first frame, and a line is written again
//  only when it reads differently: the enhancement layer is read after the start, HDR10+ is
//  found in the picture, another sound track is chosen. Two lines and not one, because the log
//  keeps 400 characters of a line, its time among them. No title, file name, address or
//  language is in either. A title that plays as the server's conversion has no such lines:
//  the engine never saw its file.
//

import AVFoundation
import AVKit
import Combine
import UIKit

enum RemediaPlaybackLine {
    /// What the engine says of the title, in its own words (`AetherPlayer.remediaPlaying`).
    struct Engine: Equatable {
        var container: String?
        var videoCodec: String?
        var videoProfile: String?
        var bitDepth: Int?
        var width = 0
        var height = 0
        var frameRate: Double?
        var interlaced = false
        /// The range found in the file: SDR, HDR10, HDR10+, HLG or Dolby Vision.
        var range = "SDR"
        var dolbyVision: Int?
        /// What a Dolby Vision title's base layer is: 1 HDR10, 2 SDR, 4 HLG, 0 none a TV can show.
        var baseLayer: Int?
        /// "FEL" or "MEL", once it has been read from a Profile 7 file.
        var enhancementLayer: String?
        /// Whether this build folds a full enhancement layer into the picture's curves.
        var foldsFEL = false
        var route = ""
        var videoDecoder: String?
        /// What reaches the screen.
        var shown = "SDR"
        /// Profile 7 is being rewritten to Profile 8.1.
        var converted = false
        var displayTakes: [String] = []
        /// The sound track that plays, counted from 1.
        var audioTrack: Int?
        var audioTracks = 0
        var audioCodec: String?
        var audioProfile: String?
        var audioChannels = 0
        var audioLayout: String?
        /// "Atmos" or "DTS:X", when the track carries it.
        var objectAudio: String?
        var audioDelivery = ""
        var audioPipeline: String?
        /// The title was loaded with its sound made again (`RemediaPlaybackRescue`).
        var soundRemade = false
    }

    /// What tvOS says of the TV and of the sound output. Nil is what could not be read.
    struct Outputs: Equatable {
        var matchContent: Bool?
        var inHDR: Bool?
        var hertz: Int?
        /// The kind of each output ("HDMIOutput", "AirPlay"), never its name.
        var ports: [String] = []
        var channels = 0
        var rendering: String?

        static var now: Outputs {
            let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
            var window = scene?.windows.first
            #if targetEnvironment(simulator)
            // The simulator may have no display manager to ask (`DisplayCriteriaManager`).
            if window?.responds(to: Selector(("avDisplayManager"))) != true { window = nil }
            #endif
            let session = AVAudioSession.sharedInstance()
            let rendering: String? = switch session.renderingMode {
            case .notApplicable: nil
            case .monoStereo: "stereo"
            case .surround: "surround"
            case .spatialAudio: "Spatial Audio"
            case .dolbyAudio: "Dolby Audio"
            case .dolbyAtmos: "Dolby Atmos"
            @unknown default: "mode \(session.renderingMode.rawValue)"
            }
            return Outputs(matchContent: window?.avDisplayManager.isDisplayCriteriaMatchingEnabled,
                           inHDR: scene.map { $0.screen.currentEDRHeadroom > 1.001 },
                           hertz: scene?.screen.maximumFramesPerSecond,
                           ports: session.currentRoute.outputs.map(\.portType.rawValue),
                           channels: session.outputNumberOfChannels, rendering: rendering)
        }
    }

    /// The picture's line, then the sound's.
    static func lines(_ engine: Engine, _ outputs: Outputs) -> [String] {
        ["Playing: " + picture(engine, outputs), "Playing sound" + sound(engine, outputs)]
    }

    private static func picture(_ engine: Engine, _ outputs: Outputs) -> String {
        // "matroska,webm" is one reader's two names.
        let file = engine.container?.split(separator: ",").first.map(String.init) ?? "container not read"
        let size = "\(engine.width)x\(engine.height)" + (engine.interlaced ? " interlaced" : "")
        let found = [engine.videoCodec ?? "picture not read", engine.videoProfile, engine.bitDepth.map { "\($0)-bit" },
                     size, engine.frameRate.map { number($0) + " fps" }].compactMap { $0 }.joined(separator: " ")

        let who = switch engine.route {
        case "loopback": "Apple's player"
        case "software": "the engine's decoder"
        case "remoteBypass": "Apple's player on the stream as sent"
        default: "route " + engine.route
        }
        var path = [who, engine.videoDecoder, "shown as " + engine.shown].compactMap { $0 }.joined(separator: ", ")
        // A minimal layer carries nothing to fold, and a base layer played alone is not converted.
        if engine.converted, engine.enhancementLayer == "FEL" { path += engine.foldsFEL ? ", FEL folded" : ", FEL not used" }

        var screen = "TV takes " + (engine.displayTakes.isEmpty ? "no HDR" : engine.displayTakes.joined(separator: ", "))
        if outputs.matchContent == false { screen += ", match content off" }
        if let inHDR = outputs.inHDR { screen += inHDR ? ", in HDR" : ", in SDR" }
        if let hertz = outputs.hertz { screen += ", \(hertz) Hz" }

        return [file, found + ", " + range(engine), path, screen].joined(separator: "; ")
    }

    /// The range with what a badge cannot say: the Dolby Vision profile, its base layer's kind
    /// for 8 and 10, and for 7 which enhancement layer.
    private static func range(_ engine: Engine) -> String {
        guard let profile = engine.dolbyVision else { return engine.range }
        switch (profile, engine.baseLayer) {
        case (7, _): return "Dolby Vision 7" + (engine.enhancementLayer.map { " " + $0 } ?? ", layer not read")
        case (8, let base?), (10, let base?): return "Dolby Vision \(profile).\(base)"
        default: return "Dolby Vision \(profile)"
        }
    }

    private static func sound(_ engine: Engine, _ outputs: Outputs) -> String {
        let out = outputs.ports.isEmpty ? "out not read"
            : "out \(outputs.ports.joined(separator: "+")) \(outputs.channels) ch, "
                + (outputs.rendering.map { "rendered as " + $0 } ?? "rendering not said")
        let head = engine.audioTrack.map { " \($0) of \(engine.audioTracks): " } ?? ": "
        if engine.audioDelivery == "noAudioInSource" { return head + "none in the file; " + out }

        let track = engine.audioCodec.map { codec in
            [codec, engine.audioProfile, "\(engine.audioChannels) ch", engine.audioLayout ?? "no layout"]
                .compactMap { $0 }.joined(separator: " ") + ", "
        } ?? ""
        // The picture plays in silence: the one outcome nothing else on screen says.
        let dropped = engine.audioDelivery == "droppedNoPipeline"
        // A delivery the engine adds later is passed on as it is.
        var said = head + track + (dropped ? "NOT PLAYED: the engine could not carry it" : engine.audioPipeline ?? engine.audioDelivery)
        // Atmos and DTS:X stay only in a track that is copied as it is.
        if let objects = engine.objectAudio, !dropped {
            said += engine.audioDelivery == "streamCopy" ? ", \(objects) kept" : ", without its \(objects)"
        }
        if engine.soundRemade { said += ", made again" }
        return said + "; " + out
    }

    /// 23.976, 24, 59.94: the same in every language of the device.
    private static func number(_ value: Double) -> String {
        var text = String(format: "%.3f", value)
        while text.hasSuffix("0") { text.removeLast() }
        if text.hasSuffix(".") { text.removeLast() }
        return text
    }
}

/// Writes a title's lines once its first frame has shown, and a line again only when it reads
/// differently.
final class RemediaPlaybackLog {
    private var said: [String] = []
    private var following: AnyCancellable?

    /// Called for each load, so every title is read afresh. `changed` says the engine's account
    /// may have moved, and `playing` is nil until the title's first frame has shown.
    func follow(changed: AnyPublisher<Void, Never>, quiet: DispatchQueue.SchedulerTimeType.Stride = .seconds(2),
                playing: @escaping () -> RemediaPlaybackLine.Engine?,
                outputs: @escaping () -> RemediaPlaybackLine.Outputs = { .now },
                write: @escaping (String) -> Void = { DiagLog.notice(.playback, $0) }) {
        said = []
        // tvOS names how it renders the sound only once the sound has started. AVAudioSession posts the
        // change from its own thread, so the map is safe from any thread; the debounce below hops to main.
        let rendering = NotificationCenter.default.publisher(for: AVAudioSession.renderingModeChangeNotification)
            .map { @Sendable _ in }
        following = changed.merge(with: rendering)
            .debounce(for: quiet, scheduler: DispatchQueue.main)
            .sink { [weak self] in
                guard let self, let engine = playing() else { return }
                let lines = RemediaPlaybackLine.lines(engine, outputs())
                for line in lines where !self.said.contains(line) { write(line) }
                self.said = lines
            }
    }
}
