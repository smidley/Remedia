// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import Combine
import SwiftUI

/// Beside "Cast & Crew", where the profile watching has seen the person under the pointer or in
/// focus, or the one whose menu asked (eyes and a pinch give no hover): one poster and "You watched (name) in (title)" over "as (character)" when the credit names
/// one, as the Apple TV's `RemediaCastSeenView`. A person the pointer only passes is not asked for:
/// moves that come within `rest` of each other wait `rest` before asking. An answer for a person no
/// longer wanted, or for a sign-in that is no longer the app's (`RemediaCastSeen.answer`), is dropped.
@MainActor
final class VisionCastSeenModel: ObservableObject {
    typealias Ask = @MainActor (MediaPerson, MediaItem) async throws -> RemediaCastSeen?

    /// How long a move must stand before its person is asked for: the Apple TV's `RemediaMotion.quick`.
    static let rest: TimeInterval = 0.2

    var ask: Ask = { person, title in try await RemediaCastSeen.answer(for: person, on: title) }
    /// Says a line that comes to VoiceOver, which sees nothing come at the heading's end.
    var announce: @MainActor (String) -> Void = { AccessibilityNotification.Announcement($0).post() }
    var clock: () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }

    private(set) var title: MediaItem?
    /// The person whose line is wanted now; nil when none is.
    private(set) var wanted: MediaPerson?
    /// What is on show: the person and the answer.
    @Published private(set) var shown: Shown?
    private var answers: [String: RemediaCastSeen?] = [:]
    private var lastMove: TimeInterval = -.infinity
    private(set) var task: Task<Void, Never>?

    struct Shown: Equatable {
        let person: MediaPerson
        let seen: RemediaCastSeen

        var line: String { String(localized: "You watched \(person.name) in \(seen.title)") }
        var role: String? { seen.role.map { String(localized: "as \($0)") } }
    }

    /// A new title forgets what was asked for the one before.
    func show(title: MediaItem) {
        guard title.ref != self.title?.ref else { return }
        self.title = title
        answers = [:]
        follow(nil)
    }

    /// The pointer or focus is on `person` now, or on nothing of the row's (nil).
    func follow(_ person: MediaPerson?) {
        let now = clock()
        let running = now - lastMove < Self.rest
        lastMove = now
        guard person?.id != wanted?.id || person == nil else { return }
        wanted = person
        task?.cancel()
        task = nil
        guard let person, let title else { return draw(nil) }
        if !running, let kept = answers[person.id] { return draw(kept.map { Shown(person: person, seen: $0) }) }
        draw(nil)
        task = Task { [weak self] in
            if running { try? await Task.sleep(for: .seconds(Self.rest)) }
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
            self.draw(seen.map { Shown(person: person, seen: $0) })
        }
    }

    private func draw(_ next: Shown?) {
        guard next != shown else { return }
        withAnimation(.easeInOut(duration: Self.rest)) { shown = next }
        if let next { announce([next.line, next.role].compactMap { $0 }.joined(separator: ", ")) }
    }
}

/// The line and the poster, right-aligned at the end of the "Cast & Crew" heading.
struct VisionCastSeenLine: View {
    @ObservedObject var model: VisionCastSeenModel
    @EnvironmentObject private var browse: BrowseStore

    var body: some View {
        if let shown = model.shown {
            HStack(alignment: .center, spacing: 16) {
                VStack(alignment: .trailing, spacing: 2) {
                    Text(verbatim: shown.line).font(.headline)
                    if let role = shown.role { Text(verbatim: role).font(.subheadline).foregroundStyle(.secondary) }
                }
                .lineLimit(1)
                .multilineTextAlignment(.trailing)
                VisionImage(url: browse.imageURL(shown.seen.item.artwork.poster, providerID: shown.seen.item.ref.providerID,
                                                 width: 132, height: 198))
                    .frame(width: 66, height: 99)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            }
            .transition(.opacity)
            .accessibilityElement(children: .combine)
        }
    }
}
