// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaCutLine.swift
//  Remedia
//
//  A film kept in several named cuts says, under Play, which cut its page shows and how long that
//  cut runs: "Theatrical · 1h 57m". Select on the line opens the film's versions, each by its cut
//  and its own running time, with "Resume · 38m in" beside the cut that was begun. Choosing one
//  changes the page (the line, what Play says and starts, the facts line) and plays nothing.
//  A film in one version, and one whose files differ only in quality, have no line and keep the
//  plain list of versions (`RemediaCuts.areNamed`).
//
//  The line is a row of the page's own, under its row of buttons. The page's Up and Down are the
//  carousel's (one press from the buttons leads to the rows under the title), so the line says
//  whether it takes one: Down from a button lands on the line, Down from the line goes on to the
//  rows, and Up from the line goes back to Play.
//

import UIKit

@MainActor
final class RemediaCutLine {
    /// The line itself: hidden unless the page's film is in named cuts.
    let button = FocusableActionButton()
    /// The line's place in the page's column. The line is no arranged view of that column itself:
    /// the page's row of buttons is the one stack there that holds buttons.
    private let holder = UIView()
    private let label = UILabel()
    private let chevron = UIImageView(image: UIImage(systemName: "chevron.down"))

    /// The page's film, in its cuts; nil for any other title.
    private(set) var cuts: RemediaCuts?
    private var ref: MediaItemRef?
    /// Told when the cut the page shows changes, or its cuts' resume points were read again.
    var changed: (() -> Void)?

    /// Where the page's next focus update lands, in Play's place, for that one update.
    private(set) weak var armed: UIView?
    private weak var row: UIView?
    /// When focus last moved between the line and the row of buttons.
    private var lastMove: CFTimeInterval = 0
    private var watches: [NSObjectProtocol] = []
    /// Counts what is shown, so a reading for a page that has moved on is dropped.
    private var shown = 0

    static let height: CGFloat = 44
    /// Between the row of buttons and the line.
    static let gap: CGFloat = 14

    init() {
        button.translatesAutoresizingMaskIntoConstraints = false
        button.layer.cornerRadius = Self.height / 2
        button.isHidden = true
        holder.isHidden = true
        holder.addSubview(button)
        button.isAccessibilityElement = true
        button.accessibilityTraits = .button
        button.accessibilityLabel = String(localized: "Version")
        label.font = .systemFont(ofSize: 23, weight: .medium)
        label.textColor = .white
        chevron.tintColor = .white
        chevron.contentMode = .scaleAspectFit
        chevron.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 16, weight: .semibold)
        for view in [label, chevron] as [UIView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            button.addSubview(view)
        }
        NSLayoutConstraint.activate([
            button.heightAnchor.constraint(equalToConstant: Self.height),
            button.leadingAnchor.constraint(equalTo: holder.leadingAnchor),
            button.topAnchor.constraint(equalTo: holder.topAnchor),
            button.bottomAnchor.constraint(equalTo: holder.bottomAnchor),
            button.trailingAnchor.constraint(lessThanOrEqualTo: holder.trailingAnchor),
            label.leadingAnchor.constraint(equalTo: button.leadingAnchor, constant: 22),
            label.centerYAnchor.constraint(equalTo: button.centerYAnchor),
            chevron.leadingAnchor.constraint(equalTo: label.trailingAnchor, constant: 10),
            chevron.trailingAnchor.constraint(equalTo: button.trailingAnchor, constant: -20),
            chevron.centerYAnchor.constraint(equalTo: button.centerYAnchor),
        ])
        // In a column that sizes its views by their content, the place is as wide as the line.
        let hug = holder.trailingAnchor.constraint(equalTo: button.trailingAnchor)
        hug.priority = .fittingSizeLevel
        hug.isActive = true
        button.invertOnFocus = [label, chevron]
        button.onPrimaryAction = { [weak self] in self?.open() }

