// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
import Foundation

/// A Jellyfin server's Home rows and libraries as one user last read them, kept on this Apple TV
/// so that the next start, or a switch back to that user, draws Home and the sidebar at once
/// (`RemediaHomeKeeping`). A server that cannot be reached leaves the copy up, as a server that
/// drops off while the app is open leaves its rows (`ServerDataStore.load(from:)`).
typealias RemediaHomeKeep = RemediaHomeKeeping<RemediaHomeKept>

/// What one good read of a server gave: its libraries and its Home rows.
nonisolated struct RemediaHomeKept: Codable, Sendable {
    var rows: CachedHomeRail
    private var libraries: [RemediaKeptLibrary]

    init(libraries: [MediaLibrary], rows: CachedHomeRail) {
        self.rows = rows
        self.libraries = libraries.map(RemediaKeptLibrary.init)
    }

    var mediaLibraries: [MediaLibrary] { libraries.map(\.library) }
}

extension RemediaHomeKeeping where Copy == RemediaHomeKept {
    /// Keeps what a good read gave, when it was read as whoever is watching.
    func keep(libraries: [MediaLibrary], rows: CachedHomeRail, readBy provider: any MediaProvider) {
        keep(RemediaHomeKept(libraries: libraries, rows: rows), readBy: provider.id, accountID: provider.accountID)
    }

    /// Draws whoever is watching's copy into a server of `providerIDs` that has nothing loaded,
    /// while the store still has nothing of it.
    func drawKept(of providerIDs: [String], into store: ServerDataStore) {
        drawKept(of: providerIDs, rows: { $0.rows.count },
                 draw: { [weak store] kept, provider in store?.remediaDraw(kept, of: provider) ?? false },
                 undraw: { [weak store] provider in store?.remediaUndraw(provider) },
                 line: { "Home: drawn from the copy kept on this Apple TV, \($0) rows, while the server is read" })
    }
}
