// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
import Foundation

/// A Jellyfin server's Home rows and libraries as one user last read them, kept on this Apple TV
/// so that the next start, or a switch back to that user, draws Home and the sidebar at once.
/// The server's read replaces the copy when it lands, and a server that cannot be reached leaves
/// the copy up, as a server that drops off while the app is open leaves its rows
/// (`ServerDataStore.load(from:)`).
///
/// One file for each server and user, in the app's caches: tvOS may empty them, and no sent log
/// or iCloud reads them. A profile with limits keeps none and waits for the server, as before: a
/// limit tightened since the copy was kept would be shown out of date. A copy drawn for a user the
/// server has given limits since they were last read goes once the app reads them (`follow`).
@MainActor
final class RemediaHomeKeep {
    nonisolated struct Who: Hashable, Sendable {
        let provider: String
        let user: String
    }

    /// What one good read of a server gave: its libraries and its Home rows.
    nonisolated struct Kept: Codable, Sendable {
        var rows: CachedHomeRail
        private var libraries: [Library]

        init(libraries: [MediaLibrary], rows: CachedHomeRail) {
            self.rows = rows
            self.libraries = libraries.map(Library.init)
        }

        var mediaLibraries: [MediaLibrary] { libraries.map(\.library) }

        /// `MediaLibrary` is RemediaCore's and is not `Codable`: its fields, as they are written.
        private struct Library: Codable, Sendable {
            let id: String
            let providerID: String
            let title: String
            let kind: MediaLibrary.LibraryKind
            let browsesByFolder: Bool
            let isPinnedToHome: Bool

            init(_ library: MediaLibrary) {
                id = library.id
                providerID = library.providerID
                title = library.title
                kind = library.kind
                browsesByFolder = library.browsesByFolder
                isPinnedToHome = library.isPinnedToHome
            }

            var library: MediaLibrary {
                MediaLibrary(id: id, providerID: providerID, title: title, kind: kind,
                             browsesByFolder: browsesByFolder, isPinnedToHome: isPinnedToHome)
            }
        }
    }

    /// Where the copies are. Nil keeps none: a test run, unless a test gives the keep a folder.
    var folder: URL? = RemediaHomeKeep.folder(testRun: RemediaProfiles.isTestRun)
    /// Whose copy a read keeps and a start draws: the Jellyfin user signed in. Nil for a profile
    /// with limits, and for a user the server has said nothing of yet, who is held to limits.
    var watching: () -> Who? = {
        guard let account = JellyfinSession.account, !RemediaProfiles.activeHasLimits else { return nil }
        return Who(provider: account.providerID, user: account.userID)
    }
    /// The copies that stay when the servers are read: those of the signed-in server's saved
    /// users with no limits. Any other goes: a user removed in Settings, a profile given limits,
    /// a server signed out of.
    var staying: () -> Set<Who> = {
        guard let account = JellyfinSession.account else { return [] }
        return Set(RemediaProfiles.all
            .filter { $0.account.providerID == account.providerID && !$0.limits.hasLimits }
            .map { Who(provider: $0.account.providerID, user: $0.id) })
    }
    /// Where the line that says Home was drawn from a copy goes. It names no title and no user.
    var note: (String) -> Void = { DiagLog.notice(.servers, $0) }

    /// The copy being read to be drawn.
    private var drawing: Task<Void, Never>?
    /// The copy drawn, and whose: taken down if its user is no longer whoever is watching as the
    /// keep has it, say because the server has since given that user limits (`follow`).
    private var shownFor: Who?
    private weak var shownIn: ServerDataStore?
    private var profilesObserver: NSObjectProtocol?
    /// The last write or delete: each waits for the one before, so a copy deleted at a sign-out
    /// is not written back by a read that ended just before it.
    private var lastWork: Task<Void, Never>?

