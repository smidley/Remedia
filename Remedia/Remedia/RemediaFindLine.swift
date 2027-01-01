// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import UIKit

/// Find a Line, from a film's or an episode's hold menu: words the viewer remembers, the subtitle lines
/// that hold them, and playback from just before the chosen one.
@MainActor
enum RemediaFindLine {
    enum Outcome {
        case lines([RemediaLineSearch.Line])
        case noSubtitles
        case failed
    }

    /// Playback starts this long before the line.
    private static let lead: TimeInterval = 3
    /// A longer line is cut: the menu is as wide as its widest row.
    private static let lineLength = 46

    private typealias Read = Task<(sourceID: String, cues: [SubtitleCue])?, Error>

    /// Whether the read is over, so a finished one is not waited for on a screen of its own.
    private final class Progress { var read = false }

    static func offer(for item: MediaItem, from host: UIViewController, sourceFrame: CGRect?) {
        guard let server = MediaProviderRegistry.shared.provider(for: item.ref.providerID) as? JellyfinProvider else { return }
        // Read while the words are being typed.
        let progress = Progress()
        let reading: Read = Task {
            defer { progress.read = true }
            return try await server.remediaSubtitleLines(of: item.ref)
        }
        ask(item, server, reading, progress, from: host, sourceFrame: sourceFrame)
    }

    private static func ask(_ item: MediaItem, _ server: JellyfinProvider, _ reading: Read, _ progress: Progress,
                            from host: UIViewController, sourceFrame: CGRect?) {
        guard host.presentedViewController == nil else { return reading.cancel() }
        host.present(TextEntryViewController(
            title: String(localized: "Find a Line"),
            message: String(localized: "Say or type words you remember, then select Search."),
            fieldName: String(localized: "Words"), initialText: "", submitTitle: String(localized: "Search"), allowsEmpty: false,
            onCommit: { [weak host] words in
                guard let host else { return reading.cancel() }
                Task { await show(words, item, server, reading, progress, on: host, sourceFrame: sourceFrame) }
            },
            onCancel: { reading.cancel() }), animated: true)
    }

    private static func show(_ words: String, _ item: MediaItem, _ server: JellyfinProvider, _ reading: Read,
                             _ progress: Progress, on host: UIViewController, sourceFrame: CGRect?) async {
        // A read still going gets a screen of its own: the page under it takes no press, and Menu gives up.
        var waiting: Waiting?
        if !progress.read, host.presentedViewController == nil {
            let screen = Waiting { reading.cancel() }
            waiting = screen
            host.present(screen, animated: true)
        }
        var source: String?
        let outcome: Outcome
        do {
            if let read = try await reading.value {
                source = read.sourceID
                let cues = read.cues
                outcome = .lines(await Task.detached { RemediaLineSearch.lines(matching: words, in: cues) }.value)
            } else {
                outcome = .noSubtitles
            }
        } catch {
            outcome = .failed
        }
        if let waiting {
            guard !waiting.gaveUp else { return }
            await withCheckedContinuation { done in waiting.dismiss(animated: false) { done.resume() } }
        }
        // The page may have gone, have something over it, or be another user's by now.
        guard host.view.window != nil, host.presentedViewController == nil,
              (MediaProviderRegistry.shared.provider(for: item.ref.providerID) as? JellyfinProvider) === server else { return }
        let list = list(outcome, play: { [weak host] time in
            guard let host else { return }
            ProviderPlayer.play(item, fromBeginning: false, sourceID: source, explicitStartOffset: max(0, time - lead),
                                from: host, onDismiss: nil)
        }, again: { [weak host] in
            guard let host else { return }
            if case .failed = outcome { return offer(for: item, from: host, sourceFrame: sourceFrame) }
            ask(item, server, reading, progress, from: host, sourceFrame: sourceFrame)
        })
        host.present(TileMenuPopupViewController(sections: list.rows, sourceFrame: sourceFrame,
                                                 header: TileMenuHeader(title: item.title, detail: list.note)), animated: false)
    }

    /// The menu's rows, and what is said over them when there is no line to choose.
    static func list(_ outcome: Outcome, play: @escaping (TimeInterval) -> Void,
                     again: @escaping () -> Void) -> (note: String?, rows: [[TileMenuAction]]) {
        let retry = [[TileMenuAction(title: "Try Again", systemImage: "arrow.clockwise", handler: again)]]
        switch outcome {
        case .noSubtitles:
            return (String(localized: "This title has no text subtitles."), [[TileMenuAction(title: "OK", systemImage: "checkmark") {}]])
        case .failed:
            return (String(localized: "Couldn't read the subtitles."), retry)
        case .lines(let lines):
            guard !lines.isEmpty else { return (String(localized: "No line holds those words."), retry) }
            return (nil, [lines.map { line in
                let text = line.text.count > lineLength ? line.text.prefix(lineLength - 1) + "…" : line.text
                var row = TileMenuAction(verbatim: text, systemImage: "text.quote") { play(line.time) }
                let time = Duration.seconds(line.time)
                row.detail = time.formatted(.time(pattern: line.time < 3600 ? .minuteSecond : .hourMinuteSecond))
                return row
            }])
        }
    }
}

/// The wait for a title's subtitles: a spinner over the page. Menu leaves it.
private final class Waiting: UIViewController {
    private(set) var gaveUp = false
    private let stop: () -> Void

    init(stop: @escaping () -> Void) {
        self.stop = stop
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .overFullScreen
        modalTransitionStyle = .crossDissolve
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor.black.withAlphaComponent(0.5)
        let spinner = UIActivityIndicatorView(style: .large)
        spinner.color = .white
        spinner.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(spinner)
        NSLayoutConstraint.activate([spinner.centerXAnchor.constraint(equalTo: view.centerXAnchor),
                                     spinner.centerYAnchor.constraint(equalTo: view.centerYAnchor)])
        spinner.startAnimating()
        let menu = UITapGestureRecognizer(target: self, action: #selector(leave))
        menu.allowedPressTypes = [NSNumber(value: UIPress.PressType.menu.rawValue)]
        view.addGestureRecognizer(menu)
    }

    @objc private func leave() {
        gaveUp = true
        stop()
        dismiss(animated: true)
    }
}
