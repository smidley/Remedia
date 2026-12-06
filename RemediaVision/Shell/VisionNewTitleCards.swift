// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import Combine
import SwiftUI

/// A small card when a title is added while the app is open, as on the Apple TV: the look a
/// minute apart (`RemediaNewTitlesLook`) and which titles have a card (`RemediaNewTitleCards`)
/// are the shared ones; this gives them the window's answers and shows the card. It stands at the
/// top trailing corner of the browse window, as an ornament above it, so it covers nothing of the
/// window, and it takes no gaze or tap.
@MainActor
enum VisionNewTitles {
    static let look = RemediaNewTitlesLook()
    static let cards = RemediaNewTitleCards()
    static let presenter = VisionNewTitleCardPresenter()

    /// A title, a channel (in the player window or the cinema) or a multiview grid is on screen.
    /// A channel left playing in the Guide's corner is no player, as on the Apple TV.
    static func isPlaying(_ playback: VisionPlaybackController, _ multiview: VisionMultiview) -> Bool {
        playback.session != nil || !multiview.tiles.isEmpty
    }

    /// Gives the look, the cards and the presenter the window's answers. `asking` is whether Who's
    /// Watching is up, `playing` whether a player has the screen; `refresh` reads the servers again.
    static func wire(look: RemediaNewTitlesLook = look, cards: RemediaNewTitleCards = cards,
                     presenter: VisionNewTitleCardPresenter = presenter, browse: BrowseStore,
                     refresh: @escaping () -> Void, asking: @escaping () -> Bool, playing: @escaping () -> Bool) {
        look.mayLook = { RemediaNewTitlesLook.mayLook(inFront: HostPlatform.isForeground(), asking: asking(), playing: playing()) }
        // ponytail: a read the look starts ends in `serversChanged`, which remembers what the server
        // holds once more (one small request); the Apple TV's read is synchronous and skips it.
        look.readAgain = refresh
        look.rowsFailed = { [weak browse] in browse.map { !$0.failures.isEmpty || $0.contentError != nil } ?? false }
        look.tell = { [weak cards] in cards?.heard($0, from: $1) }
        look.forgot = { [weak cards] in cards?.forget() }
        cards.libraries = { [weak browse] in RemediaNetworkCatalog.libraries(browse?.sidebarLibraries ?? [], of: $0) }
        cards.inFront = { UIApplication.shared.applicationState != .background }
        cards.mayShow = { [weak look] in look?.mayLook() ?? false }
        cards.present = { [weak presenter] in presenter?.show($0) }
        cards.clear = { [weak presenter] in presenter?.clear() }
        presenter.mayShow = { [weak look] in
            guard let look else { return false }
            return RemediaNewTitleCards.isSwitchedOn && look.mayLook() && look.server() != nil
        }
    }

    /// Each read of the servers, and a sign-out: the look follows the rows, as
    /// `RemediaLinks.serversChanged` has it on the Apple TV.
    static func serversChanged(signedIn: Bool) {
        look.follow(signedIn: signedIn)
    }
}

/// The cards in turn: one at a time, each for `RemediaNewTitleCard.stay`. While a player, the
/// cinema or Who's Watching has the screen, the card on screen goes at once and the ones behind
/// it wait until they are next told to show.
@MainActor
final class VisionNewTitleCardPresenter: ObservableObject {
    struct Shown: Equatable {
        let card: RemediaNewTitleCard
        let picture: UIImage?
        static func == (a: Shown, b: Shown) -> Bool { a.card == b.card && a.picture === b.picture }
    }

    @Published private(set) var shown: Shown?
    private(set) var waiting: [RemediaNewTitleCard] = []
    var mayShow: () -> Bool = { false }
    var stay: Duration = RemediaNewTitleCard.stay
    /// A picture that takes longer is not waited for: the card comes without it.
    var patience: Duration = RemediaNewTitleCard.patience
    var picture: @MainActor (URL) async -> UIImage? = { await VisionArtworkCache.shared.image(for: $0) }
    /// How long a card takes to come and go, the Apple TV's `RemediaMotion.settle`.
    static let fade: TimeInterval = 0.35
    var reduceMotion: () -> Bool = { UIAccessibility.isReduceMotionEnabled }

