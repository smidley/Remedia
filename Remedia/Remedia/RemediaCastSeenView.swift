// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import UIKit

/// Beside "Cast & Crew", where the profile watching has seen the person in focus: one poster at the
/// right end of the heading's line and, right-aligned before it, "You watched (name) in (title)" over
/// "as (character)" when the credit names one.
///
/// It hangs on the cast row's header (`hang(on:title:)`, from the header's one marked line in
/// `BelowFoldCollectionView`) and follows focus as the collection page's corner logo does, by
/// `UIFocusSystem.didUpdateNotification`: a cell's own focus calls do not reach a header. Focus on a
/// person of its own collection asks for them; focus elsewhere in that collection empties it; focus
/// out of the collection (a menu, a page over it) leaves it as it is. Held, the remote moves along the
/// row faster than `RemediaMotion.quick` a step: a person focus only passes is not asked for, and the
/// view stays empty until focus rests. An answer for a person no longer in focus is dropped.
final class RemediaCastSeenView: UIView {

    /// Asks where `person` was seen, for `title`. Throws when the answer is not this profile's to show.
    typealias Ask = @MainActor (MediaPerson, MediaItem) async throws -> RemediaCastSeen?

    static let posterSize = CGSize(width: 66, height: 99)
    private static let lineFont = UIFont.systemFont(ofSize: 31, weight: .medium)
    private static let roleFont = UIFont.systemFont(ofSize: 25, weight: .medium)

    var ask: Ask = { person, title in try await RemediaCastSeenView.answer(for: person, on: title) }
    var clock: () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
    /// Images by URL: the app's image cache unless a test says otherwise.
    var picture: @MainActor (URL) async -> UIImage? = { await ImageCacheManager.shared.image(for: $0) }

    private(set) var title: MediaItem?
    /// The person whose line is wanted now; nil when none is.
    private(set) var wanted: MediaPerson?
    /// What is on show: the person and the answer.
    private(set) var shown: (person: MediaPerson, seen: RemediaCastSeen)?
    private var answers: [String: RemediaCastSeen?] = [:]
    private var lastMove: TimeInterval = -.infinity
    private var task: Task<Void, Never>?

    /// What shows, and whether it does: its own alpha. The view's alpha is the page's: it fades the first
    /// row's heading in as it scrolls (`RemediaDetailOrder.fade` sets the alpha of every view of a heading).
    let content = UIView()
    let poster = UIImageView()
    let line = UILabel()
    let role = UILabel()
    private var lineToHeading: NSLayoutConstraint!

