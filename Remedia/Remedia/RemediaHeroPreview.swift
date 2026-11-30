// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaHeroPreview.swift
//  Remedia
//
//  A title rested on in a top picture for a short while plays its clips there: its shortest
//  trailer, then its theme videos, each once, with no sound unless he switches it on. Then the
//  top picture moves on to its next title.
//
//  It is the app's own theme player, `ThemeBackdrop`, handed more than one clip. That player still
//  says whether a clip may play at all (the page on screen with nothing over it, the app in front,
//  the system allowing video), and `RemediaThemeFade` still dissolves every clip in and out.
//
//  A film's or a show's own page plays its clips the same way, behind the page, its trailer too.
//  There the server is asked as the page opens, as it always was for a theme video, the trailer
//  waits out the rest and plays once, then each theme video once, and then the page is back on
//  its picture. No page to keep or to move on. Each place has a switch of its own (`RemediaTeasers`).
//
//  A page's clips have a sound button too, on the page's own row of buttons (`RemediaPageSound`):
//  muted at every visit, switched by a press, muted again once focus is off that row, where the
//  clip plays on, and off once the page's last clip is over.
//

import AVFoundation
import Combine
import UIKit

@MainActor
final class RemediaHeroPreview {
    /// Where a title's clips play: in a top picture, or behind the title's own page.
    enum Place { case topPicture, titlePage }

    /// How long a title is rested on before its server is asked anything: a trailer starts after
    /// three seconds of focus. Behind a title's own page, how long the page is open before its
    /// trailer plays.
    static var rest: Duration = .seconds(3)
    /// Where a trailer gives way: a trailer here is kept very short, under a minute.
    static var cut: TimeInterval = 45
    /// A title's clips, in the order they play. A title's own page played a theme video for a title of
    /// any kind, and still does. A test hands in its own.
    static var clips: @MainActor @Sendable (MediaItemRef, Place) async throws -> [RemediaHeroClip] = { title, place in
        try await (MediaProviderRegistry.shared.provider(for: title.providerID) as? JellyfinProvider)?
            .remediaHeroClips(for: title, themesOfAnyKind: place == .titlePage) ?? []
    }
    /// The order a title's own page plays a title's theme videos in, picked for the visit, as the
    /// lookup it had before picked one. A test hands in its own.
    static var shuffled: @MainActor ([RemediaHeroClip]) -> [RemediaHeroClip] = { $0.shuffled() }
    /// The address a clip plays from, or nil when its server cannot play it as the file is.
    static var address: @MainActor @Sendable (RemediaHeroClip) async throws -> URL? = { clip in
        try await (MediaProviderRegistry.shared.provider(for: clip.ref.providerID) as? JellyfinProvider)?
            .remediaHeroURL(for: clip)
    }
    /// A clip gives way this long before its end, so its picture has dissolved by then.
    static var lead: TimeInterval = RemediaMotion.settle + 0.25
    /// How long a clip's picture may stand still before the visit ends on the artwork.
    static var still: Duration = .seconds(3)
    /// How long a clip has to begin to move: what the theme player gives one to show its first picture.
    static var start: Duration = .seconds(15)

    /// What the page's backdrop shows its title's clips in, over the artwork.
    private(set) lazy var view: ThemeVideoBackdropView = {
        let backdrop = ThemeBackdrop(
            resolve: { [weak self] title in try await self?.first(of: title) },
            // Each place reads its own switch (Settings, Appearance): switched off, no clip plays there
            // and the server is asked for none. Only a top picture goes by focus.
            //
            // Beneath the launch film no place plays and the server is asked for nothing. Home takes
            // focus there, so its top title's clip would start in the film's last seconds: a second
            // player, with a sound track of its own, under a picture nobody can see past. The theme
            // player asks again a few times a second, so the title starts over once the film has gone.
            systemAllows: { [weak self, place] in
                guard ThemeBackdrop.systemAllowsVideo, !RemediaLaunchClip.isPlaying else { return false }
                switch place {
                case .topPicture: return self?.focused == true && RemediaTeasers.inHeroRotation
                case .titlePage: return RemediaTeasers.inBackdrop
                }
            })
        backdrop.remediaClip = { [weak self] looper in self?.handed(looper) }
        return ThemeVideoBackdropView(backdrop: backdrop)
    }()

