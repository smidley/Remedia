// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import MediaPlayer
import UIKit
import XCTest
@testable import Remedia

/// MediaPlayer asks Now Playing's picture for its image on a queue of its own (its access queue,
/// while it pushes the info out). In Swift 6 mode a handler made on the main actor stops the app there.
@MainActor
final class NowPlayingArtworkTests: XCTestCase {
    func test_thePicture_isHandedOver_whenMediaPlayerAsksOffTheMainThread() async {
        let size = CGSize(width: 4, height: 4)
        let image = UIGraphicsImageRenderer(size: size).image { _ in }
        let artwork = NowPlayingService.artwork(image)
        let handed = await withCheckedContinuation { (done: CheckedContinuation<Bool, Never>) in
            DispatchQueue.global().async { done.resume(returning: artwork.image(at: size) != nil) }
        }
        XCTAssertTrue(handed)
    }
}
