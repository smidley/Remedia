// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import Combine
import SwiftUI

/// Who's Watching lends the window the colour of the face the pointer or focus rests on, as the
/// Apple TV's does (`RemediaProfileTint`): a broad, muted light behind that face, once it has been
/// rested on. A face only passed over paints nothing; a picture with no colour washes nothing.
@MainActor
final class VisionProfileWash: ObservableObject {
    struct Wash: Hashable {
        let userID: String
        let colour: RemediaProfileTint.Colour
    }

    /// How long a face is rested on before its colour comes, the Apple TV's `RemediaMotion.settle`.
    var rest: Duration = .milliseconds(350)
    /// The colour that has settled, behind whose face. nil: none, or a face whose picture has none.
    @Published private(set) var shown: Wash?
    private var resting: String?
    private var waiting: Task<Void, Never>?

    /// The pointer or focus is on `userID`'s face, whose colour `tint` reads. Once it has rested
    /// there, its colour comes and the one before goes.
    func rest(on userID: String, tint: @escaping @MainActor () async -> RemediaProfileTint.Colour?) {
        resting = userID
        waiting?.cancel()
        waiting = Task { [weak self, rest] in
            try? await Task.sleep(for: rest)
            guard !Task.isCancelled else { return }
            let colour = await tint()
            guard !Task.isCancelled, let self, self.resting == userID else { return }
            let wash = colour.map { Wash(userID: userID, colour: $0) }
            if wash != self.shown { self.shown = wash }
        }
    }

    /// The pointer left `userID`'s face: a rest not yet over comes to nothing, and the colour that
    /// has settled stays, as focus going to a button leaves it on the Apple TV.
    func left(_ userID: String) {
        guard resting == userID else { return }
        resting = nil
        waiting?.cancel()
    }

    /// A face's colour: its picture's strongest hue, or for a face drawn as an initial, the hue of
    /// its two colours. A picture not yet at hand counts as its initial, as the Apple TV's face does
    /// until its picture is drawn.
    static func tint(of face: RemediaProfilePictures.Face, name: String) async -> RemediaProfileTint.Colour? {
        let initial = RemediaProfileTint.tint(hue: RemediaProfileTint.initialHue(name: name), colourful: 1)
        // The picture is read and measured off the main actor.
        let read: RemediaProfileTint.Colour?? = switch face {
        case .chosen(let picture):
            await Task.detached(priority: .userInitiated) {
                UIImage(contentsOfFile: picture.url.path)?.cgImage.map(RemediaProfileTint.tint(of:))
            }.value
        case .jellyfin(let url):
            if let image = await VisionArtworkCache.shared.image(for: url)?.cgImage {
                await Task.detached(priority: .userInitiated) { .some(RemediaProfileTint.tint(of: image)) }.value
            } else {
                nil
            }
        case .initial: nil
        }
        // nil: no picture at hand, which counts as the initial. .some(nil): a picture with no colour.
        return read ?? initial
    }
}

/// Where each face stands, for the wash behind it.
struct VisionFaceCentres: PreferenceKey {
    static let defaultValue: [String: Anchor<CGPoint>] = [:]
    static func reduce(value: inout [String: Anchor<CGPoint>], nextValue: () -> [String: Anchor<CGPoint>]) {
        value.merge(nextValue()) { $1 }
    }
}

/// The light itself: a radial gradient in the wash's colour, centred on its face, wide enough to
/// reach the faces beside and gone before the far side.
struct VisionProfileWashLight: View {
    let wash: VisionProfileWash.Wash?
    let centres: [String: Anchor<CGPoint>]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                if let wash, let anchor = centres[wash.userID] {
                    let colour = Color(hue: wash.colour.hue, saturation: wash.colour.saturation, brightness: wash.colour.brightness)
                    RadialGradient(stops: [.init(color: colour.opacity(wash.colour.alpha), location: 0),
                                           .init(color: colour.opacity(wash.colour.alpha * 0.45), location: 0.4),
                                           .init(color: colour.opacity(0), location: 1)],
                                   center: .center, startRadius: 0, endRadius: 1200)
                        .frame(width: 2400, height: 1700)
                        .position(proxy[anchor])
                        .id(wash)
                        .transition(.opacity)
                }
            }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.35), value: wash)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
