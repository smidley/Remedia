// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import Combine
import SwiftUI

/// What the search of the home network has found, decided without a view. The search is
/// Jellyfin's own question (`RemediaLocalDiscovery.scan`), which refuses in a test run: a test
/// hands the model a search of its own.
@MainActor
final class VisionServerSearch: ObservableObject {
    enum State: Equatable { case searching, done, couldNotSearch }
    typealias Scan = (_ found: (RemediaLocalDiscovery.Server) -> Void) async throws -> Void

    @Published private(set) var servers: [RemediaLocalDiscovery.Server] = []
    @Published private(set) var state = State.searching
    private let scan: Scan

    init(scan: Scan? = nil) {
        self.scan = scan ?? { found in try await RemediaLocalDiscovery.scan(found: found) }
    }

    /// One search, ten seconds. Each address that says it is a Jellyfin server is a row, once.
    func run() async {
        state = .searching
        do {
            try await scan { [weak self] server in
                guard let self, !servers.contains(server) else { return }
                servers.append(server)
            }
            state = .done
        } catch where isCancellationError(error) {
        } catch {
            state = .couldNotSearch
        }
    }
}

/// Adding a Jellyfin server starts with a search of the home network. Each server found is listed
/// by its name over its address; choosing one opens the sign-in form with the address filled in.
/// Any other server is added by its address.
struct VisionConnectView: View {
    var done: () -> Void
    @StateObject private var search: VisionServerSearch

    init(search: VisionServerSearch = VisionServerSearch(), done: @escaping () -> Void) {
        _search = StateObject(wrappedValue: search)
        self.done = done
    }

    var body: some View {
        List {
            Section {
                ForEach(search.servers, id: \.url) { server in
                    NavigationLink {
                        VisionJellyfinSignInForm(address: server.url.absoluteString, done: done)
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(verbatim: server.name)
                            Text(verbatim: server.url.absoluteString).font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                }
                switch search.state {
                case .searching:
                    HStack { ProgressView(); Text("Looking for servers on your network…") }
                case .done where search.servers.isEmpty:
                    Text("No server was found on your network.").foregroundStyle(.secondary)
                case .couldNotSearch:
                    Text("Couldn't search your network.").foregroundStyle(.secondary)
                case .done:
                    EmptyView()
                }
                if search.state != .searching {
                    Button("Search Again") { Task { await search.run() } }
                }
            } header: {
                Text("On Your Network")
            }
            Section {
                NavigationLink("Enter Server Address Manually") {
                    VisionJellyfinSignInForm(address: "", done: done)
                }
            } footer: {
                Text("A server on another network, or away from home, is added by its address.")
            }
        }
        .navigationTitle("Connect Your Jellyfin Server")
        .task { await search.run() }
    }
}
