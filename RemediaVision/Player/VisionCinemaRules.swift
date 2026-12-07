// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import SwiftUI
import UIKit

/// Where the viewer sits in the cinema: how far ahead the screen is and how wide, so each seat
/// fills about the same edge of the eye's field it would in a real room (about 70, 55 and 40
/// degrees). Middle is the screen the cinema had before there were seats. Kept on this device.
enum VisionCinemaSeat: String, CaseIterable {
    case front, middle, back

    static let key = "remediaVisionCinemaSeat"

    /// Metres from the viewer to the screen.
    var distance: Float {
        switch self {
        case .front: 3.0
        case .middle: 4.5
        case .back: 7.0
        }
    }

    /// The picture's width in metres.
    var screenWidth: Float {
        switch self {
        case .front: 4.2
        case .middle: 4.5
        case .back: 5.1
        }
    }

    var title: LocalizedStringResource {
        switch self {
        // Keys of their own: "Back" is already the word for going back.
        case .front: LocalizedStringResource("vision.seat.front", defaultValue: "Front")
        case .middle: LocalizedStringResource("vision.seat.middle", defaultValue: "Middle")
        case .back: LocalizedStringResource("vision.seat.back", defaultValue: "Back")
        }
    }

    /// The saved seat; a value this build doesn't know (an older or newer build's) is Middle.
    static func saved(in defaults: UserDefaults = .standard) -> VisionCinemaSeat {
        defaults.string(forKey: key).flatMap(VisionCinemaSeat.init(rawValue:)) ?? .middle
    }

    func save(in defaults: UserDefaults = .standard) {
        defaults.set(rawValue, forKey: Self.key)
    }
}

/// The rules of the two ways to watch: when the room dims, the cinema's light, and when the seat
/// control shows.
enum VisionCinemaRules {
    /// How long the cinema's light takes to come and go.
    static let lightFade: TimeInterval = 1.0

    /// The Seat control shows only on the cinema's own screen: in the window, or with the window
    /// kept in the dark space, the viewer places the window themselves.
    static func showsSeat(mode: VisionWatchMode, fallback: VisionCinemaFallback) -> Bool {
        mode == .cinema && fallback == .attachment
    }

    /// In your room, the surroundings dim while a title is up and not over; paused still dims.
    static func dimsRoom(hasSession: Bool, isOver: Bool) -> Bool {
        hasSession && !isOver
    }

    /// The colour the cinema's walls and floor take from a title's backdrop: its hue, with the
    /// saturation capped and the brightness held low, so the room never reads bright. Nil, no light.
    static func roomLight(average: (red: CGFloat, green: CGFloat, blue: CGFloat)?) -> VisionRoomLight? {
        guard let average else { return nil }
        var hue: CGFloat = 0, saturation: CGFloat = 0, brightness: CGFloat = 0, alpha: CGFloat = 0
        UIColor(red: average.red, green: average.green, blue: average.blue, alpha: 1)
            .getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha)
        let muted = UIColor(hue: hue, saturation: min(saturation, 0.6),
                            brightness: min(max(brightness, 0.12), 0.22), alpha: 1)
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0
        muted.getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        return VisionRoomLight(red: Float(red), green: Float(green), blue: Float(blue))
    }
}

/// The colour of the cinema's light, from the playing title's backdrop.
struct VisionRoomLight: Equatable {
    var red: Float
    var green: Float
    var blue: Float
}
