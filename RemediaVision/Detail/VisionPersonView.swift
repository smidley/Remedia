// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import Combine
import SwiftUI

/// A cast or crew member's page: their films and series on the servers, then Known For, which is
/// what is left of their credits that no server has.
@MainActor
final class VisionPersonModel: ObservableObject {
    @Published private(set) var detail: PersonDetail?
    @Published private(set) var knownFor: [FilmographyEntry] = []
    @Published private(set) var failed = false
    let person: MediaPerson
    private let provider: any PersonFilmographyProviding

    init(person: MediaPerson, provider: any PersonFilmographyProviding = PersonFilmographyProvider()) {
        self.person = person
        self.provider = provider
    }

    /// Known For without the titles the servers already list.
    var elsewhere: [MediaItem] {
        guard let detail else { return [] }
        return FilmographyEntry.excluding(detail.movies + detail.shows, from: knownFor).map(\.item)
    }

    func load() async {
        failed = false
        do {
            detail = try await provider.load(person: person)
        } catch {
            failed = true
            return
        }
        knownFor = await provider.knownFor(person: person)
    }
}

struct VisionPersonView: View {
    let providerID: String
    @StateObject private var model: VisionPersonModel
    @EnvironmentObject private var browse: BrowseStore
    @State private var bioExpanded = false

    init(person: MediaPerson, providerID: String) {
        self.providerID = providerID
        _model = StateObject(wrappedValue: VisionPersonModel(person: person))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                header
                if let detail = model.detail {
                    if !detail.movies.isEmpty {
                        VisionRail(title: String(localized: "Movies"), items: detail.movies.map(\.item)) { item, width in
                            VisionTileButton(item: item) { VisionPosterCard(item: item, width: width) }
                        }
                    }
                    if !detail.shows.isEmpty {
                        VisionRail(title: String(localized: "TV Shows"), items: detail.shows.map(\.item)) { item, width in
                            VisionTileButton(item: item) { VisionPosterCard(item: item, width: width) }
                        }
                    }
                    if detail.movies.isEmpty, detail.shows.isEmpty {
                        Text("Nothing with \(model.person.name) on your servers.")
                            .foregroundStyle(.secondary).padding(.horizontal, VisionMetrics.pageMargin)
                    }
                    if !model.elsewhere.isEmpty {
                        VisionRail(title: String(localized: "Known For"), items: model.elsewhere,
                                   badge: String(localized: "Not on your servers")) { item, width in
                            VisionTileButton(item: item) { VisionPosterCard(item: item, width: width) }.opacity(0.75)
                        }
                    }
                } else if model.failed {
                    VisionErrorView(title: "Couldn't Load", message: String(localized: "Try again in a moment.")) { await model.load() }
                } else {
                    ProgressView().frame(maxWidth: .infinity).padding(.top, 40)
                }
            }
            .padding(.vertical, 24)
        }
        .navigationTitle(model.person.name)
        .task { await model.load() }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 24) {
            let url = model.detail?.portraitURL ?? model.person.imageURL
            VisionImage(url: browse.imageURL(url, providerID: providerID, width: 360, height: 360))
                .overlay { if url == nil { Image(systemName: "person.fill").font(.largeTitle).foregroundStyle(.secondary) } }
                .frame(width: 180, height: 180)
                .clipShape(Circle())
            VStack(alignment: .leading, spacing: 10) {
                Text(verbatim: model.person.name).font(.largeTitle.bold())
                if let bio = model.detail?.biography, !bio.isEmpty {
                    Text(verbatim: bio).lineLimit(bioExpanded ? nil : 5).frame(maxWidth: 760, alignment: .leading)
                    Button(bioExpanded ? String(localized: "Less") : String(localized: "More")) { bioExpanded.toggle() }.buttonStyle(.borderless)
                }
            }
        }
        .padding(.horizontal, VisionMetrics.pageMargin)
    }
}
