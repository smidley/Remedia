// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import Combine
import CoreGraphics
import RealityKit
import UIKit

/// The cinema's room: a plain dark shell built in code, with the screen on its back wall. The
/// stage holds the screen and the walls together, so a seat moves the whole room toward or away
/// from the viewer and the back wall stays behind the screen. The walls and floor take the
/// title's light, each by its own share, so the wall behind the screen reads brightest.
@MainActor
final class VisionCinemaRoom: ObservableObject {
    let root = Entity()
    /// The screen and the room around it; it sits `seat.distance` ahead of the viewer.
    let stage = Entity()
    let backWall: ModelEntity
    private(set) var screen: Entity?
    private(set) var seat: VisionCinemaSeat = .middle
    /// The attachment's own width in metres, before any scale; 0 until it has been laid out.
    private var screenBaseWidth: Float = 0
    private var surfaces: [Surface] = []
    private var shown: VisionRoomLight?
    private var fade: Task<Void, Never>?

    /// The screen's middle, above the floor.
    static let screenHeight: Float = 1.7
    /// How long a seat change takes to move the room.
    static let seatMove: TimeInterval = 0.6

    private struct Surface {
        let entity: ModelEntity
        /// Its colour with the light off.
        let dark: Float
        /// How much of the light reaches it.
        let share: Float
    }

    init() {
        // Stage coordinates: the screen at (0, 1.7, 0), the viewer at +distance.
        let width: Float = 14, height: Float = 7, length: Float = 22, thickness: Float = 0.1
        let middleZ = -1 + length / 2
        var built: [Surface] = []
        func slab(_ size: SIMD3<Float>, at position: SIMD3<Float>, dark: Float, share: Float) -> ModelEntity {
            let entity = ModelEntity(mesh: .generateBox(size: size), materials: [Self.material(white: dark)])
            entity.position = position
            built.append(Surface(entity: entity, dark: dark, share: share))
            return entity
        }
        backWall = slab([width, height, thickness], at: [0, height / 2, -1], dark: 0.02, share: 1.0)
        let rest = [
            slab([thickness, height, length], at: [-width / 2, height / 2, middleZ], dark: 0.02, share: 0.6),
            slab([thickness, height, length], at: [width / 2, height / 2, middleZ], dark: 0.02, share: 0.6),
            slab([width, thickness, length], at: [0, height, middleZ], dark: 0.02, share: 0.35),
            slab([width, thickness, length], at: [0, -thickness / 2, middleZ], dark: 0.05, share: 0.7),
            slab([width, height, thickness], at: [0, height / 2, length - 1], dark: 0.02, share: 0.25),
        ]
        surfaces = built
        stage.addChild(backWall)
        rest.forEach { stage.addChild($0) }
        root.addChild(stage)
        sit(seat, animated: false)
    }

    /// Takes the attachment as the screen, placed for `seat`.
    func hold(_ screen: Entity, seat: VisionCinemaSeat) {
        let isNew = screen !== self.screen
        if isNew {
            self.screen?.removeFromParent()
            self.screen = screen
            stage.addChild(screen)
        }
        let scale = screen.scale.x == 0 ? 1 : screen.scale.x
        let width = screen.visualBounds(relativeTo: stage).extents.x / scale
        // The same screen not laid out yet: wait, and leave a seat move under way alone.
        guard width > 0 || isNew else { return }
        if width > 0 { screenBaseWidth = width }
        self.seat = seat
        screen.transform = screenTransform(for: seat)
        stage.position = [0, 0, -seat.distance]
    }

    /// Whether the screen's width is still unknown, so the next update places it again.
    var needsScreenWidth: Bool { screen != nil && screenBaseWidth == 0 }

    /// The attachment went (the fallback, or no session): the room stays.
    func dropScreen() {
        screen?.removeFromParent()
        screen = nil
        screenBaseWidth = 0
    }

