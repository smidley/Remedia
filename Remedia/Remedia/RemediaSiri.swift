// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaSiri.swift
//  Remedia
//
//  What Siri and the rest of tvOS can ask of the app, with a Jellyfin server alone.
//
//  The entity's query, the search intent and the play intent each go through the provider seam,
//  as whoever is watching, and give nothing while the app asks who is watching.
//
//  tvOS has two system intents for a video app, and the app adopts both over that search:
//  showing search results for a term (`RemediaSearchIntent`), which opens the Search tab with the
//  words typed, and playing a video by name (`RemediaPlayIntent`).
//
//  And "Turn on subtitles", which reaches an app that draws its own captions as a language
//  command that names no track (`answer`).
//
//  A simulator has no Siri, so nothing here was seen asked by tvOS: what it sends, and whether it
//  sends it to this app at all, is read from Apple's headers and documentation. So each request
//  is a line of the log, in counts and with no word of what was asked, and Send Log carries it.
//

import AppIntents
import Combine
import Foundation
import MediaPlayer

@MainActor
enum RemediaSiri {
    /// The app's own, unless a test puts others in.
    struct Hooks {
        /// The signed-in servers, as whoever is watching.
        var servers: () -> [any MediaProvider] = {
            ServerDataStore.shared.sources.compactMap { MediaProviderRegistry.shared.provider(for: $0.providerID) }
        }
        /// The libraries of a server to search where the sidebar hides one of them, as the Search
        /// page has it. nil is every library, which is also the answer before the libraries have
        /// loaded.
        var libraries: (any MediaProvider) -> [String]? = { server in
            let store = ServerDataStore.shared
            let shown = store.visibleLibraries.filter { $0.providerID == server.id }.map(\.id)
            return shown.count < store.libraries.filter { $0.providerID == server.id }.count ? shown : nil
        }
        /// Whether the app is asking who is watching.
        var isAsking: () -> Bool = { RemediaProfileGate.shared.isUp }
        var isSignedIn: () -> Bool = { ServerDataStore.shared.isSignedIn }
        /// What opens a title, and says when the shell is ready.
        var links: () -> DeepLinkHandler = { .shared }
        /// Tells the shell to show the Search tab, and the tab's page that there are words to type.
        var showSearch: () -> Void = { RemediaSiri.searches.send() }
        var note: (String) -> Void = { DiagLog.notice(.deepLink, $0) }
        var environment: () -> [String: String] = { ProcessInfo.processInfo.environment }
    }

    static var hooks = Hooks()

    // MARK: - A title as Siri holds it

    /// An entity's id names its server and its item, so what plays it asks the right server.
    nonisolated static func id(of ref: MediaItemRef) -> String { "\(ref.providerID)/\(ref.itemID)" }

    /// The server and the item an entity's id names. An id with no server names none.
    private static func parts(of id: String) -> (server: String?, item: String) {
        guard let slash = id.lastIndex(of: "/") else { return (nil, id) }
        return (String(id[..<slash]), String(id[id.index(after: slash)...]))
    }

    /// The link that opens an entity: the link a Top Shelf card of the title has.
    static func link(_ action: RemediaLink.Action, to id: String) -> RemediaLink {
        let (server, item) = parts(of: id)
        return RemediaLink(action, ratingKey: item, server: server)
    }

    // MARK: - Asking the servers

    /// How many titles Siri is given for a name, and how many it is suggested before anything
    /// is said.
    static let given = 10, suggestions = 5

    /// Whether an answer may be given: the app is not asking who is watching, and the sign-ins
    /// are the ones that were asked. Two users of one server have one provider id, so the
    /// sign-ins themselves are compared.
    private static func stillWatching(_ asked: [any MediaProvider]) -> Bool {
        guard !hooks.isAsking() else { return false }
        let now = hooks.servers()
        return asked.count == now.count && zip(asked, now).allSatisfy { RemediaLinks.isSameSignIn($0, $1) }
    }