    /// Whether focus is on the top picture. Off it nothing plays, and focus coming back starts the
    /// title over: its rest, then its first clip.
    var focused = false {
        didSet {
            guard focused != oldValue else { return }
            view.backdrop.refresh()
            // Moving away switches sound back off. The clip on its way out is
            // not touched: its sound goes with its picture (`RemediaThemeFade`).
            if !focused { sound = false }
        }
    }
    /// Whether the title's clips have their sound, which a press switches on and off: every clip is
    /// muted unless it was switched on. Off at every start, and off
    /// again when focus leaves the top picture or the app is left; until then it holds for the title's
    /// next clip and for the next title's. A clip that starts reads it (`ThemeBackdrop.remediaSound`).
    /// Behind a title's own page it is off at every visit, and off again once no clip is left there.
    private(set) var sound = false {
        didSet {
            guard sound != oldValue else { return }
            view.backdrop.remediaSound = sound
            offer()
        }
    }
    /// Told whether the page stays on its title: true once a clip's picture shows and moves, false
    /// once the title's last clip is over or its clip is let go.
    var onHold: ((Bool) -> Void)?
    /// Told when a title's clips have all played.
    var onDone: (() -> Void)?

    private typealias Found = (clip: RemediaHeroClip, url: URL, later: [RemediaHeroClip])
    /// The clip in hand, and the title's clips after it.
    private var playing: RemediaHeroClip?
    private var later: [RemediaHeroClip] = []
    /// The clip that follows the one in hand, looked for while that one plays.
    private var next: Task<Found?, Never>?
    /// Counts the clips handed over: what a clip's own watchers go by, so a late one ends nothing.
    private var clip = 0
    private var ended = false
    private var looper: AVPlayerLooper?
    private var clock: Task<Void, Never>?
    private var observers: [NSKeyValueObservation] = []
    private var holds = false {
        didSet {
            guard holds != oldValue else { return }
            onHold?(holds)
            offer()
        }
    }
    private weak var hero: HeroOverlayView?

    private var heard: [AnyCancellable] = []

    private let place: Place

    /// `center` is where the app says it is being left, and tvOS that focus has moved or that a window
    /// has taken the remote. A test hands in its own.
    init(in place: Place = .topPicture, center: NotificationCenter = .default) {
        self.place = place
        heard = [
            center.publisher(for: UIApplication.willResignActiveNotification)
                .sink { [weak self] _ in Task { @MainActor in self?.sound = false } },
            // Focus that has moved off the sound button lets go of one that nothing else keeps, and
            // focus that has left a title's page's row of buttons has moved away.
            center.publisher(for: UIFocusSystem.didUpdateNotification)
                .sink { [weak self] _ in Task { @MainActor in self?.focusMoved() } },
            // A window of its own over a title's page (Who's Watching) is moving away, whatever focus does.
            center.publisher(for: UIWindow.didBecomeKeyNotification)
                .sink { [weak self] note in
                    let window = note.object as? UIWindow
                    Task { @MainActor in self?.tookTheRemote(window) }
                },
            // The launch film has gone: a top picture's eight seconds, which do not run beneath it, begin.
            // The film says so on the default center, whichever center this preview was handed.
            NotificationCenter.default.publisher(for: RemediaLaunchClip.gone)
                .sink { @Sendable [weak self] _ in Task { @MainActor in self?.filmGone() } }
        ]
    }

    /// A press of the sound button: the clip that plays is switched at once, and the clips after it
    /// start the same way. Only a press touches the clip that plays.
    func soundPressed() {
        // Behind a title's own page nothing plays once its last clip is over, so a press with no clip on
        // the layer switches nothing. In a top picture such a press holds for the clip that comes.
        if place == .titlePage, view.backdrop.layer.player == nil { return }
        sound.toggle()
        view.backdrop.layer.player?.isMuted = !sound
    }

    /// The sound button of the top picture in hand (`RemediaHeroSound`): there while a title's clips
    /// hold the page, and for as long as sound is on, so focus can stay on it as the page moves on
    /// to its next title. No clip, no button, but never from under the remote: a button that holds
    /// focus stays until focus is off it. Seen with the remote before it did: a press that switched sound
    /// off between two titles took the button away, focus went to Play, and the next press played
    /// the film.
    private func offer() {
        if place == .titlePage {
            // A title's own page: there while a clip plays behind it. Sound is off once no clip is left,
            // so sound keeps no button there; one that holds focus still stays until focus is off it.
            guard let row else { return }
            let focused = RemediaPageSound.button(in: row)?.isFocused == true
            RemediaPageSound.offer(holds || focused ? sound : nil, in: row) { [weak self] in self?.soundPressed() }
            return
        }
        guard let row = hero?.remediaButtons else { return }
        row.remediaSound(holds || sound || row.soundButton.isFocused ? sound : nil)
    }

    /// The row of buttons of the title's own page, where its sound button goes (`RemediaPageSound`).
    private weak var row: UIStackView?

