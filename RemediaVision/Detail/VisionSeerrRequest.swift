// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import Combine
import SwiftUI

/// One Seerr title's request: what Seerr says of it, and what a request sends. The title is a
/// Seerr title (`RemediaSeerrRows.providerID`), also for a show of the library asked about its seasons.
@MainActor
final class VisionRequestModel: ObservableObject {
    typealias Send = @MainActor (MediaItem, [Int]?) async -> RemediaSeerrRequest.Outcome

    let item: MediaItem
    @Published private(set) var seasons: [RemediaSeerrSeason]?
    @Published private(set) var isRequested = false
    /// Whether Seerr's admin lets a series be asked for by some seasons.
    @Published private(set) var partialRequests = true
    @Published private(set) var isSending = false
    @Published var failure: RemediaSeerrRequest.Outcome?
    /// What the last request was for, kept so Try Again sends the same.
    private(set) var lastSeasons: [Int]?
    private let send: Send

    init(item: MediaItem, send: Send? = nil) {
        self.item = item
        self.send = send ?? { item, seasons in
            guard let client = RemediaSeerr.client else { return .failed }
            return await RemediaSeerrRequest.send(for: item, client: client, seasons: seasons)
        }
    }

    var open: [Int] { seasons?.open ?? [] }
    /// Nothing is left to ask for: asked already, or every season is there or asked for.
    var allAsked: Bool { isRequested || (seasons.map { !$0.isEmpty && $0.open.isEmpty } ?? false) }
    /// A series Seerr lists no season with an episode of is only announced.
    var nothingYet: Bool { item.kind != .movie && seasons?.isEmpty == true && !isRequested }
    var choosesSeasons: Bool { VisionSeerrOffer.choosesSeasons(partialRequests: partialRequests, open: open) }

    func learn() async {
        guard let told = try? await RemediaSeerrSource.shared.told(of: item.ref) else { return }
        heard(seasons: item.kind == .movie ? nil : told.details.regularSeasons, requested: told.details.isRequested,
              partialRequests: told.choosesSeasons)
    }

    func heard(seasons: [RemediaSeerrSeason]?, requested: Bool, partialRequests: Bool) {
        self.seasons = seasons
        self.partialRequests = partialRequests
        if requested, seasons?.isEmpty ?? true { isRequested = true }
    }

    /// Sends a request: every season Seerr takes one for with nil, else the chosen ones. Only a
    /// season Seerr lists as open is sent, whenever it was ticked.
    func request(_ numbers: [Int]?) async {
        guard !isSending, !allAsked, !nothingYet else { return }
        let numbers = seasons == nil ? numbers : numbers.map { $0.filter(open.contains) }
        lastSeasons = numbers
        isSending = true
        let outcome = await send(item, numbers)
        isSending = false
        guard outcome == .requested else {
            failure = outcome
            return
        }
        let taken = numbers ?? open
        seasons = seasons.map { $0.map { season in
            var season = season
            if season.state == .open, taken.contains(season.number) { season.state = .requested }
            return season
        } }
        if seasons == nil { isRequested = true }
        RemediaSeerrSource.shared.requested(item.ref, seasons: numbers)
    }

    /// What the button says.
    var words: String {
        if allAsked { return String(localized: "Requested") }
        if nothingYet { return String(localized: "No Seasons Yet") }
        return String(localized: "Request")
    }
}

/// Request on the page of a title the library lacks: asks first, a series can choose its seasons.
struct VisionRequestButton: View {
    @StateObject private var model: VisionRequestModel
    @State private var asking = false
    @State private var choosing = false

    init(item: MediaItem) { _model = StateObject(wrappedValue: VisionRequestModel(item: item)) }

    var body: some View {
        Button { asking = true } label: {
            Label(model.words, systemImage: model.allAsked ? "clock" : "plus")
        }
        .buttonStyle(.borderedProminent)
        .disabled(model.allAsked || model.isSending)
        .task { await model.learn() }
        .confirmationDialog(String(localized: "Request \(model.item.title)?"), isPresented: $asking, titleVisibility: .visible) {
            if model.nothingYet {
                Button("OK") {}
            } else {
                Button("Request") { Task { await model.request(nil) } }
                if model.choosesSeasons { Button("Choose Seasons…") { choosing = true } }
                Button("Cancel", role: .cancel) {}
            }
        } message: {
            Text(model.item.kind == .movie ? String(localized: "Seerr will look for the film.") : String(localized: "Seerr will look for every season."))
        }
        .sheet(isPresented: $choosing) { VisionSeasonChoice(model: model) }
        .modifier(VisionRequestFailure(model: model))
    }
}

/// Request More Seasons…, from More on a show the library has in part.
struct VisionRequestMoreSeasons: ViewModifier {
    @ObservedObject var model: VisionRequestModel
    @Binding var choosing: Bool

    func body(content: Content) -> some View {
        content
            .sheet(isPresented: $choosing) { VisionSeasonChoice(model: model) }
            .modifier(VisionRequestFailure(model: model))
    }
}

/// The seasons of a series, each ticked that can be asked for; the button sends the ticked ones.
struct VisionSeasonChoice: View {
    @ObservedObject var model: VisionRequestModel
    @Environment(\.dismiss) private var dismiss
    @State private var ticked: Set<Int> = []

    var body: some View {
        NavigationStack {
            List {
                ForEach(model.seasons ?? [], id: \.number) { season in
                    let open = season.state == .open
                    Button {
                        if ticked.contains(season.number) { ticked.remove(season.number) } else { ticked.insert(season.number) }
                    } label: {
                        HStack {
                            Image(systemName: ticked.contains(season.number) ? "checkmark.circle.fill" : "circle")
                            Text("Season \(season.number)")
                            Spacer()
                            Text(Self.state(season)).foregroundStyle(.secondary)
                        }
                    }
                    .disabled(!open)
                }
            }
            .navigationTitle(model.item.title)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(ticked.count == 1 ? String(localized: "Request Season \(ticked.sorted().first ?? 0)")
                           : String(localized: "Request \(ticked.count) Seasons")) {
                        let numbers = ticked.sorted()
                        dismiss()
                        Task { await model.request(numbers) }
                    }
                    .disabled(ticked.isEmpty)
                }
            }
        }
        .onAppear { ticked = Set(model.open) }
    }

    private static func state(_ season: RemediaSeerrSeason) -> String {
        switch season.state {
        case .open: String(localized: "\(season.episodes) episodes")
        case .requested: String(localized: "Requested")
        case .partly: String(localized: "Partly in your library")
        case .there: String(localized: "In your library")
        }
    }
}

private struct VisionRequestFailure: ViewModifier {
    @ObservedObject var model: VisionRequestModel

    func body(content: Content) -> some View {
        content.alert(
            model.failure == .refused ? String(localized: "Seerr did not take the request") : String(localized: "The request did not go through"),
            isPresented: Binding(get: { model.failure != nil }, set: { if !$0 { model.failure = nil } })
        ) {
            if model.failure == .failed {
                Button("Try Again") { Task { await model.request(model.lastSeasons) } }
                Button("Cancel", role: .cancel) {}
            } else {
                Button("OK") {}
            }
        } message: {
            Text(model.failure == .refused ? String(localized: "Your account there may not be allowed to request, or has used up its quota.") : String(localized: "Try again in a moment."))
        }
    }
}