    /// What the signed-in servers find for a name, best match first, by the Search page's own
    /// ranking. Nothing while the app asks who is watching, and nothing of an answer that comes
    /// back for the user before. Throws when a server failed and none found a title.
    private static func search(_ words: String) async throws -> [MediaItem] {
        let query = words.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty, !hooks.isAsking() else { return [] }
        let servers = hooks.servers()
        var found: [MediaItem] = [], failure: (any Error)?
        // ponytail: one server after another. Remedia has one; ask them together if a second is ever slow.
        for server in servers {
            do {
                if let shown = hooks.libraries(server) {
                    found += try await server.search(query, inLibraries: shown)
                } else {
                    found += try await server.search(query)
                }
            } catch {
                failure = failure ?? error
            }
        }
        guard stillWatching(servers) else { return [] }
        if found.isEmpty, let failure { throw failure }
        return SearchRank.ranked(found, query: query)
    }

    static func titles(matching words: String) async -> [MediaItem] { (try? await search(words)) ?? [] }

    /// The titles the system hands back by id, to find them again. An item's id goes into a
    /// server path, so it is letters and digits or it is not asked for (`DeepLinkHandler.handle`).
    static func titles(withIDs ids: [String]) async -> [MediaItem] {
        guard !hooks.isAsking() else { return [] }
        let servers = hooks.servers()
        var found: [MediaItem] = []
        for id in ids {
            let (server, item) = parts(of: id)
            let provider = server.flatMap { server in servers.first { $0.id == server } }
            guard let provider, !item.isEmpty, item.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }),
                  let title = try? await provider.fullDetail(for: MediaItemRef(providerID: provider.id, itemID: item)).item else { continue }
            found.append(title)
        }
        return stillWatching(servers) ? found : []
    }

    /// What the system suggests before anything is said: the titles in progress, a show once.
    static func suggested() async -> [MediaItem] {
        guard !hooks.isAsking() else { return [] }
        let servers = hooks.servers()
        var found: [MediaItem] = []
        for server in servers {
            found += ((try? await server.continueWatching(limit: RemediaContinueWatching.fetchLimit)) ?? [])
        }
        return stillWatching(servers) ? RemediaContinueWatching.listed(found, limit: suggestions) : []
    }

    /// How many titles the system was given, for the log.
    private static func gave(_ count: Int) -> String {
        hooks.isAsking() ? "none given, the app is asking who is watching" : "\(count) given"
    }

    // MARK: - The entity's query

    static func entities(matching words: String) async -> [MediaItemEntity] {
        let found = await titles(matching: words).prefix(given).map { MediaItemEntity($0) }
        hooks.note("tvOS asked for titles by name, \(words.count) letters: \(gave(found.count))")
        return found
    }

    static func entities(for ids: [String]) async -> [MediaItemEntity] {
        let found = await titles(withIDs: ids).map { MediaItemEntity($0) }
        hooks.note("tvOS asked for titles by id, \(ids.count) of them: \(gave(found.count))")
        return found
    }

    static func suggestedEntities() async -> [MediaItemEntity] {
        let found = await suggested().map { MediaItemEntity($0) }
        hooks.note("tvOS asked what to suggest: \(gave(found.count))")
        return found
    }

    // MARK: - The play and search intents

    /// `PlayMediaIntent` holds an entity, and the link it opens names the entity's server.
    static func play(_ id: String) {
        hooks.note("tvOS ran the Play Media intent")
        hooks.links().handle(link(.play, to: id))
    }

    /// What `SearchMediaIntent` found.
    enum Said: Equatable { case found(Int), nothing, unreachable }

    struct Found {
        let entities: [MediaItemEntity]
        let said: Said
        let dialog: IntentDialog
    }

    /// What `SearchMediaIntent` answers a signed-in user, in the words it has. nil with no
    /// server signed in: its own answer says to sign in.
    static func found(_ query: String) async -> Found? {
        guard hooks.isSignedIn() else { return nil }
        let entities: [MediaItemEntity], said: Said, dialog: IntentDialog
        do {
            entities = try await search(query).prefix(given).map { MediaItemEntity($0) }
            let count = entities.count
            said = count == 0 ? .nothing : .found(count)
            dialog = count == 0 ? "No results found for \"\(query)\"" : "Found \(count) results for \"\(query)\""
        } catch {
            (entities, said, dialog) = ([], .unreachable, "Couldn't reach your Jellyfin server")
        }
        hooks.note("tvOS ran the Search Media intent, \(query.count) letters: \(said == .unreachable ? "no server answered" : gave(entities.count))")
        return Found(entities: entities, said: said, dialog: dialog)
    }

    // MARK: - Asked to search, or to play a title by name

    /// What tvOS asked the app to do, through one of its two system intents.
    enum Ask: Equatable {
        /// Show what the app finds for these words.
        case search(String)
        /// Play the title of this name.
        case play(String)

        var words: String {
            switch self {
            case .search(let words), .play(let words): words
            }
        }
    }

    /// What was asked and waits for the shell, as a link waits: the app has started, and
    /// somebody is watching. A newer ask replaces it.
    private(set) static var held: Ask?
    /// The words the Search tab types when it is next on screen (`takeWords`).
    private static var words: String?
    /// Tells the shell to show the Search tab, and the tab's page to type the words if it is on screen.
    static let searches = PassthroughSubject<Void, Never>()
    /// Whether the start was asked what it says was asked (`asked(by:)`).
    private static var walked = false

    /// For a test: nothing waits.
    static func forget() {
        held = nil
        words = nil
        walked = false
    }

    private static func line(_ ask: Ask, _ what: String) -> String {
        let asked = switch ask {
        case .search: "a search"
        case .play: "a title to play"
        }
        return "tvOS asked for \(asked), \(ask.words.count) letters: \(what)"
    }

    static func ask(_ ask: Ask) {
        // Signed out there is nothing to wait for: an ask held then would open at the next sign-in.
        guard hooks.isSignedIn() else { return hooks.note(line(ask, "no server is signed in, so nothing was done")) }
        // A start that asks for something does not wait behind the launch film, as a start by a link does not.
        RemediaLaunchClip.titleAskedFor()
        held = ask
        guard hooks.links().isShellReady else { return hooks.note(line(ask, "waits until the app is ready")) }
        deliver()
    }

    /// The shell says it is ready (`DeepLinkHandler.isShellReady`), which is also when Who's
    /// Watching has gone: what waited is opened, as whoever is watching now.
    static func shellIsReady(_ handler: DeepLinkHandler) {
        guard handler === hooks.links() else { return }
        if !walked {
            walked = true
            if held == nil { held = asked(by: hooks.environment()) }
        }
        deliver()
    }

    /// A simulator has no Siri. A start can say what was asked, for a walk: `REMEDIA_VOICE` set
    /// to `search:<words>` or `play:<words>`. It is opened when the shell is first ready.
    static func asked(by environment: [String: String]) -> Ask? {
        guard let said = environment["REMEDIA_VOICE"], let colon = said.firstIndex(of: ":") else { return nil }
        let words = String(said[said.index(after: colon)...])
        switch said[..<colon] {
        case "search": return .search(words)
        case "play": return .play(words)
        default: return nil
        }
    }

    private static func deliver() {
        guard hooks.links().isShellReady, let ask = held else { return }
        held = nil
        switch ask {
        case .search(let words):
            hooks.note(line(ask, "Search opens with the words typed"))
            open(words)
        case .play(let words):
            Task { await play(named: words) }
        }
    }

    /// Opens the Search tab with `typed` in its field, as if typed on its keys: the shell shows
    /// the tab, and the tab's page takes the words when it is on screen.
    private static func open(_ typed: String) {
        words = typed
        hooks.showSearch()
    }

    /// The words asked for, once: for the Search tab's page, when it is on screen.
    static func takeWords() -> String? {
        defer { words = nil }
        return words
    }

    /// One title of that whole name plays, through the link a Top Shelf card has, so a series
    /// plays the episode its own Play button means. Anything else opens the Search tab with the
    /// words typed, where he picks, and where a title to request is offered: the app does not guess.
    private static func play(named words: String) async {
        let ask = Ask.play(words)
        let found = await titles(matching: words)
        // Who's Watching came up while the server was asked: what was asked waits for whoever is
        // picked, and what the user before was answered is not played.
        guard hooks.links().isShellReady else {
            if held == nil { held = ask }
            return hooks.note(line(ask, "the app stopped being ready while the server was asked, so it waits"))
        }
        let whole = wholeName(found, for: words)
        let counts = "\(found.count) found, \(whole.count) by its whole name"
        guard whole.count == 1 else {
            hooks.note(line(ask, "\(counts), so Search opens with the words typed"))
            return open(words)
        }
        hooks.note(line(ask, "\(counts), which plays"))
        hooks.links().handle(link(.play, to: id(of: whole[0].ref)))
    }

    /// The titles whose whole name is `words`, by the Search page's own reading of a name:
    /// capitals, accents, punctuation and a leading article do not count. A film or a series
    /// comes before an episode of that name, and a season is not asked for by name.
    // ponytail: one film kept in two libraries reads as two titles, and Search opens. Tell copies
    // apart by their ids (`RemediaNetworks.unique`) if that shows.
    static func wholeName(_ titles: [MediaItem], for words: String) -> [MediaItem] {
        let whole = titles.filter { SearchRank.of($0, query: words) == .exact }
        let filmsAndSeries = whole.filter { $0.kind == .movie || $0.kind == .show }
        return filmsAndSeries.isEmpty ? whole.filter { $0.kind == .episode } : filmsAndSeries
    }

    /// The title a name plays: the only one of that whole name.
    static func pick(_ titles: [MediaItem], for words: String) -> MediaItem? {
        let whole = wholeName(titles, for: words)
        return whole.count == 1 ? whole[0] : nil
    }

    // MARK: - Subtitles by voice

    /// A language command, before `NowPlayingService.handleLanguageOption` answers it. nil
    /// leaves the answer to that handler.
    static func answer(_ event: MPRemoteCommandEvent, enable: Bool, audio: [MediaTrack], subtitles: [MediaTrack],
                       playing: [String: Any], select: (MPNowPlayingInfoLanguageOptionType, Int?) -> Void) -> MPRemoteCommandHandlerStatus? {
        guard let command = event as? MPChangeLanguageOptionCommandEvent else { return nil }
        return answer(command.languageOption, enable: enable, setting: command.setting, audio: audio, subtitles: subtitles, playing: playing,
                      preferredLanguage: CaptionsOnMuteLogic.language(of: TrackIntentStore.subtitleIntent), select: select)
    }

    /// "Turn on subtitles" names no track: the system's option for it is "the best subtitles for
    /// this user" (`isAutomaticLegibleLanguageOption`). `handleLanguageOption` looks an option up
    /// by its id and its language, finds neither, and says the command failed. Here it turns on the
    /// track a mute would: full subtitles in the saved subtitle language, else in the language of
    /// the sound, text before pictures. Full subtitles that are on stay as they are, and
    /// forced-only ones count as off. And an option with no language means off, by the header.
    ///
    /// Anything else is `handleLanguageOption`'s to answer: a track that is named, the command
    /// that turns subtitles off, and anything about the sound. How far a command reaches (this
    /// title, or every title) is not acted on, as that handler does not for a track that is named:
    /// a track turned on is a pick, as in the player's menu. It is in the log's line.
    static func answer(_ option: MPNowPlayingInfoLanguageOption, enable: Bool, setting: MPChangeLanguageOptionSetting,
                       audio: [MediaTrack], subtitles: [MediaTrack], playing: [String: Any], preferredLanguage: String?,
                       select: (MPNowPlayingInfoLanguageOptionType, Int?) -> Void) -> MPRemoteCommandHandlerStatus? {
        let legible = option.languageOptionType == .legible
        let automatic = legible && option.isAutomaticLegibleLanguageOption()
        let namesATrack = option.identifier.flatMap(Int.init) != nil
        var status: MPRemoteCommandHandlerStatus?
        var did = "the player's own answer"
        if enable, automatic {
            let current = (playing[MPNowPlayingInfoPropertyCurrentLanguageOptions] as? [MPNowPlayingInfoLanguageOption]) ?? []
            func track(_ type: MPNowPlayingInfoLanguageOptionType, in tracks: [MediaTrack]) -> MediaTrack? {
                let id = current.first { $0.languageOptionType == type }?.identifier.flatMap(Int.init)
                return tracks.first { $0.id == id }
            }
            let sound = track(.audible, in: audio)
            if let on = track(.legible, in: subtitles), !on.isForced {
                (status, did) = (.success, "full subtitles were on already")
            } else if let pick = CaptionsOnMuteLogic.track(in: subtitles, preferredLanguage: preferredLanguage,
                                                         audioLanguage: sound?.languageCode ?? sound?.language) {
                select(.legible, pick.id)
                (status, did) = (.success, "a full track turned on")
            } else {
                (status, did) = (.noSuchContent, "the title has no full subtitle track")
            }
        } else if enable, legible, !namesATrack, option.languageTag == nil {
            select(.legible, nil)
            (status, did) = (.success, "subtitles turned off")
        }
        let named = automatic ? "no track named (the system's automatic choice)"
            : namesATrack ? "a track named" : option.languageTag == nil ? "no language" : "a language named"
        let reach = switch setting {
        case .nowPlayingItemOnly: "for this title"
        case .permanent: "for every title"
        case .none: "reach not said"
        @unknown default: "reach unknown"
        }
        hooks.note("Language command: \(legible ? "subtitles" : "sound") \(enable ? "on" : "off"), \(named), \(reach): \(did)")
        return status
    }
}

