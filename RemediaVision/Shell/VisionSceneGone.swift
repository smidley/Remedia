// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import SwiftUI
import UIKit

/// Tells a scene's content when its window scene disconnects. Closing a window can end its scene
/// without SwiftUI sending the content `onDisappear`, so a scene that holds playback (the player
/// window, the multiview grid) needs this backstop to stop it. Placed in the scene's content, it
/// finds its window scene and hands `gone` that scene's identity once it disconnects; `shown`
/// hands the identity each time the view comes into a window.
struct VisionSceneGoneProbe: UIViewRepresentable {
    var shown: @MainActor (ObjectIdentifier) -> Void = { _ in }
    let gone: @MainActor (ObjectIdentifier) -> Void

    func makeUIView(context: Context) -> Probe { Probe(shown: shown, gone: gone) }

    func updateUIView(_ view: Probe, context: Context) {
        view.shown = shown
        view.gone = gone
        view.watch()
    }

    final class Probe: UIView {
        var shown: @MainActor (ObjectIdentifier) -> Void
        var gone: @MainActor (ObjectIdentifier) -> Void

        init(shown: @escaping @MainActor (ObjectIdentifier) -> Void, gone: @escaping @MainActor (ObjectIdentifier) -> Void) {
            self.shown = shown
            self.gone = gone
            super.init(frame: .zero)
            isUserInteractionEnabled = false
            isAccessibilityElement = false
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError() }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard let scene = window?.windowScene else { return }
            shown(ObjectIdentifier(scene))
            watch()
        }

        /// Watches the scene the view is in, with the latest `gone`.
        func watch() {
            guard let scene = window?.windowScene else { return }
            VisionSceneGone.watch(ObjectIdentifier(scene), gone: gone)
        }
    }
}

/// The scenes being watched, kept for the app's life: a window's views can go before its scene's
/// disconnect is posted. Each is told once, and forgotten.
@MainActor
enum VisionSceneGone {
    private static var watched: [ObjectIdentifier: @MainActor (ObjectIdentifier) -> Void] = [:]
    private static var observer: NSObjectProtocol?

    static func watch(_ scene: ObjectIdentifier, gone: @escaping @MainActor (ObjectIdentifier) -> Void) {
        watched[scene] = gone
        guard observer == nil else { return }
        observer = NotificationCenter.default.addObserver(forName: UIScene.didDisconnectNotification, object: nil,
                                                          queue: .main) { note in
            let id = (note.object as? UIScene).map(ObjectIdentifier.init)
            MainActor.assumeIsolated { disconnected(id) }
        }
    }

    /// A scene disconnected: whoever watches it is told, once.
    static func disconnected(_ scene: ObjectIdentifier?) {
        guard let scene, let gone = watched.removeValue(forKey: scene) else { return }
        gone(scene)
    }
}

/// An identity for a scene with no window scene to name it (the cinema's immersive space): one
/// for each time its content is made, kept alive with it, so a going is acted on once.
final class VisionSceneToken {
    var id: ObjectIdentifier { ObjectIdentifier(self) }
}
