// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaProfileHold.swift
//  Remedia
//
//  Fast user switching. With two or more users saved, Play/Pause held as long as a tile's menu
//  takes opens Who's Watching, as the sidebar's top row does. Play/Pause and not Back: a held
//  Back is tvOS's own, the Apple TV's Home Screen.
//
//  It is one long-press recognizer on the app's window, and it holds no press back. A page is
//  sent a press as the button goes down, as it always was, and is told the press was cancelled
//  when the hold begins. So a page that acts as the button goes down must wait for the button to
//  be let go where a hold is listened for: Home's tiles do, by two lines in
//  `HomeViewController` that ask `listens(to:)`.
//
//  In a player Play/Pause pauses and plays, and no hold is listened for there (`players`). Nor
//  on a screen that holds tvOS's keyboard (`keyboards`), where the button is the keyboard's.
//
//  Do not make it hold presses back (`delaysTouchesBegan`), which would spare those two lines.
//  Measured in the simulator, tvOS 27.2: a press that is held back and then taken by a recognizer
//  of the page's own (the Guide jumps to now with a Play/Pause tap) is dropped, and from then on
//  tvOS sends the pages no Play/Pause press that the hold turns down. A film did not pause, and
//  a keyboard's keys did not change. A keyboard also acts twice on a press that was held back.
//

import UIKit

@MainActor
final class RemediaProfileHold: UILongPressGestureRecognizer, UIGestureRecognizerDelegate {
    /// The pages where Play/Pause is playback's own: a film or an episode, a Live TV channel and
    /// multiview, and Music's Now Playing and the photo viewer, which Remedia hides. A new player
    /// wants a line here: until it has one, a hold opens Who's Watching over it.
    static let players: [UIResponder.Type] = [
        PlayerContainerViewController.self, LiveTVAetherPlayerViewController.self, LiveMultiviewViewController.self,
        MusicNowPlayingViewController.self, PhotoViewerViewController.self,
    ]

    /// The screens that hold tvOS's keyboard, the Search page aside: a text entry, and a PIN screen
    /// of Settings. Play/Pause is the keyboard's there. And Who's Watching would ask for a PIN of
    /// its own on tvOS's one keyboard, which tvOS does not give back to a screen under it: its
    /// keys were gone (measured, tvOS 27.2). The Search page's keys are given theirs back
    /// (`RemediaSearchPages.keyboardBack`), so there the hold is listened for. A new screen with a
    /// keyboard wants a line here.
    static let keyboards: [UIResponder.Type] = [TextEntryViewController.self, RemediaPINPadViewController.self]

    private weak var gate: RemediaProfileGate?

    /// Puts the hold on `window`: one, for the gate that covered the window last.
    static func install(in window: UIWindow, opening gate: RemediaProfileGate) {
        window.gestureRecognizers?.filter { $0 is RemediaProfileHold }.forEach(window.removeGestureRecognizer)
        window.addGestureRecognizer(RemediaProfileHold(gate: gate))
    }

    init(gate: RemediaProfileGate) {
        self.gate = gate
        super.init(target: nil, action: nil)
        addTarget(self, action: #selector(held))
        allowedPressTypes = [NSNumber(value: UIPress.PressType.playPause.rawValue)]
        // The button, and never the remote's touch surface: a thumb at rest there would count as
        // a hold. None is what tvOS 27.2 gives a new recognizer (measured); said here so that it
        // does not rest on that.
        allowedTouchTypes = []
        // As long as a held Select takes to open a tile's menu.
        minimumPressDuration = TileLongPress.minimumPressDuration
        delegate = self
    }

    /// Whether a Play/Pause press that would reach `responder` may be a hold: with somebody to
    /// switch to, and with no player and no keyboard's screen on the press's way. Asked for each
    /// press, so a second user saved later needs nothing more.
    static func listens(to responder: UIResponder?) -> Bool {
        guard RemediaProfiles.all.count > 1 else { return false }
        var reached = responder
        while let here = reached {
            if (players + keyboards).contains(where: { here.isKind(of: $0) }) { return false }
            reached = here.next
        }
        return true
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive press: UIPress) -> Bool {
        Self.listens(to: press.responder)
    }

    /// The button has been down long enough. Letting it go is told here too, and opens nothing.
    /// Nor does a hold a film came up under: a title started a moment before is presented when
    /// its stream is ready, and has the button from then on.
    @objc func held() {
        guard state == .began else { return }
        var top = (view as? UIWindow)?.rootViewController
        while let over = top?.presentedViewController { top = over }
        if Self.listens(to: top) { gate?.open() }
    }
}