    /// A title's own page hands over the row its sound button goes on, each time it plays its title's
    /// clips. `nil` when the page lets its clip go: the row has no button then, and sound is off. The
    /// clip on its way out is not touched: its sound goes with its picture (`RemediaThemeFade`).
    func tie(to row: UIStackView?) {
        if let old = self.row, old !== row { RemediaPageSound.offer(nil, in: old) {} }
        self.row = row
        onRow = focusIsOnRow
        if row == nil { sound = false }
        offer()
    }

    /// Whether focus was on the page's row of buttons at tvOS's last word of it.
    private var onRow = false
    private var focusIsOnRow: Bool {
        guard let row, let focused = UIFocusSystem.focusSystem(for: row)?.focusedItem as? UIView else { return false }
        return focused.isDescendant(of: row)
    }

    /// tvOS says focus has moved. Behind a title's own page, focus that was on the page's row of
    /// buttons and is there no more has moved away: down to the rows under
    /// the title, into a menu or a page over this one, to Who's Watching, which a held Play/Pause puts
    /// over the page while its clip plays on. Focus along the row has not. The
    /// page saying so itself at Down left Who's Watching out, and a press in the half second the page
    /// takes to slide down switched sound back on.
    private func focusMoved() {
        if place == .titlePage {
            let now = focusIsOnRow
            if onRow, !now { movedAway() }
            onRow = now
        }
        offer()
    }

    /// Another window has taken the remote. Behind a title's own page, one above the page's own is a
    /// window of its own over the page: Who's Watching, which a held Play/Pause brings up while the
    /// clip plays on. That is moving away whether or not focus has left. Seen with the remote: tvOS left
    /// focus on the page's sound button under Who's Watching, whose window came up with no face in
    /// focus, so the clip kept its sound there and the button still said On afterwards. A window that
    /// is no higher is not over the page. A top picture goes by focus alone, as it did.
    private func tookTheRemote(_ other: UIWindow?) {
        guard place == .titlePage, let other, let mine = view.window, other !== mine,
              other.windowLevel > mine.windowLevel else { return }
        movedAway()
    }

    /// Moved away from a title's page whose clip plays on: focus has left the page's row of buttons,
    /// or a window of its own has come up over the page. The clip is muted here and now, and whatever
    /// plays there next starts muted.
    private func movedAway() {
        sound = false
        view.backdrop.layer.player?.isMuted = true
    }

    deinit {
        clock?.cancel()
        next?.cancel()
    }

    /// Ties the preview to the top picture's cell: focus there lets a clip play, a clip's picture
    /// keeps the page on its title, the title's last clip over moves the page on, and its row's
    /// sound button says and switches whether the clips have their sound.
    func bind(to hero: HeroOverlayView) {
        // A top picture handed over before is let go: its focus is not this preview's any more, no
        // clip keeps its page, and it has no sound button.
        if let old = self.hero, old !== hero {
            (old.remediaFocusChanged, old.remediaPreviewHolds) = (nil, false)
            old.remediaButtons.remediaSound(nil)
        }
        self.hero = hero
        // Beneath the launch film the top picture's eight seconds do not run either: Home takes focus
        // there, so most of them would be gone before the picture can be seen. `filmGone` starts them.
        onHold = { [weak hero] in hero?.remediaPreviewHolds = $0 || RemediaLaunchClip.isPlaying }
        onDone = { [weak hero] in hero?.remediaPreviewEnded() }
        hero.remediaFocusChanged = { [weak self] in self?.focused = $0 }
        // A press counts only while this top picture is the one in hand: one handed over before
        // keeps the handler it was given, and has no say.
        hero.remediaButtons.remediaSoundPressed { [weak self, weak hero] in
            if let self, self.hero === hero { self.soundPressed() }
        }
        focused = hero.remediaHasFocus
        hero.remediaPreviewHolds = holds || RemediaLaunchClip.isPlaying
        offer()
    }

    private func filmGone() { hero?.remediaPreviewHolds = holds }

    /// The theme player's lookup for the title it now wants: the title's first clip, once the title
    /// has been rested on. Cancelled when the title is left, so one left sooner is asked nothing.
    ///
    /// A title's own page asks as it opens, as it always asked for its theme video, and only a trailer
    /// waits: until the page has been open for the rest. A title with no trailer starts its theme video
    /// as soon as the server has answered, as before.
    private func first(of title: MediaItemRef) async throws -> URL? {
        let opened = ContinuousClock.now
        // Every visit to a title's own page starts muted:
        // also one that begins while the clip before is still fading out, when nothing says it was let go.
        if place == .titlePage { sound = false }
        if place == .topPicture { try await Task.sleep(for: Self.rest) }
        var clips = try await Self.clips(title, place)
        if place == .titlePage {
            clips = clips.filter { $0.kind == .trailer } + Self.shuffled(clips.filter { $0.kind == .theme })
        }
        let found = await Self.playable(clips)
        if place == .titlePage, found?.clip.kind == .trailer {
            try await Task.sleep(until: opened + Self.rest, clock: .continuous)
        }
        guard !Task.isCancelled else { return nil }
        (playing, later) = (found?.clip, found?.later ?? [])
        return found?.url
    }

