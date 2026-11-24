// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaRequest.swift
//  Remedia
//
//  Request, on the page of a title the library does not have. The app asks the user's Seerr for a
//  film, or for every season of a series. It asks the user first, and a request is not taken
//  back from here. A series that is only announced has no season to ask for: its button says
//  so, and asks Seerr nothing.
//
//  The page makes a pill for such a title (`makeRequestPill` in MediaDetailChromeView). One line
//  marked "Remedia:" there hands that pill here, and while Seerr is connected it is the Request
//  button. Its plus, and the clock the plus becomes once Seerr has taken a request, are drawn by
//  `RemediaRequestMark`, which stands in the pill's icon.
//

import UIKit

@MainActor
enum RemediaRequest {
    enum Outcome: Equatable { case requested, refused, failed }

    /// A card over the page: a question with two answers, or a notice with one.
    struct Card {
        let title: String
        let message: String
        let confirm: String
        /// nil for a notice.
        var cancel: String?
        var onConfirm: () -> Void = {}
    }

    /// Shows a card over the page a view is on: the app's own Yes/No card. A test puts its own here.
    ///
    /// A question opens on Cancel. A request is not taken back from the app, and the press that
    /// opened the card, repeated, must not send one. A notice has one button and opens on it.
    static var show: (Card, UIView) -> Void = { card, view in
        var page = sequence(first: view as UIResponder, next: \.next).first { $0 is UIViewController } as? UIViewController
        while let over = page?.presentedViewController { page = over }
        let popup = ConfirmationPopupViewController(title: card.title, message: card.message, confirmTitle: card.confirm,
                                                    cancelTitle: card.cancel, onConfirm: card.onConfirm)
        popup.opensOnCancel = true
        page?.present(popup, animated: true)
    }

    // MARK: - Asking Seerr

    private nonisolated struct Ask: Encodable, Sendable {
        let mediaType: String
        let mediaId: Int
        /// A series is asked for whole.
        let seasons: String?
    }

    /// Seerr answers with the request it made, or with a line of text. Neither is read.
    private nonisolated struct Taken: Decodable, Sendable {}

    /// Asks Seerr for the title: a film, or every season of a series.
    ///
    /// Seerr answers 201 for a request it took, 202 for a series it has no season left to ask
    /// for, and 409 for a film that is asked for already (measured on 3.5.2). All three leave the
    /// title requested. 403 from a live session is an account that may not request, or one that
    /// has used up its quota.
    static func send(for item: MediaItem, client: RemediaSeerrClient) async -> Outcome {
        guard let tmdb = item.tmdbID else { return .failed }
        let film = item.kind == .movie
        // A user with limits asks only for what was judged theirs to see, and nobody for a kind
        // Seerr does not let them ask for: whatever led to the button.
        guard RemediaSeerrLimits.shared.mayRequest(item.ref.itemID, isFilm: film) else { return .refused }
        do {
            let _: Taken = try await client.post("request", body: Ask(mediaType: film ? "movie" : "tv", mediaId: tmdb,
                                                                     seasons: film ? nil : "all"))
            return .requested
        } catch RemediaSeerrError.failed(status: 409) {
            return .requested
        } catch RemediaSeerrError.refused {
            return .refused
        } catch {
            return .failed
        }
    }

    // MARK: - The words

    /// The question the button asks first. `seasons` is how many the series has, when Seerr has said.
    static func question(for item: MediaItem, seasons: Int?) -> Card {
        let looksFor: String
        switch (item.kind, seasons) {
        case (.movie, _): looksFor = String(localized: "Seerr will look for the film.")
        case (_, 1?): looksFor = String(localized: "Seerr will look for its 1 season.")
        case (_, let count?) where count > 1: looksFor = String(localized: "Seerr will look for all \(count) seasons.")
        default: looksFor = String(localized: "Seerr will look for every season.")
        }
        return Card(title: String(localized: "Request \(item.title)?"), message: looksFor,
                    confirm: String(localized: "Request"), cancel: String(localized: "Cancel"))
    }

    /// What the page says when a request did not end in one.
    static func notice(for outcome: Outcome) -> Card? {
        switch outcome {
        case .requested: nil
        case .refused:
            Card(title: String(localized: "Seerr did not take the request"),
                 message: String(localized: "Your account there may not be allowed to request, or has used up its quota."),
                 confirm: String(localized: "OK"))
        case .failed:
            Card(title: String(localized: "The request did not go through"), message: String(localized: "Try again in a moment."),
                 confirm: String(localized: "OK"))
        }
    }

