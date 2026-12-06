// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaSeerrRequest.swift
//  Remedia
//
//  Asking the user's Seerr for a film, or for a series: every season it can be asked for, or the
//  seasons chosen. The cards and the button that ask the user first are each app's own.
//

import Foundation

enum RemediaSeerrRequest {
    enum Outcome: Equatable { case requested, refused, failed }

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
}
