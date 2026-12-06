// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaProfileWash.swift
//  Remedia
//
//  Who's Watching lends the backdrop the colour of the face in focus: copper behind the phoenix,
//  teal behind the sea turtle. A broad, muted light behind the face, once focus has rested on it;
//  the far side of the screen stays dark.
//

import UIKit

final class RemediaProfileWash: UIView {
    /// How long focus rests on a face before its colour comes. A face focus only passes paints nothing.
    var rest = RemediaMotion.settle
    /// The colour that has settled, or is settling.
    private(set) var shown: UIColor?

    /// Two lights, crossfaded: the one that shows and the one that comes.
    private var lights = [RemediaWashLight(), RemediaWashLight()]
    private var waiting: Task<Void, Never>?

    /// Measured off the drawing, 1920 by 1080: wide enough to reach the faces
    /// beside, and gone before the far side.
    private static let light = CGSize(width: 2400, height: 1700)

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        for light in lights {
            light.isUserInteractionEnabled = false
            light.gradient.type = .radial
            light.gradient.startPoint = CGPoint(x: 0.5, y: 0.5)
            light.gradient.endPoint = CGPoint(x: 1, y: 1)
            light.gradient.locations = [0, 0.4, 1]
            light.alpha = 0
            addSubview(light)
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// Focus is on a face of `colour`. Once it has rested there, its colour fades in, centred where
    /// the face is by then (a row that scrolls has moved it), and the one before fades out.
    func rest(on colour: UIColor?, at centre: @escaping @MainActor () -> CGPoint) {
        waiting?.cancel()
        waiting = Task { [weak self, rest] in
            try? await Task.sleep(for: .seconds(rest))
            guard !Task.isCancelled else { return }
            self?.settle(colour, at: centre())
        }
    }

    private func settle(_ colour: UIColor?, at centre: CGPoint) {
        guard colour != shown || lights[0].center != centre else { return }
        shown = colour
        let (going, coming) = (lights[0], lights[1])
        lights.reverse()
        UIView.performWithoutAnimation {
            coming.bounds = CGRect(origin: .zero, size: Self.light)
            coming.center = centre
            coming.gradient.colors = colour.map { colour in
                [colour, colour.withAlphaComponent(colour.cgColor.alpha * 0.45), colour.withAlphaComponent(0)].map(\.cgColor)
            }
        }
        RemediaMotion.animate {
            coming.alpha = colour == nil ? 0 : 1
            going.alpha = 0
        }
    }

    // MARK: - The colour

    /// The wash for a picture (`RemediaProfileTint`). nil: the picture has no pixel that shows, or no colour.
    static func tint(of image: CGImage) -> UIColor? {
        RemediaProfileTint.tint(of: image).map(colour)
    }

    /// Every hue at one muted strength, fainter for a picture with little colour in it.
    static func tint(hue: CGFloat, colourful: CGFloat) -> UIColor {
        colour(RemediaProfileTint.tint(hue: hue, colourful: colourful))
    }

    private static func colour(_ tint: RemediaProfileTint.Colour) -> UIColor {
        UIColor(hue: tint.hue, saturation: tint.saturation, brightness: tint.brightness, alpha: tint.alpha)
    }
}

/// One light: a radial gradient, faded by its view's alpha.
private final class RemediaWashLight: UIView {
    override class var layerClass: AnyClass { CAGradientLayer.self }
    var gradient: CAGradientLayer { layer as! CAGradientLayer }
}
