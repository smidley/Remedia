// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import AVFoundation
import Combine
import XCTest
@testable import Remedia

/// In Swift 6 mode a closure made on the main actor stops the app when something calls it from
/// another thread. These notices can be posted off the main thread, and each place that hears one
/// has to take it there without stopping.
@MainActor
final class RemediaSwift6QueueTests: XCTestCase {
    /// AVAudioSession posts its rendering change from its own thread, once the sound has started.
    func test_thePlaybackLog_hearsARenderingChange_postedOffTheMainThread() async {
        let log = RemediaPlaybackLog()
        let heard = expectation(description: "the log looked again")
        heard.assertForOverFulfill = false
        log.follow(changed: Empty().eraseToAnyPublisher(), quiet: .milliseconds(10),
                   playing: { heard.fulfill(); return nil }, write: { _ in })
        DispatchQueue.global().async {
            NotificationCenter.default.post(name: AVAudioSession.renderingModeChangeNotification, object: nil)
        }
        await fulfillment(of: [heard], timeout: 5)
    }
}