    /// The first of `clips` its server can play as the file is, with the theme videos after it. One
    /// trailer plays, first, and then the theme videos: a title's other trailers only stand in for
    /// one that cannot play as the file is.
    private static func playable(_ clips: [RemediaHeroClip]) async -> Found? {
        for (index, clip) in clips.enumerated() where !Task.isCancelled {
            if let url = try? await address(clip) { return (clip, url, clips[(index + 1)...].filter { $0.kind == .theme }) }
        }
        return nil
    }

    /// The theme player has handed its player a clip, or (nil) has let its clip go.
    private func handed(_ looper: AVPlayerLooper?) {
        clock?.cancel()
        next?.cancel()
        observers = []
        clock = nil
        next = nil
        ended = false
        self.looper = looper
        clip += 1
        guard let looper else {
            // No clip is left behind a title's own page, so there is nothing to hear: its button says so
            // for as long as focus keeps it there.
            if place == .titlePage { sound = false }
            return holds = false
        }
        let clip = clip
        next = Task { [later] in await Self.playable(later) }
        // Never an end time on the item: past a file's own end that holds its last frame.
        let end = playing?.kind == .trailer ? Self.cut : .infinity
        clock = Task { [weak self] in
            var moved = (at: -1.0, since: ContinuousClock.now), begun = false
            while (try? await Task.sleep(for: .milliseconds(100))) != nil {
                // A tick that slept through its clock's end does nothing.
                guard let self, !Task.isCancelled, let player = self.view.backdrop.layer.player else { continue }
                let time = player.currentTime().seconds
                let length = player.currentItem?.duration.seconds ?? .nan
                if time >= min(length.isFinite ? length : .infinity, end) - Self.lead { self.played(clip) }
                // A clip plays once here, so once it moves nothing is made ready for it to come round. A
                // player left to loop reads the file's start again about a second before the clip's end,
                // and for a file larger than it keeps in memory that drops the end it still has to play:
                // the clip froze there and gave way late. Not sooner than this: a looper told to stop
                // before it has put the clip in its player's queue plays nothing.
                if !begun, time > 0 { self.looper?.disableLooping() }
                // The page stays once the clip's picture shows and moves: a first picture that waits,
                // as a clip still loading does, keeps no page.
                begun = begun || time > 0
                if begun, !self.ended, self.view.backdrop.layer.isReadyForDisplay { self.holds = true }
                // A picture that stands still ends the visit on the artwork, and the page's own timer
                // takes over: a clip that stops arriving, or one that is over while its server is slow
                // to name the next. One that has not begun to move has longer: it may be loading.
                if time.isFinite && time != moved.at {
                    moved = (time, .now)
                } else if ContinuousClock.now - moved.since > (begun ? Self.still : Self.start) {
                    // Behind a title's own page a trailer that stands still gives way to the theme video,
                    // which that page showed before it played trailers. One that is giving way already
                    // ends the visit on the picture, as in a top picture: its server is slow to say
                    // where the theme video plays from.
                    // ponytail: a trailer the theme player itself gives up on (no first picture in its 15 s,
                    // or a player that fails) still ends a page's visit on the picture, with no theme video:
                    // that player lets a failed clip go for the visit. If real libraries show it,
                    // `ThemeBackdrop` needs a way to be handed the title's next clip after a failure.
                    if self.place == .titlePage, !self.ended { self.played(clip) } else { self.view.backdrop.remediaPlay(nil) }
                }
            }
        }
        // A clip whose end the clock does not see gives way once it has played to its end: its looper
        // counts that round, though nothing comes round after it.
        observers = [looper.observe(\.loopCount, options: [.new]) { @Sendable [weak self] looper, _ in
            let over = looper.loopCount > 0
            Task { @MainActor in if over { self?.played(clip) } }
        }]
    }

    /// The clip in hand has played once, or a trailer has reached its cut: the title's next clip
    /// takes its place, and after the last one the page is told to move on.
    private func played(_ clip: Int) {
        guard clip == self.clip, !ended, let next else { return }
        ended = true
        Task { [weak self] in
            let found = await next.value
            guard let self, clip == self.clip else { return }
            if let found {
                (playing, later) = (found.clip, found.later)
                clock?.cancel()   // it gives way: what stands still now is a picture that goes
                view.backdrop.remediaPlay(found.url)
            } else if view.backdrop.remediaPlay(nil) {
                holds = false
                // A title's own page is back on its picture, and has no page to move on.
                if place == .topPicture { onDone?() }
            }
        }
    }
}