// MARK: - The entity

extension MediaItemEntity {
    /// A title of any server as Siri shows it: what it is, and its poster. The words are keys the
    /// catalog already has.
    init(_ item: MediaItem) {
        let what: String
        if item.kind == .episode {
            let number = String(format: "S%02dE%02d", item.seasonNumber ?? 0, item.episodeNumber ?? 0)
            what = item.seriesTitle.map { "\(number) \u{00B7} \($0)" } ?? number
        } else {
            let kind = switch item.kind {
            case .movie: String(localized: "Movie")
            case .show: String(localized: "TV Show")
            case .season: String(localized: "Season")
            default: item.kind.rawValue.capitalized
            }
            what = item.year.map { "\($0) \u{00B7} \(kind)" } ?? kind
        }
        self.init(id: RemediaSiri.id(of: item.ref), title: item.title, subtitle: what, mediaType: item.kind.rawValue,
                  thumbURL: item.artwork.poster ?? item.grandparentArtwork?.poster)
    }
}

/// The entity's query: every signed-in server, through its provider, as whoever is watching.
struct RemediaSiriQuery: EntityStringQuery {
    func entities(for identifiers: [String]) async throws -> [MediaItemEntity] {
        await RemediaSiri.entities(for: identifiers)
    }

    func entities(matching string: String) async throws -> [MediaItemEntity] {
        await RemediaSiri.entities(matching: string)
    }

    func suggestedEntities() async throws -> [MediaItemEntity] {
        await RemediaSiri.suggestedEntities()
    }
}

// MARK: - The two system intents

/// tvOS's intent for showing an app's search results for a term: "The system uses this protocol
/// to route search requests for your app's entities to your app" (Apple's documentation). The
/// Search tab opens with the words typed.
struct RemediaSearchIntent: ShowInAppSearchResultsIntent {
    static let title: LocalizedStringResource = "Search"
    static let searchScopes: [StringSearchScope] = [.general, .movies, .tv]

    @Parameter(title: "Search")
    var criteria: StringSearchCriteria

    @MainActor
    func perform() async throws -> some IntentResult {
        RemediaSiri.ask(.search(criteria.term))
        return .result()
    }
}

/// tvOS's intent for playing a video by name: "An intent that looks for videos based on a search
/// term, then plays the content" (Apple's documentation).
struct RemediaPlayIntent: PlayVideoIntent {
    static let title: LocalizedStringResource = "Play"
    static let supportedCategories: [VideoCategory] = [.movies, .tv]

    @Parameter(title: "Title")
    var term: String

    @MainActor
    func perform() async throws -> some IntentResult {
        RemediaSiri.ask(.play(term))
        return .result()
    }
}
