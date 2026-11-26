// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaRequest.swift
//  Remedia
//
//  Request, on the page of a title the library does not have. The app asks the user's Seerr for a
//  film, or for a series: every season it can be asked for, or the seasons chosen from a list.
//  It asks the user first, and a request is not taken back from here. A series that is only
//  announced has no season to ask for: its button says so, and asks Seerr nothing.
//
//  The page makes a pill for such a title (`makeRequestPill` in MediaDetailChromeView). One line
//  marked "Remedia:" there hands that pill here, and while Seerr is connected it is the Request
//  button. Its plus, and the clock the plus becomes once Seerr has taken a request, are drawn by
//  `RemediaRequestMark`, which stands in the pill's icon.
//
//  The question's card has Choose Seasons… under its two answers where the series has more than
//  one season to ask for and Seerr takes a request for some. It opens the list of the series'
//  seasons (`RemediaSeasonChoiceViewController`), each ticked that can be asked for.
//
//  A show the library has in part has no such pill: its page is the library's own. A second line
//  marked "Remedia:" there gives its row a button for the seasons Seerr still takes a request
//  for (`offerMore`), which the row lists behind More.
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
        /// A third button under the two answers, and what it does once the card has closed. nil: none.
        var choose: String?
        var onChoose: () -> Void = {}
    }

    /// A list of a series' seasons to choose from.
    struct Choice {
        /// The series' name.
        let name: String
        let seasons: [RemediaSeerrSeason]
        /// The seasons ticked as the list opens.
        let chosen: Set<Int>
        /// Each change of what is ticked.
        var onChange: (Set<Int>) -> Void = { _ in }
        /// Request, with the ticked seasons in order, once the list has closed.
        var onRequest: ([Int]) -> Void = { _ in }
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
        if let choose = card.choose {
            let under = PopupPillButton(title: choose, destructive: false) { [weak popup] in
                popup?.dismiss(animated: true) { card.onChoose() }
            }
            under.heightAnchor.constraint(equalToConstant: 72).isActive = true
            popup.footer = under
        }
        page?.present(popup, animated: true)
    }

    /// Shows the list of a series' seasons over the page a view is on. A test puts its own here.
    static var list: (Choice, UIView) -> Void = { choice, view in
        var page = sequence(first: view as UIResponder, next: \.next).first { $0 is UIViewController } as? UIViewController
        while let over = page?.presentedViewController { page = over }
        page?.present(RemediaSeasonChoiceViewController(choice: choice), animated: true)
    }

    // MARK: - Asking Seerr

    private nonisolated struct Ask: Encodable, Sendable {
        /// A series is asked for whole, or by the numbers of its seasons.
        enum Seasons: Encodable, Sendable {
            case all, numbered([Int])

            func encode(to encoder: Encoder) throws {
                var value = encoder.singleValueContainer()
                switch self {
                case .all: try value.encode("all")
                case .numbered(let numbers): try value.encode(numbers)
                }
            }
        }

        let mediaType: String
        let mediaId: Int
        let seasons: Seasons?
    }

    /// Seerr answers with the request it made, or with a line of text. Neither is read.
    private nonisolated struct Taken: Decodable, Sendable {}

    /// Asks Seerr for the title: a film, or a series. `seasons` are the numbers of the seasons
    /// to ask for, and nil is every season Seerr can be asked for.
    ///
    /// Seerr answers 201 for a request it took, 202 for a series it has none of those seasons
    /// left to ask for, and 409 for a film that is asked for already (measured on 3.5.2). All
    /// three leave the title requested. 403 from a live session is an account that may not
    /// request, or one that has used up its quota. Seerr takes any number for a season (99,
    /// measured), so only numbers it listed are sent here, and never its specials.
    static func send(for item: MediaItem, client: RemediaSeerrClient, seasons: [Int]? = nil) async -> Outcome {
        guard let tmdb = item.tmdbID else { return .failed }
        let film = item.kind == .movie
        // A user with limits asks only for what was judged theirs to see, and nobody for a kind
        // Seerr does not let them ask for: whatever led to the button.
        guard RemediaSeerrLimits.shared.mayRequest(item.ref.itemID, isFilm: film) else { return .refused }
        let numbers = seasons.map { Set($0.filter { $0 > 0 }).sorted() }
        if let numbers, numbers.isEmpty { return .failed }
        do {
            let _: Taken = try await client.post("request", body: Ask(mediaType: film ? "movie" : "tv", mediaId: tmdb,
                                                                     seasons: film ? nil : numbers.map(Ask.Seasons.numbered) ?? .all))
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

    /// The question for a series whose seasons Seerr has listed: every season as before, and
    /// otherwise the seasons that are left to ask for.
    static func question(for item: MediaItem, regular seasons: [RemediaSeerrSeason]) -> Card {
        let open = seasons.open
        guard open.count < seasons.count else { return question(for: item, seasons: seasons.count) }
        let looksFor = open.count == 1 ? String(localized: "Seerr will look for season \(open[0]).")
            : String(localized: "Seerr will look for the other \(open.count) seasons.")
        return Card(title: String(localized: "Request more of \(item.title)?"), message: looksFor,
                    confirm: String(localized: "Request"), cancel: String(localized: "Cancel"))
    }

    /// What the button says once Seerr has taken a request for `numbers`: which seasons, while
    /// some are left to ask for.
    static func words(asked numbers: [Int], leavingSome: Bool) -> String {
        guard leavingSome, let first = numbers.first else { return String(localized: "Requested") }
        return numbers.count == 1 ? String(localized: "Season \(first) Requested") : String(localized: "\(numbers.count) Seasons Requested")
    }

    /// What the list's button says with `numbers` ticked.
    static func confirm(choosing numbers: Set<Int>) -> String {
        switch numbers.count {
        case 0: String(localized: "Request")
        case 1: String(localized: "Request Season \(numbers.first ?? 0)")
        default: String(localized: "Request \(numbers.count) Seasons")
        }
    }

    /// What the page says when a request did not end in one. With `retry`, a request that did not
    /// go through is a question: Try Again sends the same request once more.
    static func notice(for outcome: Outcome, retry: (() -> Void)? = nil) -> Card? {
        switch outcome {
        case .requested: nil
        case .refused:
            Card(title: String(localized: "Seerr did not take the request"),
                 message: String(localized: "Your account there may not be allowed to request, or has used up its quota."),
                 confirm: String(localized: "OK"))
        case .failed:
            if let retry {
                Card(title: String(localized: "The request did not go through"), message: String(localized: "Try again in a moment."),
                     confirm: String(localized: "Try Again"), cancel: String(localized: "Cancel"), onConfirm: retry)
            } else {
                Card(title: String(localized: "The request did not go through"), message: String(localized: "Try again in a moment."),
                     confirm: String(localized: "OK"))
            }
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
        let button = Button(item: item, client: client, over: pill, face: Button.Face(pill: pill, icon: icon, label: label))
        button.draw()
        pill.onPrimaryAction = { button.selected() }   // the button lives as long as its pill
        Task { await button.learn() }
        return true
    }

    // MARK: - A show the library has in part

    /// The glyph of a library show's button for its missing seasons, which `RemediaDetailRow`
    /// lists behind More as Request More Seasons….
    static let moreSeasonsGlyph = "plus.rectangle.on.rectangle"
    static let moreSeasonsID = "remedia.requestMoreSeasons"

    /// A show of the library that Seerr still takes a request for a season of gets a round
    /// button on its page's row, once Seerr has said so. `make` is the page's own maker of a round
    /// button.
    ///
    /// Nothing is offered, and Seerr is not asked, without a Seerr connection, without the show's
    /// TMDB id, or to a user Seerr does not let ask for series. A user with limits is offered
    /// nothing unless what Seerr says of the series is inside them: `RemediaSeerrSource` judges
    /// it as it judges any title of Seerr's, and answers for none over the limit.
    static func offerMore(in row: UIStackView, for item: MediaItem, make: @escaping (String) -> FocusableActionButton) {
        guard item.kind == .show, !item.isMetadataOnly, let client = RemediaSeerr.client, RemediaSeerr.mayRequest(films: false),
              let tmdb = item.externalIDs?["tmdb"].flatMap({ Int($0) }) else { return }
        let seerrs = MediaItem(
            ref: MediaItemRef(providerID: RemediaSeerrRows.providerID, itemID: TMDBMediaMapper.encodeItemID(tmdbId: tmdb, type: .tv)),
            kind: .show, title: item.title, sortTitle: nil, overview: nil, year: item.year, runtime: nil,
            parentRef: nil, grandparentRef: nil, episodeNumber: nil, seasonNumber: nil, childProgress: nil,
            userState: MediaUserState(isPlayed: false, viewOffset: 0, isFavorite: false, lastViewedAt: nil),
            artwork: MediaArtwork(poster: nil, backdrop: nil, thumbnail: nil, logo: nil), parentArtwork: nil, grandparentArtwork: nil)
        // The row is built again for each title the page shows: its first button says whose it is.
        let first = row.arrangedSubviews.first
        Task { [weak row] in
            guard let told = try? await RemediaSeerrSource.shared.told(of: seerrs.ref),
                  told.details.regularSeasons?.open.isEmpty == false, let row, row.arrangedSubviews.first === first,
                  !row.arrangedSubviews.contains(where: { $0.accessibilityIdentifier == moreSeasonsID }) else { return }
            let round = make(moreSeasonsGlyph)
            round.accessibilityIdentifier = moreSeasonsID
            round.accessibilityLabel = String(localized: "Request More Seasons…")
            let button = Button(item: seerrs, client: client, over: round, face: nil)
            button.heard(told)
            // The page has no Request button to say what was asked for, so a card says it. With no
            // season left to ask for, the line leaves More's list.
            button.onTaken = { [weak round] words, someLeft in
                guard let round else { return }
                show(Card(title: words, message: item.title, confirm: String(localized: "OK")), round)
                if !someLeft { round.removeFromSuperview() }
            }
            round.onPrimaryAction = { button.selected() }   // the button lives as long as its round one
            row.insertArrangedSubview(round, at: RemediaPageSound.place(in: row))
            RemediaDetailRow.collapse(row)
        }
    }

    /// One page's button: what it reads, and what Select does.
    private final class Button {
        /// The page's pill, with its icon and its word. A library show's button has none.
        struct Face {
            weak var pill: FocusableActionButton?
            weak var icon: UIImageView?
            weak var label: UILabel?
        }

        /// The title as Seerr knows it.
        private let item: MediaItem
        private let client: RemediaSeerrClient
        /// The view the cards are shown over.
        private weak var over: UIView?
        private let face: Face?
        /// The button's plus and its clock: the mark's own drawing, so that the one can become the other.
        private let mark: RemediaRequestMark?
        /// A film that is asked for, or a series whose seasons Seerr did not list.
        private var requested = false
        private var sending = false
        private var seasons: Int?
        /// A series' seasons, each with whether it can be asked for. nil: Seerr has not listed them.
        private var regular: [RemediaSeerrSeason]?
        /// Whether Seerr takes a request for some of a series' seasons.
        private var partial = true
        /// What the list last had ticked: a request that failed, or was put off, finds it there again.
        private var chosen: Set<Int>?
        /// The seasons a request made here was taken for, while some are still left to ask for.
        private var lately: [Int] = []
        /// A request made here was taken: the button's words for it, and whether a season is left.
        var onTaken: ((_ words: String, _ someLeft: Bool) -> Void)?

        init(item: MediaItem, client: RemediaSeerrClient, over: UIView, face: Face?) {
            self.item = item
            self.client = client
            self.over = over
            self.face = face
            mark = face?.icon.map(RemediaRequestMark.stand(in:))
        }

        /// A series that is only announced: Seerr has said it has no season with an episode.
        /// Known once Seerr has described the title, a moment after the page opens. A request
        /// made before that waits for it (`send`).
        private var nothingYet: Bool { seasons == 0 && !requested }

        /// The seasons Seerr takes a request for.
        private var open: [Int] { regular?.open ?? [] }

        /// Nothing is left to ask for: the title is asked for, or every season is there or asked for.
        private var allAsked: Bool { requested || (regular.map { !$0.isEmpty && $0.open.isEmpty } ?? false) }

        /// `confirming`: Seerr has just taken a request made here, and the plus becomes the clock
        /// where it stands. Any other time the button simply shows what it reads.
        func draw(confirming: Bool = false) {
            // A series with no season keeps its symbol. The plus and the clock are the mark's.
            face?.icon?.image = nothingYet ? UIImage(systemName: "calendar") : nil
            mark?.isHidden = nothingYet
            mark?.show(allAsked || !lately.isEmpty ? .clock : .plus, morphing: confirming)
            let words = allAsked ? String(localized: "Requested")
                : nothingYet ? String(localized: "No Seasons Yet")
                : lately.isEmpty ? String(localized: "Request") : RemediaRequest.words(asked: lately, leavingSome: true)
            face?.label?.text = words
            // VoiceOver hears the state the button is in.
            face?.pill?.accessibilityLabel = words
        }

        /// What Seerr says of the title: whether somebody has asked for it, and its seasons.
        func learn() async {
            guard let told = try? await RemediaSeerrSource.shared.told(of: item.ref) else { return }
            heard(told)
        }

        func heard(_ told: RemediaSeerrSource.Told) {
            seasons = told.details.seasons
            regular = item.kind == .movie ? nil : told.details.regularSeasons
            partial = told.choosesSeasons
            // A series whose seasons are listed is asked for when none of them is left to ask for.
            if told.details.isRequested, regular?.isEmpty ?? true { requested = true }
            draw()
        }

        /// Asks first. With nothing left to ask for, or while a request is on its way, Select does
        /// nothing. With no season to ask for it says so, and asks Seerr nothing.
        func selected() {
            guard !allAsked, !sending, let over else { return }
            if nothingYet { return RemediaRequest.show(RemediaRequest.nothingYet(for: item), over) }
            var question = regular.map { RemediaRequest.question(for: item, regular: $0) }
                ?? RemediaRequest.question(for: item, seasons: seasons)
            question.onConfirm = { [self] in
                // Seerr may have described the title while the question stood.
                if nothingYet { return selected() }
                begin(nil)
            }
            // One season is no choice, and Seerr's admin may want series asked for whole.
            if partial, open.count > 1 {
                question.choose = String(localized: "Choose Seasons…")
                question.onChoose = { [self] in choose() }
            }
            RemediaRequest.show(question, over)
        }

        /// The list of the series' seasons: ticked as it was left, or every season that can be asked for.
        private func choose() {
            guard let regular, !sending, let over else { return }
            let open = Set(open)
            // What was ticked last time, as far as it can still be asked for; else every season that can.
            let kept = chosen?.intersection(open) ?? []
            RemediaRequest.list(Choice(name: item.title, seasons: regular, chosen: kept.isEmpty ? open : kept,
                                       onChange: { [self] in chosen = $0 }, onRequest: { [self] in begin($0) }), over)
        }

        /// Sends a request, unless one is on its way. `numbers`: the seasons, or nil for all.
        private func begin(_ numbers: [Int]?) {
            guard !sending else { return }
            sending = true
            Task { await send(numbers) }
        }

        private func send(_ numbers: [Int]?) async {
            // What Seerr says of a series is on its way since the page opened. The request waits
            // for it, so a series with no season is not asked for: Seerr answers that with "no
            // seasons", which reads like a request it took. A Seerr that will not say is asked anyway.
            if item.kind != .movie, seasons == nil { await learn() }
            if allAsked || nothingYet {   // somebody asked for it already, or there is nothing to ask for
                sending = false
                return allAsked ? () : selected()
            }
            // Only a season Seerr still takes a request for is sent, whenever it was ticked: Seerr
            // itself takes any number.
            let numbers = regular == nil ? numbers : numbers.map { $0.filter(open.contains) }
            let outcome = await RemediaRequest.send(for: item, client: client, seasons: numbers)
            sending = false
            if outcome == .requested {
                let taken = numbers ?? open
                regular = regular.map { $0.map { season in
                    var season = season
                    if season.state == .open, taken.contains(season.number) { season.state = .requested }
                    return season
                } }
                if regular == nil { requested = true }
                lately = allAsked ? [] : taken
                chosen = nil
                draw(confirming: true)
                RemediaSeerrSource.shared.requested(item.ref, seasons: numbers)
                onTaken?(RemediaRequest.words(asked: taken, leavingSome: !allAsked), !allAsked)
            } else if let over, let notice = RemediaRequest.notice(for: outcome, retry: outcome == .failed ? { [self] in begin(numbers) } : nil) {
                // The seasons that were ticked stay ticked: the list opens on them again.
                RemediaRequest.show(notice, over)
            }
        }
    }
}
