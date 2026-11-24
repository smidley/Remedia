// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaWatchedButton.swift
//  Remedia
//
//  The Watched button under a title, which explains its action and confirms it. The page
//  draws a plain tick on a title that is not watched, which reads as a mark that
//  is already there; it changed the glyph before the server had answered, and said nothing when the
//  server refused. So:
//
//  - While the button holds focus, a line after the row's last button says what a press will do, in
//    the long-press menu's words: "Mark as Watched", "Mark as Unwatched".
//  - A press changes the glyph and the line at once, and then asks the server. A refused mark is
//    put back, and the line's place says why for three seconds, wherever focus is by then. Taken or
//    refused, every surface that shows watch state is then told to read the server again, as
//    before: a mark the server took though its answer was lost is shown that way, on this page too.
//  - While a write is out, a second press is ignored.
//  - VoiceOver hears the action as the button's label and the title's mark as its value.
//
//  The page (`MediaDetailChromeView`) keeps its own mark and builds its button again for each title.
//  It says which button shows which mark (`show`) and hands a press over (`mark`). A write outlives
//  its page: it still tells every surface when it ends, and touches no page that has gone or shows
//  another title.
//
//  The line stands at the row's end and not under the button: right under the buttons a film's page
//  has the name of its first row (its collection's, or "Related").
//

import Combine
import UIKit

@MainActor
final class RemediaWatchedButton {
    /// How long a refused write is said. A test shortens it.
    static var failureStays: Duration = .seconds(3)

    /// The page's two glyphs. `RemediaDetailRow` keeps the button on the row by their names.
    static func glyph(watched: Bool) -> String { watched ? "checkmark.circle.fill" : "checkmark" }

    /// What a press will do.
    static func action(watched: Bool) -> String {
        watched ? String(localized: "Mark as Unwatched") : String(localized: "Mark as Watched")
    }

    /// The title's mark, as VoiceOver says it.
    static func state(watched: Bool) -> String {
        watched ? String(localized: "Watched") : String(localized: "Unwatched")
    }

    /// What the line says: a refused write for as long as it is said, wherever focus is, and
    /// otherwise what a press will do, only while the button holds focus.
    static func caption(watched: Bool, focused: Bool, failure: String?) -> String? {
        failure ?? (focused ? action(watched: watched) : nil)
    }

    private weak var button: FocusableActionButton?
    private var watched = false
    /// True from a press until the server has answered it.
    private(set) var isWriting = false
    private var failure: String?
    private var failureEnds: Task<Void, Never>?
    private var focusMoves: AnyCancellable?
    private let line = RemediaWatchedCaption()

    init() {
        focusMoves = NotificationCenter.default.publisher(for: UIFocusSystem.didUpdateNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.refresh() }
    }

    /// `button` shows the mark `watched`. Call wherever the page sets its mark, and with each button
    /// it builds: a new one is another title's, and nothing said of the one before holds for it. The
    /// server's word of the same title, read again, changes the glyph and leaves a refusal said.
    func show(_ watched: Bool, on button: FocusableActionButton?) {
        let changed = button !== self.button || watched != self.watched
        if button !== self.button {
            self.button = button
            isWriting = false
            say(nil)
        }
        self.watched = watched
        if let button {
            button.accessibilityLabel = Self.action(watched: watched)
            button.accessibilityValue = Self.state(watched: watched)
            let glyph = Self.glyph(watched: watched)
            if changed { RemediaMotion.swap(in: button) { button.setIcon(glyph) } }
        }
        refresh()
    }

    /// A press that asks for `target`, where the page shows `before`. `set` is the page's own: it
    /// keeps the mark and shows it. The mark changes at once, and goes back if the server refuses.
    func mark(_ target: Bool, of item: MediaItem, from before: Bool, set: @escaping @MainActor (Bool) -> Void) {
        isWriting = true
        say(nil)
        set(target)
        let pressed = button
        Task { [weak self, weak pressed] in
            let refused = await RemediaWatchedButton.write(target, of: item)
            // A page that has gone, or shows another title by now, is not this write's to touch.
            if let page = self, page.stillShows(pressed) {
                page.isWriting = false
                if let refused {
                    page.say(RemediaServerReads.words(for: refused))
                    set(before)
                }
            }
            // Every surface that shows watch state reads the server again, as after the player:
            // page or no page, taken or refused. A mark the server took though its answer was lost
            // is then shown, on this page too.
            NotificationCenter.default.post(name: .watchStateChanged, object: nil)
        }
    }

    /// Whether `pressed` is still the page's button, on its row.
    private func stillShows(_ pressed: FocusableActionButton?) -> Bool {
        pressed != nil && pressed === button && pressed?.superview != nil
    }

    /// Asks the title's server. nil: it took the mark. A title whose server is not signed in was
    /// not reached.
    private static func write(_ watched: Bool, of item: MediaItem) async -> Error? {
        guard let server = MediaProviderRegistry.shared.provider(for: item.ref.providerID) else {
            return MediaProviderError.unreachable
        }
        do {
            if watched { try await server.markPlayed(item.ref) } else { try await server.markUnplayed(item.ref) }
            return nil
        } catch {
            return error
        }
    }

    /// Says a refused write for `failureStays`, and to VoiceOver. nil takes back what is said.
    /// Whoever calls shows it (`refresh`).
    private func say(_ words: String?) {
        failureEnds?.cancel()
        failureEnds = nil
        failure = words
        guard let words else { return }
        UIAccessibility.post(notification: .announcement, argument: words)
        failureEnds = Task { [weak self] in
            try? await Task.sleep(for: RemediaWatchedButton.failureStays)
            guard !Task.isCancelled, let self else { return }
            self.failure = nil
            self.refresh()
        }
    }

    /// Shows what `caption` says, and nothing once the button is off its row.
    private func refresh() {
        let line = self.line
        guard let button, let row = button.superview,
              let words = Self.caption(watched: watched, focused: button.isFocused, failure: failure) else {
            if line.alpha != 0 { RemediaMotion.animate(RemediaMotion.quick) { line.alpha = 0 } }
            return
        }
        line.stand(after: row)
        if line.alpha == 0 {
            line.text = words
            RemediaMotion.animate(RemediaMotion.quick) { line.alpha = 1 }
        } else if line.text != words {
            RemediaMotion.swap(in: line) { line.text = words }
        }
    }
}

/// The line at the end of the row of buttons. It is as large as its words, takes no focus and no
/// press, and stands beside the row, not on it: it is over no button, and no button moves for it.
final class RemediaWatchedCaption: UILabel {
    /// From the row's last button: the gap between two of the row's buttons.
    static let gap = HeroPillButton.rowGap

    init() {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        // VoiceOver hears the action from the button itself, and a refused write as it is said.
        isAccessibilityElement = false
        font = .systemFont(ofSize: 25, weight: .medium)   // the size of the page's own small lines
        textColor = .white
        alpha = 0
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("RemediaWatchedCaption is not Storyboard-backed") }

    /// Stands after `row`'s last button, level with the row, in the view the row is in.
    func stand(after row: UIView) {
        guard superview == nil, let band = row.superview else { return }
        band.addSubview(self)
        NSLayoutConstraint.activate([
            leadingAnchor.constraint(equalTo: row.trailingAnchor, constant: Self.gap),
            centerYAnchor.constraint(equalTo: row.centerYAnchor),
        ])
    }
}