        let center = NotificationCenter.default
        watches.append(center.addObserver(forName: UIFocusSystem.didUpdateNotification, object: nil, queue: .main) { [weak self] note in
            let context = note.userInfo?[UIFocusSystem.focusUpdateContextUserInfoKey] as? UIFocusUpdateContext
            let (from, to) = (context?.previouslyFocusedView, context?.nextFocusedView)
            MainActor.assumeIsolated { self?.focusMoved(from: from, to: to) }
        })
        // A film that was played, or marked watched, has other resume points than the page read.
        watches.append(center.addObserver(forName: .watchStateChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.readAgain() }
        })
    }

    isolated deinit { watches.forEach(NotificationCenter.default.removeObserver) }

    /// Puts the line into the page's column, under `row`, its row of buttons.
    func place(in column: UIStackView, under row: UIView) {
        self.row = row
        column.setCustomSpacing(Self.gap, after: row)
        column.addArrangedSubview(holder)
    }

    // MARK: - What the page shows

    /// The cuts of `detail`'s film, read beside the page's details, so the page is whole when it shows.
    static func cuts(of detail: MediaItemDetail) async -> RemediaCuts? {
        guard detail.item.kind == .movie,
              let provider = MediaProviderRegistry.shared.provider(for: detail.item.ref.providerID) else { return nil }
        return await RemediaCuts.load(detail, from: provider)
    }

    /// Shows the line for a film in named cuts, and takes it away for any other title (nil).
    func show(_ cuts: RemediaCuts?, of ref: MediaItemRef?) {
        shown &+= 1
        self.cuts = cuts
        self.ref = cuts == nil ? nil : ref
        button.isHidden = cuts == nil
        holder.isHidden = cuts == nil
        label.text = cuts.map { Self.title(of: $0.chosen) }
        button.accessibilityValue = label.text
        if cuts != nil { changed?() }
    }

    /// The film as the cut the page shows: what the page's Play button says and fills its bar by.
    func playing(_ item: MediaItem) -> MediaItem {
        guard let cuts, item.kind == .movie, item.ref == ref else { return item }
        return item.remedia(as: cuts.chosen, keepingPoints: cuts.keepsPoints)
    }

    /// Makes `id` the cut the page shows. Plays nothing.
    func choose(_ id: String) {
        guard var cuts, cuts.chosenID != id else { return }
        cuts.choose(id)
        self.cuts = cuts
        RemediaMotion.swap(in: button) { [self] in
            label.text = Self.title(of: cuts.chosen)
            button.accessibilityValue = label.text
        }
        changed?()
    }

    private func readAgain() {
        guard cuts != nil, let ref, let provider = MediaProviderRegistry.shared.provider(for: ref.providerID) else { return }
        let reading = shown
        Task { [weak self] in
            guard let detail = try? await provider.fullDetail(for: ref),
                  var fresh = await RemediaCuts.load(detail, from: provider),
                  let self, self.shown == reading, let before = self.cuts else { return }
            // The page stays on the cut it shows.
            fresh.choose(before.chosenID)
            guard fresh != before else { return }
            self.cuts = fresh
            self.changed?()
        }
    }

    // MARK: - Words

    /// "Theatrical · 1h 57m": a cut's name and its own running time, which is left out where the server says none.
    static func title(of version: RemediaCuts.Version) -> String {
        [version.name.isEmpty ? nil : version.name, version.runtime.map(MediaDetailChromeView.formatRuntime)]
            .compactMap { $0 }.joined(separator: " · ")
    }

    /// "17m longer", "1h 15m shorter": how far a cut's running time is from the reference's, in the whole
    /// minutes the list shows beside each cut (`formatRuntime` drops the seconds), so the difference agrees with
    /// the column. Nothing where either time is unknown or both show the same minute.
    static func comparison(_ runtime: TimeInterval?, _ reference: TimeInterval?) -> String? {
        guard let runtime, let reference else { return nil }
        let minutes = Int(runtime / 60) - Int(reference / 60)
        guard minutes != 0 else { return nil }
        let amount = MediaDetailChromeView.formatRuntime(TimeInterval(abs(minutes) * 60))
        return minutes > 0 ? String(localized: "\(amount) longer") : String(localized: "\(amount) shorter")
    }

    /// A version's second line: "Resume · 38m in" where it was begun, then what tells two files of one cut apart.
    static func detail(of version: RemediaCuts.Version) -> String {
        let source = version.source
        let resume = version.resume.map { String(localized: "Resume · \(MediaDetailChromeView.formatRuntime($0)) in") }
        let size = source.fileSize.map { bytes -> String in
            let formatter = ByteCountFormatter()
            formatter.allowedUnits = [.useGB, .useMB, .useKB]
            formatter.countStyle = .file
            return formatter.string(fromByteCount: bytes)
        }
        return [resume, source.resolutionBadge, source.rangeBadge,
                source.videoTracks.first.flatMap { VersionPicker.codecName($0.codec) }, source.audioBadge, size]
            .compactMap { $0 }.joined(separator: " · ")
    }

    // MARK: - The list

    /// The list's rows, in the cuts' order: the cut the page shows is ticked, and is where the list opens.
    /// Each cut's running time stands at the row's end, in one column; a row in focus says, before its time,
    /// how far it is from the cut the page shows. Focus only shows: Select chooses.
    func rows() -> [TileMenuAction] {
        guard let cuts else { return [] }
        let reference = cuts.chosen.runtime
        return cuts.versions.map { version in
            let isChosen = version.id == cuts.chosenID
            let time = version.runtime.map(MediaDetailChromeView.formatRuntime)
            let name = version.name.isEmpty ? (time ?? "") : version.name
            var row = TileMenuAction(verbatim: name, systemImage: isChosen ? "checkmark" : "") { [weak self] in
                self?.choose(version.id)
            }
            row.aside = version.name.isEmpty ? nil : time
            row.focusNote = isChosen ? nil : Self.comparison(version.runtime, reference)
            let detail = Self.detail(of: version)
            row.detail = detail.isEmpty ? nil : detail
            row.startsInFocus = isChosen
            return row
        }
    }

    private func open() {
        guard cuts != nil,
              let host = sequence(first: button as UIResponder, next: \.next).first(where: { $0 is UIViewController }) as? UIViewController
        else { return }
        let list = TileMenuPopupViewController(sections: [rows()], sourceFrame: button.convert(button.bounds, to: nil),
                                               header: TileMenuHeader(title: String(localized: "Versions")))
        // The list runs its own entrance from the line.
        host.topmostPresented.present(list, animated: false)
    }

    // MARK: - Up and Down

    private var focused: UIView? { UIFocusSystem.focusSystem(for: button)?.focusedItem as? UIView }
    private var focusIsInRow: Bool { row.map { focused?.isDescendant(of: $0) ?? false } ?? false }
    /// tvOS moves focus on a press before the page hears of the press: a move this young is that press's own.
    private var justMoved: Bool { CACurrentMediaTime() - lastMove < 0.06 }

    private func focusMoved(from: UIView?, to: UIView?) {
        guard let row else { return }
        let rowToLine = to === button && (from?.isDescendant(of: row) ?? false)
        let lineToRow = from === button && (to?.isDescendant(of: row) ?? false)
        if rowToLine || lineToRow { lastMove = CACurrentMediaTime() }
    }

    /// Down at the page's top. True when the press is the line's: focus goes from a button to the
    /// line, or tvOS has just put it there. False from the line itself, which leads on to the rows.
    func takesDown() -> Bool {
        guard cuts != nil, button.isUserInteractionEnabled else { return false }
        if button.isFocused { return justMoved }
        guard focusIsInRow else { return false }
        move(to: button)
        return true
    }

    /// Up at the page's top. True when the press is the line's: focus goes from the line back to
    /// Play, or tvOS has just taken it to a button.
    func takesUp() -> Bool {
        guard cuts != nil, button.isUserInteractionEnabled else { return false }
        if button.isFocused {
            move(to: nil)
            return true
        }
        return focusIsInRow && justMoved
    }

    /// Asks whoever sends the page's focus to Play to send it to `view` this once, or to Play (nil).
    private func move(to view: UIView?) {
        armed = view
        let asked = sequence(first: button as UIResponder, next: \.next)
            .first { $0 is UICollectionViewCell || $0 is UIViewController } as? UIFocusEnvironment
        asked?.setNeedsFocusUpdate()
        asked?.updateFocusIfNeeded()
        armed = nil
    }
}
