// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import UIKit

/// Three short questions, then up to three titles that can be played now. The library is
/// loaded alongside the questions; it is the same user-scoped listing the Moods row reads.
@MainActor
final class RemediaFunnelViewController: UIViewController, MenuBackHandling {
    private enum Step { case kind, time, finish, mood, results }
    private let server: JellyfinProvider
    private var step: Step = .kind
    private var choices = RemediaDecisionFunnel.Choices()
    /// How many of the three questions, from the first, have an answer in `choices` that still stands. A
    /// question that comes back shows the answer it was given: in focus, and with a tick.
    private var answered = 0
    private let seed = UInt64.random(in: .min ... .max)
    /// The clock times the Finish by question offers. Kept while its answer stands, so Back finds the tick.
    private var offered: [Date] = []
    /// Titles already offered in this visit. A later batch under a deadline is searched again from a fresh clock, without these.
    private var shown = Set<MediaItemRef>()
    private var catalog: Task<[RemediaNetworkTitle], Error>?
    private var request: Task<Void, Never>?
    private var search: RemediaFunnelSearch?
    private var generation = 0
    private var picks: [RemediaDecisionFunnel.Pick] = []
    private var hasMore = false
    private var loading = false
    private var failed = false

    private let heading = UILabel()
    private let explanation = UILabel()
    private let content = UIStackView()
    private let actions = UIStackView()
    private let spinner = UIActivityIndicatorView(style: .large)
    private weak var preferred: UIView?