    /// A card comes and goes in `fade`; with Reduce Motion it is simply there, and gone.
    static func animation(reduced: Bool) -> Animation? { reduced ? nil : .easeOut(duration: fade) }
    /// It slides in from the side as it fades; with Reduce Motion it does neither.
    static func transition(reduced: Bool) -> AnyTransition { reduced ? .identity : .opacity.combined(with: .offset(x: 24)) }
    private static let glance: Duration = .milliseconds(250)
    private var turn: Task<Void, Never>?

    /// Shows `cards` after any that wait; no more than `RemediaNewTitleCard.most` wait. Handed
    /// none, it gives the ones that wait their turn.
    func show(_ cards: [RemediaNewTitleCard]) {
        waiting = Array((waiting + cards).suffix(RemediaNewTitleCard.most))
        guard turn == nil, !waiting.isEmpty else { return }
        turn = Task { [weak self] in await self?.run() }
    }

    /// Takes the card on screen away, and the ones waiting.
    func clear() {
        waiting = []
        turn?.cancel()
        turn = nil
        shown = nil
    }

    private func run() async {
        while mayShow(), let card = waiting.first {
            let image = await picture(of: card)
            guard !Task.isCancelled else { return }
            guard mayShow() else { break }
            // Newer cards came meanwhile, and this one gave way to them.
            guard waiting.first == card else { continue }
            waiting.removeFirst()
            withAnimation(Self.animation(reduced: reduceMotion())) { shown = Shown(card: card, picture: image) }
            AccessibilityNotification.Announcement("\(String(localized: "NEW")), \(card.name), \(card.line)").post()
            let leaves = ContinuousClock.now + stay
            while ContinuousClock.now < leaves, mayShow() {
                guard (try? await Task.sleep(for: min(Self.glance, leaves - ContinuousClock.now))) != nil else { return }
            }
            // A player or Who's Watching took the screen: the card is gone at once. It was seen.
            guard mayShow() else {
                shown = nil
                break
            }
            withAnimation(Self.animation(reduced: reduceMotion())) { shown = nil }
            guard (try? await Task.sleep(for: .seconds(Self.fade))) != nil else { return }
        }
        turn = nil
    }

    private func picture(of card: RemediaNewTitleCard) async -> UIImage? {
        guard let url = card.picture else { return nil }
        let read = picture
        let patience = patience
        return await RemediaSeerrLists.first(Task { await read(url) }, before: Task { try? await Task.sleep(for: patience) }) ?? nil
    }
}

/// The card: the title's picture, NEW, its name and one line, on glass.
struct VisionNewTitleCardView: View {
    let shown: VisionNewTitleCardPresenter.Shown

    var body: some View {
        HStack(spacing: 18) {
            if let picture = shown.picture {
                Image(uiImage: picture)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: 160, height: 90)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            VStack(alignment: .leading, spacing: 4) {
                Text("NEW")
                    .font(.caption.weight(.bold))
                    .kerning(2)
                    .foregroundStyle(.secondary)
                Text(verbatim: shown.card.name)
                    .font(.headline)
                    .lineLimit(1)
                Text(verbatim: shown.card.line)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(14)
        .frame(width: 460, alignment: .leading)
        .glassBackgroundEffect()
        .accessibilityElement(children: .combine)
    }
}

extension View {
    /// The browse window's card for a title added while the app is open.
    func visionNewTitleCard() -> some View {
        modifier(VisionNewTitleCardOrnament(presenter: VisionNewTitles.presenter))
    }
}

private struct VisionNewTitleCardOrnament: ViewModifier {
    @ObservedObject var presenter: VisionNewTitleCardPresenter
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.ornament(attachmentAnchor: .scene(.topTrailing), contentAlignment: .bottomTrailing) {
            ZStack {
                if let shown = presenter.shown {
                    VisionNewTitleCardView(shown: shown)
                        .transition(VisionNewTitleCardPresenter.transition(reduced: reduceMotion))
                }
            }
            .padding(.bottom, 12)
            .allowsHitTesting(false)
        }
    }
}
