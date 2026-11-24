// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import AVFoundation

/// The sound of the Time Machine being switched on: a file in the app, played as it is.
@MainActor
enum RemediaTimeSound {
    static var file: URL? { Bundle.main.url(forResource: "RemediaTimeMachineActivate", withExtension: "m4a") }

    /// Whether a start of the app has the sound, going by its environment. A test run makes no sound.
    nonisolated static func plays(in environment: [String: String]) -> Bool {
        environment["XCTestConfigurationFilePath"] == nil
    }

    /// Played once as the Time Machine opens. A test puts a count here.
    static var play: () -> Void = {
        guard plays(in: ProcessInfo.processInfo.environment), let file else { return }
        // Mixes with another app's music where the launch film would: the film's own rule.
        RemediaLaunchClip.mixing(when: { AVAudioSession.sharedInstance().isOtherAudioPlaying }) { _ in
            player = try? AVAudioPlayer(contentsOf: file)
            player?.play()
        }
    }

    /// Kept so the sound plays to its end, also when the Time Machine is left before that.
    private static var player: AVAudioPlayer?
}
