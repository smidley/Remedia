// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import Foundation

/// The file of each network's logo, as the user's Seerr names it (`RemediaNetwork.seerrPath`): TMDB's,
/// which Seerr's own Discover page shows in white. What asks is the Apple TV's store, which keeps the
/// answers a week (`RemediaNetworkLogos`), and the Vision Pro's network page.
nonisolated enum RemediaNetworkLogoFiles {
    private struct Answer: Decodable, Sendable {
        let logoPath: String?
    }

    /// Each network's logo file, for the networks Seerr answered about. A nil path: Seerr has no logo for it.
    static func paths(of networks: [RemediaNetwork], from client: RemediaSeerrClient) async -> [(key: String, path: String?)] {
        await withTaskGroup(of: (key: String, path: String?)?.self) { group in
            for network in networks {
                group.addTask {
                    guard let answer: Answer = try? await client.get(network.seerrPath) else { return nil }
                    return (network.key, answer.logoPath)
                }
            }
            var found: [(key: String, path: String?)] = []
            for await answer in group {
                if let answer { found.append(answer) }
            }
            return found
        }
    }
}