    init(server: JellyfinProvider) {
        self.server = server
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .fullScreen
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Not Storyboard-backed") }

    deinit {
        catalog?.cancel()
        request?.cancel()
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(red: 0.035, green: 0.045, blue: 0.075, alpha: 1)
        view.accessibilityIdentifier = "remedia.funnel"
        heading.font = .systemFont(ofSize: 48, weight: .bold)
        heading.textColor = .white
        heading.textAlignment = .center
        heading.numberOfLines = 2
        explanation.font = .systemFont(ofSize: 26)
        explanation.textColor = .lightGray
        explanation.textAlignment = .center
        explanation.numberOfLines = 2
        content.axis = .horizontal
        content.spacing = 36
        content.distribution = .fillEqually
        actions.axis = .horizontal
        actions.spacing = 32
        actions.distribution = .fillEqually
        for child in [heading, explanation, content, actions, spinner] as [UIView] {
            child.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(child)
        }
        let safe = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            heading.topAnchor.constraint(equalTo: safe.topAnchor, constant: 45),
            heading.leadingAnchor.constraint(equalTo: safe.leadingAnchor, constant: 70),
            heading.trailingAnchor.constraint(equalTo: safe.trailingAnchor, constant: -70),
            explanation.topAnchor.constraint(equalTo: heading.bottomAnchor, constant: 20),
            explanation.leadingAnchor.constraint(equalTo: heading.leadingAnchor),
            explanation.trailingAnchor.constraint(equalTo: heading.trailingAnchor),
            content.centerYAnchor.constraint(equalTo: view.centerYAnchor, constant: 25),
            content.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            content.widthAnchor.constraint(equalTo: safe.widthAnchor, constant: -160),
            content.heightAnchor.constraint(equalToConstant: 500),
            actions.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            actions.bottomAnchor.constraint(equalTo: safe.bottomAnchor, constant: -45),
            actions.heightAnchor.constraint(equalToConstant: 72),
            // 60% of the screen, wider only when the buttons' words need it: the picks have four buttons since
            // Home joined Back, and at 60% "Change choices" lost its last letters (it needs 190 pt of 168).
            actions.widthAnchor.constraint(greaterThanOrEqualTo: safe.widthAnchor, multiplier: 0.6),
            actions.widthAnchor.constraint(lessThanOrEqualTo: safe.widthAnchor),
            spinner.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            spinner.topAnchor.constraint(equalTo: explanation.bottomAnchor, constant: 20)
        ])
        startCatalog()
        render()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard checkUser() else { return }
        MenuPressInterceptor.register(self)
        setNeedsFocusUpdate()
        updateFocusIfNeeded()
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        MenuPressInterceptor.resign(self)
        if isBeingDismissed || presentingViewController == nil {
            generation += 1
            request?.cancel()
            catalog?.cancel()
        }
    }

    override var preferredFocusEnvironments: [UIFocusEnvironment] {
        if let preferred { return [preferred] }
        return super.preferredFocusEnvironments
    }

    func handleMenuBack() -> Bool {
        guard presentedViewController == nil, viewIfLoaded?.window?.isKeyWindow == true,
              let focused = UIFocusSystem.focusSystem(for: view)?.focusedItem as? UIView,
              focused.isDescendant(of: view) else { return false }
        goBack()
        return true
    }

    private func goBack() {
        generation += 1
        request?.cancel()
        loading = false
        failed = false
        search = nil
        switch step {
        case .kind: close(); return
        case .time: step = .kind
        case .finish: step = .time
        case .mood: step = choices.deadline == nil ? .time : .finish
        case .results: step = .mood; picks = []; hasMore = false
        }
        render()
    }

    /// Home, from any step at once, where Back goes one step at a time. What is still
    /// on its way is stopped here, so nothing lands on a page that is leaving.
    private func close() {
        generation += 1
        request?.cancel()
        catalog?.cancel()
        dismiss(animated: false)
    }

    /// Provider identity includes the current sign-in, not just the server id. The profile gate
    /// dismisses old pages too; these guards also reject an old request finishing during a switch.
    @discardableResult
    private func checkUser() -> Bool {
        guard RemediaNetworkStore.signedIn === server else {
            generation += 1
            request?.cancel()
            catalog?.cancel()
            picks = []
            content.arrangedSubviews.forEach { $0.removeFromSuperview() }
            dismiss(animated: false)
            return false
        }
        return true
    }

    private func startCatalog() {
        guard catalog == nil else { return }
        catalog = Task { @MainActor [server] in
            let shown = try await RemediaNetworkRow.shownLibraries(of: server)
            try Task.checkCancellation()
            guard RemediaNetworkStore.signedIn === server else { throw CancellationError() }
            return try await RemediaLibraryListing.shared.titles(
                of: server, in: RemediaNetworkCatalog.libraries(shown, of: server))
        }
    }

    private func findPicks() {
        guard !loading, checkUser() else { return }
        step = .results
        loading = true
        failed = false
        generation += 1
        let asked = generation
        startCatalog()
        render()
        request = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                if self.search == nil {
                    guard let catalog = self.catalog else { return }
                    let titles = try await catalog.value
                    try Task.checkCancellation()
                    guard asked == self.generation, self.checkUser() else { return }
                    let server = self.server
                    self.search = RemediaFunnelSearch(titles: titles.filter { !self.shown.contains($0.item.ref) },
                                                      choices: self.choices, seed: self.seed) { ref in
                        guard RemediaNetworkStore.signedIn === server else { throw CancellationError() }
                        return try await server.allEpisodes(of: ref)
                    }
                }
                guard let batch = try await self.search?.next() else { return }
                try Task.checkCancellation()
                guard asked == self.generation, self.checkUser() else { return }
                self.picks = batch.picks
                self.shown.formUnion(batch.picks.map(\.title.item.ref))
                self.hasMore = batch.hasMore
                self.loading = false
                self.render()
            } catch {
                guard !Task.isCancelled, asked == self.generation, self.checkUser() else { return }
                self.loading = false
                self.failed = true
                // A failed catalog is retried; a failed episode lookup keeps the current cursor.
                if self.search == nil { self.catalog = nil }
                self.render()
            }
        }
    }

    private func render() {
        // One dissolve for the whole page, so a question changes as one: its heading, its explanation, its
        // answers and the buttons under them. It was on the answers alone, and the words changed ahead of them.
        RemediaMotion.swap(in: view) { [self] in
            content.arrangedSubviews.forEach { $0.removeFromSuperview() }
            actions.arrangedSubviews.forEach { $0.removeFromSuperview() }
            preferred = nil
            spinner.stopAnimating()
            switch step {
            case .kind:
                heading.text = String(localized: "What would you like to watch?")
                explanation.text = String(localized: "A few choices, then your picks.")
                let given = answered > 0 ? choices.kind : nil
                option(String(localized: "Movie"), symbol: "film", chosen: given == .movie) { [weak self] in self?.chooseKind(.movie) }
                option(String(localized: "Show"), symbol: "tv", chosen: given == .show) { [weak self] in self?.chooseKind(.show) }
            case .time:
                heading.text = String(localized: "How much time do you have?")
                explanation.text = choices.kind == .show ? String(localized: "Enough time for the first episode.") : nil
                let limits = choices.kind == .movie ? [90, 120] : [30, 60]
                let given = answered > 1   // no minutes is an answer too: Any length
                let byClock = given && choices.deadline != nil
                for minutes in limits {
                    option(String(localized: "Up to \(minutes) minutes"), symbol: "clock", chosen: given && !byClock && choices.minutes == minutes) { [weak self] in self?.chooseTime(minutes) }
                }
                option(String(localized: "Finish by"), symbol: "clock.badge.checkmark", chosen: byClock) { [weak self] in self?.openFinish() }
                option(String(localized: "Any length"), symbol: "infinity", chosen: given && !byClock && choices.minutes == nil) { [weak self] in self?.chooseTime(nil) }
            case .finish:
                heading.text = String(localized: "When do you want to be done?")
                explanation.text = nil
                for time in offered {
                    // The pause screen's own clock format.
                    option(time.formatted(date: .omitted, time: .shortened), symbol: "clock",
                           chosen: answered > 1 && choices.deadline?.by == time) { [weak self] in self?.chooseFinish(time) }
                }
            case .mood:
                heading.text = String(localized: "What are you in the mood for?")
                explanation.text = nil
                let given = answered > 2 ? choices.mood : nil
                option(String(localized: "Feel-Good"), symbol: "sun.max", chosen: given == .feelGood) { [weak self] in self?.chooseMood(.feelGood) }
                option(String(localized: "Edge of Your Seat"), symbol: "bolt", chosen: given == .suspense) { [weak self] in self?.chooseMood(.suspense) }
                option(String(localized: "Surprise me"), symbol: "sparkles", chosen: given == .any) { [weak self] in self?.chooseMood(.any) }
            case .results:
                results()
            }
            // Home beside Back. On the first question Back went Home already, so Home stands alone.
            if step != .kind { action(String(localized: "Back")) { [weak self] in self?.goBack() } }
            action(String(localized: "Home")) { [weak self] in self?.close() }
        }
        view.layoutIfNeeded()
        setNeedsFocusUpdate()
        updateFocusIfNeeded()
    }

    /// An answer that is not the one its question had forgets the answers after it, which were given for the
    /// other one: a show's 30 minutes are no answer for a film. The same answer again keeps them.
    private func chooseKind(_ kind: RemediaDecisionFunnel.Kind) {
        if answered < 1 || choices.kind != kind {
            choices = .init(kind: kind)
            answered = 1
        }
        step = .time
        render()
    }

    private func chooseTime(_ minutes: Int?) {
        if answered < 2 || choices.minutes != minutes || choices.deadline != nil {
            choices.minutes = minutes
            choices.deadline = nil
            answered = 2
        }
        step = .mood
        render()
    }

    /// The clock times come from now, each time the question is opened: one that was offered a while ago may be
    /// too close or past. Back from the mood question keeps the list its answer came from.
    private func openFinish() {
        offered = RemediaDecisionFunnel.deadlines(from: Date())
        step = .finish
        render()
    }

    /// Every estimate counts from the moment of the answer. The same time again keeps the mood that followed it.
    private func chooseFinish(_ time: Date) {
        if answered < 2 || choices.deadline?.by != time { answered = 2 }
        choices.minutes = nil
        choices.deadline = .init(now: Date(), by: time)
        step = .mood
        render()
    }

    private func chooseMood(_ mood: RemediaDecisionFunnel.Mood) {
        choices.mood = mood
        answered = 3
        picks = []
        search = nil
        shown = []
        // The estimates count from the moment the picks are asked for, not from the time answer.
        if let by = choices.deadline?.by { choices.deadline = .init(now: Date(), by: by) }
        findPicks()
    }

    private func results() {
        heading.text = String(localized: "Your picks")
        if loading {
            explanation.text = String(localized: "Finding your picks…")
            spinner.startAnimating()
        } else if failed {
            explanation.text = String(localized: "Couldn't load your picks. Try again.")
        } else if picks.isEmpty {
            explanation.text = String(localized: "No more matches. Try a different mood or a longer time.")
        } else if let by = choices.deadline?.by {
            explanation.text = String(localized: "Done by \(by.formatted(date: .omitted, time: .shortened)) if you start now.")
        } else {
            explanation.text = String(localized: "Unwatched and ready to play.")
        }
        for pick in picks {
            let resumes = pick.landing?.resumeAt != nil
            let card = RemediaFunnelChoiceView(title: pick.title.item.title, subtitle: reason(for: pick),
                                             picture: pick.title.item.artwork.backdrop ?? pick.title.item.artwork.poster,
                                             action: resumes ? String(localized: "Resume") : String(localized: "Play")) { [weak self] in
                guard let self, self.checkUser(), self.presentedViewController == nil else { return }
                let from = RemediaDecisionFunnel.start(of: pick)
                ProviderPlayer.play(pick.playable, fromBeginning: from.fromBeginning, explicitStartOffset: from.offset, from: self, onDismiss: { [weak self] in
                    // Watch marks may have changed; a new search reads them again.
                    self?.search = nil
                    self?.catalog = nil
                    self?.picks = []
                    self?.step = .kind
                    self?.render()
                })
            }
            card.isUserInteractionEnabled = !loading
            content.addArrangedSubview(card)
            if preferred == nil, !loading { preferred = card }
        }
        if !loading {
            if failed { action(String(localized: "Try Again")) { [weak self] in self?.findPicks() } }
            else if hasMore { action(String(localized: "Another three")) { [weak self] in self?.anotherThree() } }
            action(String(localized: "Change choices")) { [weak self] in
                self?.search = nil
                self?.picks = []
                self?.step = .kind
                self?.render()
            }
        }
    }

    /// Under a deadline a promised end time is only true if the viewer starts now, so a later batch is searched
    /// again from a fresh clock (without what was shown), where the others go on from the same search.
    private func anotherThree() {
        if let by = choices.deadline?.by {
            choices.deadline = .init(now: Date(), by: by)
            search = nil
        }
        findPicks()
    }

    private func reason(for pick: RemediaDecisionFunnel.Pick) -> String {
        var parts: [String] = []
        if let deadline = choices.deadline, let line = RemediaDecisionFunnel.finishLine(for: pick, deadline: deadline) {
            parts.append(line)
        } else if let runtime = pick.playable.runtime, runtime.isFinite, runtime > 0 {
            let formatter = DateComponentsFormatter()
            formatter.allowedUnits = [.hour, .minute]
            formatter.unitsStyle = .short
            if let time = formatter.string(from: runtime) { parts.append(time) }
        }
        if pick.playable.kind == .episode, let season = pick.playable.seasonNumber, let episode = pick.playable.episodeNumber {
            parts.append(String(localized: "S\(season), E\(episode)"))
        }
        switch choices.mood {
        case .feelGood: parts.append(String(localized: "Feel-Good"))
        case .suspense: parts.append(String(localized: "Edge of Your Seat"))
        case .any: if pick.landing?.resumeAt == nil { parts.append(String(localized: "Unwatched")) }
        }
        return parts.joined(separator: " · ")
    }

    /// An answer. `chosen` is the one its question was given before: it wears the tick, and focus goes to it
    /// when the question comes back, where a question with no answer yet starts on its first.
    private func option(_ title: String, symbol: String, chosen: Bool, selected: @escaping () -> Void) {
        let option = RemediaFunnelChoiceView(title: title, symbol: symbol, chosen: chosen, selected: selected)
        content.addArrangedSubview(option)
        if chosen || preferred == nil { preferred = option }
    }

    private func action(_ title: String, selected: @escaping () -> Void) {
        let button = PopupPillButton(title: title, destructive: false, onPress: selected)
        actions.addArrangedSubview(button)
        if preferred == nil { preferred = button }
    }
}