    init() {
        // The saved users change: limits the server gave, read as the app starts (`RemediaProfiles.refreshActive`).
        profilesObserver = NotificationCenter.default.addObserver(
            forName: RemediaProfiles.changedNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.follow() }
        }
    }

    nonisolated static func folder(testRun: Bool) -> URL? {
        guard !testRun else { return nil }
        return FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
            .appendingPathComponent("RemediaHome", isDirectory: true)
    }

    /// `<provider id>--<user id>-v1.json`, each part escaped to letters and digits. The version
    /// goes up when `Kept` changes, and a copy of another version is deleted unread.
    nonisolated static func fileName(of who: Who) -> String {
        func part(_ text: String) -> String { text.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "" }
        return "\(part(who.provider))--\(part(who.user))-v1.json"
    }

    /// Keeps what a good read gave, when it was read as whoever is watching. A read as anybody
    /// else (a switch came between) keeps nothing, and neither does a profile with limits.
    func keep(libraries: [MediaLibrary], rows: CachedHomeRail, readBy provider: any MediaProvider) {
        guard let folder, let who = watching(), who.provider == provider.id, who.user == provider.accountID else { return }
        let kept = Kept(libraries: libraries, rows: rows)
        let file = folder.appendingPathComponent(Self.fileName(of: who))
        enqueue {
            guard let data = try? JSONEncoder().encode(kept) else { return }
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try? data.write(to: file, options: .atomic)
        }
    }

    /// Deletes the copies that no longer stay, then draws whoever is watching's copy into a
    /// server of `providerIDs` (those that have nothing loaded). The copy is read off the main
    /// thread and drawn only if the same user is still watching, no switch came between
    /// (`stop`), and the store still has nothing of the server.
    func drawKept(of providerIDs: [String], into store: ServerDataStore) {
        prune()
        drawing?.cancel()
        guard let folder, let who = watching(), providerIDs.contains(who.provider) else { return }
        let file = folder.appendingPathComponent(Self.fileName(of: who))
        // ponytail: a copy that lands after the read's last library row is no fallback for a part
        // of that read that fails (`ServerDataStore.load(from:)`); await the draw there if that shows.
        drawing = Task { [weak self, weak store] in
            let kept = await Task.detached(priority: .userInitiated) { Self.read(file) }.value
            guard !Task.isCancelled, let self, let store, let kept, self.watching() == who,
                  store.remediaDraw(kept, of: who.provider) else { return }
            self.shownFor = who
            self.shownIn = store
            self.note("Home: drawn from the copy kept on this Apple TV, \(kept.rows.count) rows, while the server is read")
        }
    }

    /// A switch of profile: the copy being read is the user before's.
    func stop() {
        drawing?.cancel()
        drawing = nil
    }

    /// A copy drawn for a user who is no longer whoever is watching as the keep has it goes: the
    /// server has since given that user limits, and the user waits for the server, as a profile
    /// with limits does. Rows the server has given since stay (`ServerDataStore.remediaUndraw`).
    private func follow() {
        guard let who = shownFor, watching() != who else { return }
        shownIn?.remediaUndraw(who.provider)
        shownFor = nil
        shownIn = nil
    }

    private func prune() {
        guard let folder else { return }
        var keep = Set(staying().map(Self.fileName(of:)))
        if let who = watching() { keep.insert(Self.fileName(of: who)) }
        let names = keep
        enqueue {
            let found = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
            for name in found where !names.contains(name) {
                try? FileManager.default.removeItem(at: folder.appendingPathComponent(name))
            }
        }
    }

    private func enqueue(_ work: @escaping @Sendable () -> Void) {
        let before = lastWork
        lastWork = Task.detached(priority: .utility) {
            await before?.value
            work()
        }
    }

    private nonisolated static func read(_ file: URL) -> Kept? {
        guard let data = try? Data(contentsOf: file) else { return nil }
        return try? JSONDecoder().decode(Kept.self, from: data)
    }
}