    /// Moves the room so the screen is `seat.distance` ahead and `seat.screenWidth` wide. Only the
    /// stage and the screen's scale change: the attachment is not rebuilt, and the title plays on.
    func sit(_ seat: VisionCinemaSeat, animated: Bool) {
        self.seat = seat
        let stageTarget = Transform(translation: [0, 0, -seat.distance])
        if animated, stage.parent != nil {
            stage.move(to: stageTarget, relativeTo: root, duration: Self.seatMove, timingFunction: .easeInOut)
            screen?.move(to: screenTransform(for: seat), relativeTo: stage, duration: Self.seatMove, timingFunction: .easeInOut)
        } else {
            stage.transform = stageTarget
            screen?.transform = screenTransform(for: seat)
        }
    }

    private func screenTransform(for seat: VisionCinemaSeat) -> Transform {
        let scale = screenBaseWidth > 0 ? seat.screenWidth / screenBaseWidth : (screen?.scale.x ?? 1)
        return Transform(scale: SIMD3(repeating: scale), translation: [0, Self.screenHeight, 0])
    }

    /// Lights the walls and floor in `light`, or turns the light off with nil: a steady fade over
    /// `VisionCinemaRules.lightFade`, or at once.
    func light(_ light: VisionRoomLight?, animated: Bool) {
        fade?.cancel()
        let from = shown ?? VisionRoomLight(red: 0, green: 0, blue: 0)
        let to = light ?? VisionRoomLight(red: 0, green: 0, blue: 0)
        guard animated else {
            paint(to)
            return
        }
        let steps = 30
        fade = Task { @MainActor [weak self] in
            for step in 1...steps {
                try? await Task.sleep(for: .seconds(VisionCinemaRules.lightFade / Double(steps)))
                guard !Task.isCancelled, let self else { return }
                let t = Float(step) / Float(steps)
                self.paint(VisionRoomLight(red: from.red + (to.red - from.red) * t,
                                           green: from.green + (to.green - from.green) * t,
                                           blue: from.blue + (to.blue - from.blue) * t))
            }
        }
    }

    private func paint(_ light: VisionRoomLight) {
        shown = light
        for surface in surfaces {
            func channel(_ value: Float) -> Float { surface.dark + max(0, value - surface.dark) * surface.share }
            surface.entity.model?.materials = [Self.material(red: channel(light.red), green: channel(light.green),
                                                             blue: channel(light.blue))]
        }
    }

    /// The colour a surface shows, for the tests.
    func tint(of entity: ModelEntity) -> SIMD3<Float>? {
        guard let material = entity.model?.materials.first as? UnlitMaterial else { return nil }
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        material.color.tint.getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        return [Float(red), Float(green), Float(blue)]
    }

    private static func material(white: Float) -> UnlitMaterial {
        material(red: white, green: white, blue: white)
    }

    private static func material(red: Float, green: Float, blue: Float) -> UnlitMaterial {
        UnlitMaterial(color: UIColor(red: CGFloat(red), green: CGFloat(green), blue: CGFloat(blue), alpha: 1))
    }
}

/// The colour the cinema's room takes: the average of the playing title's backdrop, muted
/// (`VisionCinemaRules.roomLight`). One answer at a time: following another backdrop, or none,
/// drops an answer still on its way.
@MainActor
final class VisionCinemaLight: ObservableObject {
    @Published private(set) var colour: VisionRoomLight?
    private let load: (URL) async -> CGImage?
    private var following: URL?
    private var task: Task<Void, Never>?

    init(load: ((URL) async -> CGImage?)? = nil) {
        self.load = load ?? { await VisionArtworkCache.shared.image(for: $0)?.cgImage }
    }

    func follow(_ backdrop: URL?) {
        guard backdrop != following || backdrop == nil else { return }
        task?.cancel()
        following = backdrop
        // The title before's colour goes at once: the room fades to dark, then to the new colour.
        colour = nil
        guard let backdrop else {
            task = nil
            return
        }
        task = Task { [weak self, load] in
            let picture = await load(backdrop)
            guard !Task.isCancelled, let self, self.following == backdrop else { return }
            self.colour = VisionCinemaRules.roomLight(average: picture.flatMap(RemediaTypeCoverRules.average(of:)))
        }
    }

    /// Waits for the answer on its way, for the tests.
    func settled() async {
        await task?.value
    }
}
