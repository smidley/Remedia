// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import RealityKit
import SwiftUI

/// Away: a dark room in full immersion, one large screen ahead and a dim floor. The screen is the
/// engine's own view in an attachment, with the captions, the end card and the controls under it
/// (`VisionCinemaFallback.attachment`); with `windowInDarkSpace` the room is empty and the player
/// window, which stays, holds the picture.
struct VisionCinema: View {
    @EnvironmentObject private var controller: VisionPlaybackController
    @StateObject private var chrome = VisionChromeTimer()

    /// The screen's width in metres, and how far ahead and how high its middle is.
    private static let screenWidth: Float = 4.5
    private static let screenPosition = SIMD3<Float>(0, 1.7, -4.5)
    private static let screenID = "screen"

    var body: some View {
        RealityView { content, attachments in
            content.add(Self.room())
            if let screen = attachments.entity(for: Self.screenID) { place(screen, in: content) }
        } update: { content, attachments in
            // The attachment comes and goes with the fallback and the session.
            if let screen = attachments.entity(for: Self.screenID), screen.parent == nil { place(screen, in: content) }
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
        .visionSceneDirector(.cinema)
    }

    /// Scales the attachment so its picture is `screenWidth` metres wide, wherever the view's
    /// points land in metres.
    private func place(_ screen: ViewAttachmentEntity, in content: RealityViewContent) {
        let width = screen.visualBounds(relativeTo: nil).extents.x
        if width > 0 { screen.scale = SIMD3(repeating: Self.screenWidth / width) }
        screen.position = Self.screenPosition
        content.add(screen)
    }

    /// A near-black sphere seen from inside, and a dim floor.
    private static func room() -> Entity {
        let room = Entity()
        let sky = ModelEntity(mesh: .generateSphere(radius: 40), materials: [UnlitMaterial(color: .init(white: 0.02, alpha: 1))])
        sky.scale = SIMD3(-1, 1, 1)
        room.addChild(sky)
        let floor = ModelEntity(mesh: .generatePlane(width: 30, depth: 30),
                                materials: [UnlitMaterial(color: .init(white: 0.06, alpha: 1))])
        room.addChild(floor)
        return room
    }
}