    /// What the button of a series with no season says on Select. Seerr takes no request for
    /// one: it answers "No seasons available to request" (read in its source).
    static func nothingYet(for item: MediaItem) -> Card {
        Card(title: String(localized: "Nothing to request yet"),
             message: String(localized: "Seerr has no season of \(item.title) to look for yet."), confirm: String(localized: "OK"))
    }

    // MARK: - The button

    /// Makes `pill` the page's Request button, while Seerr is connected. False when it did not
    /// (no Seerr, or a title the library has): the page then shows no such button.
    @discardableResult
    static func take(_ pill: FocusableActionButton, for item: MediaItem) -> Bool {
        guard item.isMetadataOnly, let client = RemediaSeerr.client,
              let content = pill.subviews.compactMap({ $0 as? UIStackView }).first,
              let icon = content.arrangedSubviews.compactMap({ $0 as? UIImageView }).first,
              let label = content.arrangedSubviews.compactMap({ $0 as? UILabel }).first else { return false }
        let button = Button(item: item, client: client, pill: pill, icon: icon, label: label)
        button.draw()
        pill.onPrimaryAction = { button.selected() }   // the button lives as long as its pill
        Task { await button.learn() }
        return true
    }

    /// One page's button: what it reads, and what Select does.
    private final class Button {
        private let item: MediaItem
        private let client: RemediaSeerrClient
        private weak var pill: FocusableActionButton?
        private weak var icon: UIImageView?
        private weak var label: UILabel?
        /// The button's plus and its clock: the mark's own drawing, so that the one can become the other.
        private let mark: RemediaRequestMark
        private var requested = false
        private var sending = false
        private var seasons: Int?

        init(item: MediaItem, client: RemediaSeerrClient, pill: FocusableActionButton, icon: UIImageView, label: UILabel) {
            self.item = item
            self.client = client
            self.pill = pill
            self.icon = icon
            self.label = label
            mark = RemediaRequestMark.stand(in: icon)
        }

        /// A series that is only announced: Seerr has said it has no season with an episode.
        /// Known once Seerr has described the title, a moment after the page opens. A request
        /// made before that waits for it (`send`).
        private var nothingYet: Bool { seasons == 0 && !requested }

        /// `confirming`: Seerr has just taken a request made here, and the plus becomes the clock
        /// where it stands. Any other time the button simply shows what it reads.
        func draw(confirming: Bool = false) {
            // A series with no season keeps its symbol. The plus and the clock are the mark's.
            icon?.image = nothingYet ? UIImage(systemName: "calendar") : nil
            mark.isHidden = nothingYet
            mark.show(requested ? .clock : .plus, morphing: confirming)
            let words = requested ? String(localized: "Requested")
                : nothingYet ? String(localized: "No Seasons Yet") : String(localized: "Request")
            label?.text = words
            // VoiceOver hears the state the button is in.
            pill?.accessibilityLabel = words
        }

        /// What Seerr says of the title: whether somebody has asked for it, and how many seasons it has.
        func learn() async {
            guard let told = try? await RemediaSeerrSource.shared.told(of: item.ref) else { return }
            seasons = told.details.seasons
            if told.details.isRequested { requested = true }
            draw()
        }

        /// Asks first. Requested, or while a request is on its way, Select does nothing. With no
        /// season to ask for it says so, and asks Seerr nothing.
        func selected() {
            guard !requested, !sending, let pill else { return }
            if nothingYet { return RemediaRequest.show(RemediaRequest.nothingYet(for: item), pill) }
            var question = RemediaRequest.question(for: item, seasons: seasons)
            question.onConfirm = { [self] in
                // Seerr may have described the title while the question stood.
                if nothingYet { return selected() }
                sending = true
                Task { await send() }
            }
            RemediaRequest.show(question, pill)
        }

        private func send() async {
            // What Seerr says of a series is on its way since the page opened. The request waits
            // for it, so a series with no season is not asked for: Seerr answers that with "no
            // seasons", which reads like a request it took. A Seerr that will not say is asked anyway.
            if item.kind != .movie, seasons == nil { await learn() }
            if requested || nothingYet {   // somebody asked for it already, or there is nothing to ask for
                sending = false
                return requested ? () : selected()
            }
            let outcome = await RemediaRequest.send(for: item, client: client)
            sending = false
            if outcome == .requested {
                requested = true
                draw(confirming: true)
                RemediaSeerrSource.shared.requested(item.ref)
            } else if let notice = RemediaRequest.notice(for: outcome), let pill {
                RemediaRequest.show(notice, pill)
            }
        }
    }
}