    override init(frame: CGRect) {
        super.init(frame: frame)
        translatesAutoresizingMaskIntoConstraints = false
        isUserInteractionEnabled = false
        content.translatesAutoresizingMaskIntoConstraints = false
        content.alpha = 0
        addSubview(content)
        poster.translatesAutoresizingMaskIntoConstraints = false
        poster.contentMode = .scaleAspectFill
        poster.clipsToBounds = true
        poster.layer.cornerRadius = 6
        poster.backgroundColor = UIColor(white: 1, alpha: 0.08)
        for (label, font, color) in [(line, Self.lineFont, UIColor.white),
                                     (role, Self.roleFont, UIColor.white.withAlphaComponent(0.5))] {
            label.translatesAutoresizingMaskIntoConstraints = false
            label.font = font
            label.textColor = color
            label.textAlignment = .right
            label.lineBreakMode = .byTruncatingTail
            content.addSubview(label)
        }
        content.addSubview(poster)
        lineToHeading = line.lastBaselineAnchor.constraint(equalTo: bottomAnchor)
        NSLayoutConstraint.activate([
            content.leadingAnchor.constraint(equalTo: leadingAnchor),
            content.trailingAnchor.constraint(equalTo: trailingAnchor),
            content.topAnchor.constraint(equalTo: topAnchor),
            content.bottomAnchor.constraint(equalTo: bottomAnchor),
            poster.trailingAnchor.constraint(equalTo: trailingAnchor),
            poster.widthAnchor.constraint(equalToConstant: Self.posterSize.width),
            poster.heightAnchor.constraint(equalToConstant: Self.posterSize.height),
            // As drawn: the poster stands from 62 above the heading's baseline to 37 below it.
            poster.bottomAnchor.constraint(equalTo: bottomAnchor, constant: 37),
            line.trailingAnchor.constraint(equalTo: poster.leadingAnchor, constant: -20),
            line.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor),
            role.trailingAnchor.constraint(equalTo: line.trailingAnchor),
            role.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor),
            role.lastBaselineAnchor.constraint(equalTo: bottomAnchor, constant: 18),
            lineToHeading,
        ])
        NotificationCenter.default.addObserver(self, selector: #selector(focusMoved(_:)),
                                               name: UIFocusSystem.didUpdateNotification, object: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("RemediaCastSeenView is not Storyboard-backed") }

    isolated deinit { task?.cancel() }

    // MARK: - On the header

    /// Puts the view on the cast row's header for `title`, or takes it off a header of another row
    /// (`title` nil): headers are reused from row to row. Its bottom is the heading's baseline.
    @discardableResult
    static func hang(on header: UICollectionReusableView, title: MediaItem?, baseline: CGFloat = BelowFoldSectionHeader.castBaseline) -> RemediaCastSeenView? {
        let existing = header.subviews.lazy.compactMap { $0 as? RemediaCastSeenView }.first
        guard let title else {
            existing?.removeFromSuperview()
            return nil
        }
        let view = existing ?? RemediaCastSeenView()
        if existing == nil {
            header.addSubview(view)
            NSLayoutConstraint.activate([
                view.trailingAnchor.constraint(equalTo: header.trailingAnchor),
                // Room for "Cast & Crew" before it; a line longer than this is cut at its end.
                view.widthAnchor.constraint(equalTo: header.widthAnchor, multiplier: 0.72),
                view.bottomAnchor.constraint(equalTo: header.bottomAnchor, constant: -baseline),
                view.heightAnchor.constraint(equalToConstant: 1),
            ])
        }
        view.show(title: title)
        return view
    }

    /// A new title forgets what was asked for the one before.
    func show(title: MediaItem) {
        guard title.ref != self.title?.ref else { return }
        self.title = title
        answers = [:]
        follow(nil)
    }

    // MARK: - Focus

    @objc private func focusMoved(_ note: Notification) {
        guard let rows = superview?.superview as? UICollectionView,
              let context = note.userInfo?[UIFocusSystem.focusUpdateContextUserInfoKey] as? UIFocusUpdateContext,
              let next = context.nextFocusedView, next.isDescendant(of: rows) else { return }
        follow(Self.person(in: next))
    }

    /// The person a cast cell in focus shows, if `view` is one or holds one.
    static func person(in view: UIView) -> MediaPerson? {
        if let cell = view as? CastCell { return cell.remediaPerson }
        for sub in view.subviews { if let person = person(in: sub) { return person } }
        return nil
    }

    /// Focus is on `person` now, or on nothing of the row's (nil).
    func follow(_ person: MediaPerson?) {
        let now = clock()
        let running = now - lastMove < RemediaMotion.quick
        lastMove = now
        guard person?.id != wanted?.id || person == nil else { return }
        wanted = person
        task?.cancel()
        task = nil
        guard let person, let title else { return draw(nil) }
        if !running, let kept = answers[person.id] { return draw(kept.map { (person, $0) }) }
        draw(nil)
        task = Task { [weak self] in
            if running { try? await Task.sleep(for: .seconds(RemediaMotion.quick)) }
            guard !Task.isCancelled, let self, self.wanted?.id == person.id else { return }
            let seen: RemediaCastSeen?
            if let kept = self.answers[person.id] {
                seen = kept
            } else {
                do { seen = try await self.ask(person, title) } catch { return }
                guard self.title?.ref == title.ref else { return }
                self.answers[person.id] = .some(seen)
            }
            guard !Task.isCancelled, self.wanted?.id == person.id else { return }
            self.draw(seen.map { (person, $0) })
        }
    }

    // MARK: - Drawing

    private func draw(_ next: (person: MediaPerson, seen: RemediaCastSeen)?) {
        if next?.person.id == shown?.person.id, next?.seen == shown?.seen { return }
        shown = next
        guard let next else {
            return RemediaMotion.swap(in: content) { self.content.alpha = 0 }
        }
        let roleText = next.seen.role.map { String(localized: "as \($0)") }
        RemediaMotion.swap(in: content) {
            self.line.text = String(localized: "You watched \(next.person.name) in \(next.seen.title)")
            self.role.text = roleText
            self.role.isHidden = roleText == nil
            // With a character under it, the line stands higher, as drawn.
            self.lineToHeading.constant = roleText == nil ? 0 : -22
            self.poster.image = nil
            self.content.alpha = 1
        }
        guard let url = next.seen.item.artwork.poster else { return }
        let person = next.person.id
        Task { [weak self] in
            let image = await self?.picture(url)
            guard let self, self.shown?.person.id == person, self.shown?.seen == next.seen else { return }
            RemediaMotion.swap(in: self.poster) { self.poster.image = image }
        }
    }

    // MARK: - Asking the server

    /// Asks the title's own Jellyfin server, as the profile watching, and gives the answer only while
    /// that sign-in is still the app's: an answer for a profile that has left throws.
    static func answer(for person: MediaPerson, on title: MediaItem,
                       registry: MediaProviderRegistry = .shared) async throws -> RemediaCastSeen? {
        guard let server = registry.provider(for: title.ref.providerID) as? JellyfinProvider else { return nil }
        let show: String? = switch title.kind {
        case .episode: title.grandparentRef?.itemID
        case .season: title.parentRef?.itemID
        default: nil
        }
        let seen = try await server.remediaCastSeen(person, on: title.ref, show: show)
        guard RemediaLinks.isSameSignIn(server, registry.provider(for: title.ref.providerID)) else {
            throw CancellationError()
        }
        return seen
    }
}
