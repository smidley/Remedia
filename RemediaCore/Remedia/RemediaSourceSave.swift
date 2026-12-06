// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import Foundation

/// The save of a Live TV source of the user's own that Edit Source opened: the rules every app's
/// form saves through. Saving is adding: the form's own check and add run, unchanged, inside
/// `save`. Around them:
///
/// - One save of a source at a time, and only of a source that is there (`hasSource`): a second
///   save begun while the first is out, or the save of a form whose source has gone since it was
///   opened, would add a source beside the one that moved, or put back one that was removed.
/// - An address another saved source has is refused before anything is checked: the add under an
///   id that is in use changes the source that has it.
/// - While the check and the add run, the store is told which source is being changed
///   (`LiveTVDataStore.remediaChanging`), so a source saved under another address keeps its name,
///   and a Dispatcharr source saved in place with no sign-in keeps its key.
/// - After an add under another address the source it was gives way on every device, and its
///   channels keep their places (`remediaMoveChannels`).
/// - A saved password goes to the scheme, host and port it was saved for, and to no other
///   (`asksForThePasswordAgain`).
@MainActor
final class RemediaSourceSave {
    /// The saved source the form changes.
    let id: String
    /// What the source was saved with when the form opened: what the form is filled in with.
    let was: LiveTVSyncBody
    /// The form was filled in with a saved password and has not been asked for it again since:
    /// what its password field holds may be that password, or what was typed onto it.
    private(set) var filled: Bool

    /// Nil for a source that is not saved here (a server's own Live TV) or has gone.
    init?(sourceID: String) {
        guard let was = Self.saved()[sourceID] else { return nil }
        id = sourceID
        self.was = was
        filled = !Self.password(of: was).isEmpty
    }

    /// The password the form opens with. What a Dispatcharr source keeps is a key, not the password
    /// it was traded for, so its form shows none.
    var password: String { Self.password(of: was) }

    private static func password(of body: LiveTVSyncBody) -> String {
        body.type == "dispatcharr" ? "" : body.secret ?? ""
    }

    /// What each saved source was saved with, by its id: its addresses and its login among them,
    /// as iCloud would carry them. A server's own Live TV is not saved, so it is not here.
    static func saved() -> [String: LiveTVSyncBody] {
        let prefix = LiveTVDataStore.syncID(forSource: "")
        return Dictionary(LiveTVDataStore.shared.syncExports().compactMap { export in
            SyncBodies.decode(LiveTVSyncBody.self, export.body).map { (String(export.id.dropFirst(prefix.count)), $0) }
        }, uniquingKeysWith: { first, _ in first })
    }

    /// The id a form's fields are saved under, by the request they made.
    static func id(savedBy request: Any) -> String? {
        switch request {
        case let playlist as LiveTVSourceConnector.PlaylistRequest: LiveTVDataStore.m3uSourceId(for: playlist.m3uURL)
        case let login as LiveTVSourceConnector.XtreamRequest: LiveTVDataStore.xtreamSourceId(for: login.account)
        case let tuner as LiveTVSourceConnector.TvheadendRequest: LiveTVDataStore.tvheadendSourceId(for: tuner.account)
        // As `addDispatcharrSource` names one: the store has no function for it.
        case let server as LiveTVSourceConnector.ServerRequest: "dispatcharr:\(server.baseURL.absoluteString)"
        default: nil
        }
    }

    /// Where a password goes: an address's scheme, host and port, the port its scheme stands for
    /// where none is written. Nil for an address with no scheme or no host.
    nonisolated static func origin(of url: URL?) -> String? {
        guard let scheme = url?.scheme?.lowercased(), let host = url?.host?.lowercased(), !host.isEmpty else { return nil }
        return "\(scheme)://\(host):\(url?.port ?? (scheme == "https" ? 443 : 80))"
    }

    /// A saved password goes to the address it was saved for, and to no other. The form of a login
    /// (Xtream Codes, Tvheadend) is filled in with the password its source has, and its check sends
    /// what the form holds to whatever address it names. So the first save of such a form under
    /// another scheme, host or port is refused before anything is sent, the password field is
    /// emptied, and the form says why. Another path is the same server. Whatever the field holds by
    /// then counts, not only the saved password as it was: what is typed onto it can tell it as well.
    ///
    /// ponytail: a password typed before the first save under a new address is typed twice. Open a
    /// filled field empty, and count what it hands back as typed, if that is ever met.
    private func asksForThePasswordAgain(as request: Any, password: String, emptyPassword: () -> Void) throws {
        guard filled else { return }
        // An emptied field holds nothing of the saved password: what is typed into it from here on is the user's own.
        guard !password.isEmpty else { filled = false; return }
        let server: URL
        switch request {
        case let login as LiveTVSourceConnector.XtreamRequest: server = login.account.server
        case let tuner as LiveTVSourceConnector.TvheadendRequest: server = tuner.account.server
        default: return
        }
        // Only there. An address with no scheme or host to go by is not that address.
        if let to = Self.origin(of: server), to == Self.origin(of: Self.saved()[id]?.baseURL.flatMap { URL(string: $0) }) { return }
        emptyPassword()
        filled = false
        throw LiveTVConnectError.source(String(localized: "The address has changed. Enter the password again."))
    }

    /// The form's check and add of its fields, which made `request`, run as this source's save.
    /// `password` is what the form's password field holds, and `emptyPassword` empties it: once the
    /// address has changed, and once the source is saved.
    func save(as request: Any, password: String, emptyPassword: () -> Void, add: () async throws -> Void) async throws {
        let old = id
        guard let new = Self.id(savedBy: request) else { return try await add() }
        let store = LiveTVDataStore.shared
        // One save of a source at a time. A form can be saved again while its check is out.
        guard store.remediaChanging.insert(old).inserted else {
            throw LiveTVConnectError.source(String(localized: "This source is still being saved. Try again in a moment."))
        }
        defer { store.remediaChanging.remove(old) }
        // And only of a source that is there. One that is in use is asked for, not one that is saved: a source
        // withheld from a profile held to limits is not that profile's to change.
        guard store.hasSource(id: old) else {
            throw LiveTVConnectError.source(String(localized: "This source has changed or is no longer here. Go back to Live TV Sources and start again."))
        }
        if new != old, Self.saved()[new] != nil {
            throw LiveTVConnectError.source(String(localized: "Another source already uses this address."))
        }
        try asksForThePasswordAgain(as: request, password: password, emptyPassword: emptyPassword)
        // ponytail: `add` is the form's check, its add, and the load of every source's channels and guide, and the
        // hand-over below waits for all of it. If the app is ended in between, both sources are left, with the
        // channels' places on the old one. Hand over inside the store's add if that is ever met.
        try await add()
        // The form is done with: pressed once more as it goes, it is no longer an edit.
        emptyPassword()
        // Saved under another address, and both are there: the one it was gives way on every device, as Remove
        // Source's "all devices" removes one. Its channels' places move in this device's settings.
        guard new != old, store.hasSource(id: new), store.hasSource(id: old) else { return }
        store.remediaMoveChannels(ofSource: old, to: new)
        await store.removeSource(id: old, scope: .everywhere)
    }
}
