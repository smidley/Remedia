// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import RealityKit
import SwiftUI

/// Away: a dark room built in code, lit softly in the playing title's colour, with one large
/// screen on its back wall. The Digital Crown dials how much of the real room comes back at the
/// edges. The screen is the engine's own view in an attachment, with the captions, the end card
/// and the controls under it (`VisionCinemaFallback.attachment`), placed for the seat the viewer
/// picked; with `windowInDarkSpace` the room has no screen and the player window, which stays,
/// holds the picture.
struct VisionCinema: View {
    @EnvironmentObject private var controller: VisionPlaybackController
    @StateObject private var chrome = VisionChromeTimer()
    @StateObject private var light = VisionCinemaLight()
    @StateObject private var room = VisionCinemaRoom()
    @AppStorage(VisionCinemaSeat.key) private var seatValue = VisionCinemaSeat.middle.rawValue
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let screenID = "screen"

    /// The saved seat on the cinema's own screen; with the window kept in the dark space the
    /// viewer places the window, so the room stays at Middle and its back wall out of the way.
    private var seat: VisionCinemaSeat {
        controller.cinemaFallback == .attachment ? VisionCinemaSeat(rawValue: seatValue) ?? .middle : .middle
    }

    var body: some View {
        RealityView { content, attachments in
            content.add(room.root)
            if let screen = attachments.entity(for: Self.screenID) { room.hold(screen, seat: seat) }
        } update: { _, attachments in
            // The attachment comes and goes with the fallback and the session.
            let screen = attachments.entity(for: Self.screenID)
            if let screen, screen !== room.screen || room.needsScreenWidth {
                room.hold(screen, seat: seat)
            } else if screen == nil, room.screen != nil {
                room.dropScreen()
            }
        } attachments: {
            if controller.cinemaFallback == .attachment, controller.session != nil {
                Attachment(id: Self.screenID) {
                    VStack(spacing: 40) {
                        VisionPlayerContent(surfaceMode: .cinema, chrome: chrome)
                            .frame(width: 1920, height: 1080)
                        VisionPlayerControls(chrome: chrome)
                            .padding(.horizontal, 24)
                            .padding(.vertical, 14)
                            .glassBackgroundEffect()
                            .opacity(chrome.visible ? 1 : 0)
                            .allowsHitTesting(chrome.visible)
                    }
                }
            }
        }
        .onChange(of: seat) { room.sit(seat, animated: !reduceMotion) }
        .onChange(of: controller.cinemaBackdrop, initial: true) { light.follow(controller.cinemaBackdrop) }
        .onChange(of: light.colour, initial: true) { room.light(light.colour, animated: !reduceMotion) }
        .visionSceneDirector(.cinema)
    }
}

extension VisionPlaybackController {
    /// A small copy of the playing title's backdrop, for the cinema's light; nil with no title,
    /// a channel, or a title that is over.
    var cinemaBackdrop: URL? {
        guard let title, !title.isOver else { return nil }
        #if DEBUG
        if let walk = Self.walkBackdrop { return walk }
        #endif
        guard let art = VisionPauseContent(metadata: title.request.item, item: title.request.providerPlayback?.item).art else {
            return nil
        }
        return ArtworkSizing.fitted(art, maxPixel: RemediaTypeCoverRules.sample)
    }
}
