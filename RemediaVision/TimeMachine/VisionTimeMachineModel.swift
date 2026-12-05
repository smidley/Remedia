// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import Combine
import SwiftUI

/// The Time Machine's state: the decades the library has films of, the decade on the dial, and its films.
/// The loaders are closures so a test hands it a stand-in; the screen hands it the real catalog.
@MainActor
final class VisionTimeMachineModel: ObservableObject {
    enum Mode { case yearlyPicks, allTitles }

    @Published private(set) var decades: [Int] = []
    @Published private(set) var decade: Int?
    @Published var mode: Mode = .yearlyPicks
    @Published private(set) var titles: [RemediaTimeCatalog.Title] = []
    @Published private(set) var isLoading = true
    @Published private(set) var failed = false
    @Published private(set) var today: (line: String, fact: String?)?

    private let loadYears: () async throws -> [Int]
    private let loadTitles: (Int) async throws -> [RemediaTimeCatalog.Title]
    private let loadToday: () async -> (line: String, fact: String?)?
    private let isCurrentUser: () -> Bool
    private var kept: [(decade: Int, titles: [RemediaTimeCatalog.Title])] = []
    private var revision = 0

    init(years: @escaping () async throws -> [Int],
         titles: @escaping (Int) async throws -> [RemediaTimeCatalog.Title],
         today: @escaping () async -> (line: String, fact: String?)? = { nil },
         isCurrentUser: @escaping () -> Bool = { true }) {
        loadYears = years
        loadTitles = titles
        loadToday = today
        self.isCurrentUser = isCurrentUser
    }

    /// The decade nearest the 1990s, where the dial opens.
    static func openingDecade(in decades: [Int]) -> Int? {
        decades.min { abs($0 - 1990) < abs($1 - 1990) }
    }

    /// The case a film comes in, by its release year.
    static func format(forYear year: Int) -> RemediaCaseFormat { RemediaCaseFormat(year: year) }

    /// What the shelf holds: one film a year, or every film of the decade.
    var shown: [RemediaTimeCatalog.Title] {
        mode == .yearlyPicks ? RemediaTimeCatalog.yearlyPicks(from: titles) : titles
    }

    func start() async {
        guard decades.isEmpty else { return }
        revision += 1
        let asked = revision
        do {
            let years = Set(try await loadYears().map { $0 / 10 * 10 }).sorted()
            guard asked == revision, isCurrentUser() else { return }
            decades = years
            Task { [weak self] in
                guard let line = await self?.loadToday() else { return }
                guard let self, self.isCurrentUser() else { return }
                self.today = line
            }
            guard let opening = Self.openingDecade(in: years) else {
                isLoading = false
                return
            }
            await select(opening)
        } catch {
            guard asked == revision, isCurrentUser() else { return }
            failed = true
            isLoading = false
        }
    }

    func select(_ newDecade: Int) async {
        revision += 1
        let asked = revision
        decade = newDecade
        failed = false
        if let cached = kept.first(where: { $0.decade == newDecade }) {
            titles = cached.titles
            isLoading = false
            return
        }
        isLoading = true
        do {
            let found = try await loadTitles(newDecade)
            guard asked == revision, isCurrentUser() else { return }
            kept.append((newDecade, found))
            if kept.count > 3 { kept.removeFirst() }
            titles = found
        } catch where isCancellationError(error) {
            return
        } catch {
            guard asked == revision, isCurrentUser() else { return }
            titles = []
            failed = true
        }
        isLoading = false
    }
}
