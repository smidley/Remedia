// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaSourceEdit.swift
//  Remedia
//
//  A Live TV source of the user's own can be changed after it is added.
//
//  A source's page has an Edit Source row over Remove Source. It opens the form the source was
//  added with, filled in with what the source was saved with, and the form's last row reads Save.
//  Saving is adding: the form's own check of the connection and its own add run, unchanged, so what
//  does not connect is not saved, and what was typed stays on the form with the reason on a card.
//
//  What this file adds is around that add (`saving`, which `AddLiveTVSourceContent.save` runs its
//  check and add through, one marked line):
//
//  - An address another source has is refused before anything is checked. The add under an id
//    that is in use changes the source that has it, so the edit would change another source.
//  - While the check and the add run, the store is told which source is being changed
//    (`LiveTVDataStore.remediaChanging`). The store keeps a source by an id made of its address,
//    so a source saved under the address it had is changed in place by the add itself, and one
//    saved under another address is another source to the store. Told, the add gives that other
//    source the name the old one has, where a second source of a taken name is given a number, and
//    a Dispatcharr source saved in place with no sign-in keeps its key: the app never kept that
//    password, so the form has none to show, and the add with no sign-in saves no key.
//  - After an add under another address the source it was gives way, and its channels keep their
//    place among the favourites, the recent channels and what For You learnt
//    (`remediaMoveChannels`). To its user it is the same source. A channel is told apart by its
//    own key in the playlist, not by the link, so a provider's new link keeps them. The places
//    are moved in this Apple TV's own settings: the two lists of favourites reach other devices
//    where iCloud carries them, and the rest is each device's own.
//  - One save of a source at a time, and only of a source that is there. A second save begun
//    while the first is out is refused: under two new addresses the second found no source to
//    give way, and was added beside the first. So is the save of a form whose source has gone
//    since the form was opened (saved under another address by a save that was out then, or
//    removed on another device): it would add a source beside the one that moved, or put back
//    one that was removed.
//  - A saved password goes to the address it was saved for, and to no other
//    (`asksForThePasswordAgain`): the first save of a login under another host, another port or
//    another scheme is refused before anything is sent, and the form asks for the password again.
//
//  Nothing is added a second time to put a name or a key right: an add makes a new provider, and
//  one made after the store's load has not read its playlist, so its guide would fail until the
//  next load of the channels.
//
//  No line of the forms' builders changed: a form is told it has a draft, as its picker tells it,
//  and `SettingsContent.remediaRows` gives its last row the word. The two marked lines in the
//  forms' file are in `save`, which runs its check and add through `saving`, and in `fail`, which
//  titles its card.
//

import UIKit

@MainActor
enum RemediaSourceEdit {
    /// The form Edit Source opened last: its fields, and the id of the source it was opened on.
    /// A form the picker opens has fields of its own, so it is never taken for this one. Let go
    /// when the form's save has landed. A save that is refused or that fails keeps it: the form
    /// still says Save, and its next save is still that source's. So does a form that is left,
    /// until Edit Source is next opened, as `addSourceDraft` keeps a form's fields.
    /// A save's check and the load after it can be out for a minute, and its form left and Edit
    /// Source opened again meanwhile: `saving` keeps the id it started with, so that save is
    /// still its own source's when it lands.
    ///
    /// `filled` says the form was filled in with a saved password and has not been asked for it
    /// again since (`asksForThePasswordAgain`): what its Password row holds may be that password,
    /// or what was typed onto it.
    private static var editing: (id: String, draft: AddSourceDraft, filled: Bool)?

    /// The id of the source these fields are the form of, when they are one's.
    private static func source(of draft: AddSourceDraft?) -> String? { editing.flatMap { $0.draft === draft ? $0.id : nil } }
    /// Whether this form is Edit Source's, not one that adds a source (RemediaDispatcharrAway).
    static func edits(_ draft: AddSourceDraft) -> Bool { source(of: draft) != nil }

    /// The forms a source is added with, which are the forms it is changed with.
    static let forms: Set<SettingsPage> = [.addPlaylistURL, .addXtream, .addDispatcharr, .addTvheadend]

    /// What each saved source was saved with, by its id: its addresses and its login among them,
    /// as iCloud would carry them. A server's own Live TV is not saved, so it is not here.
    private static func saved() -> [String: LiveTVSyncBody] {
        let prefix = LiveTVDataStore.syncID(forSource: "")
        return Dictionary(LiveTVDataStore.shared.syncExports().compactMap { export in
            SyncBodies.decode(LiveTVSyncBody.self, export.body).map { (String(export.id.dropFirst(prefix.count)), $0) }
        }, uniquingKeysWith: { first, _ in first })
    }

    /// The form a kind of source is added with. A Threadfin server is saved as its playlist.
    private static func form(for type: String) -> SettingsPage? {
        switch type {
        case "m3u": .addPlaylistURL
        case "xtream": .addXtream
        case "dispatcharr": .addDispatcharr
        case "tvheadend": .addTvheadend
        default: nil
        }
    }

    /// The id a form's fields are saved under, by the request they made.
    private static func id(savedBy request: Any) -> String? {
        switch request {
        case let playlist as LiveTVSourceConnector.PlaylistRequest: LiveTVDataStore.m3uSourceId(for: playlist.m3uURL)
        case let login as LiveTVSourceConnector.XtreamRequest: LiveTVDataStore.xtreamSourceId(for: login.account)
        case let tuner as LiveTVSourceConnector.TvheadendRequest: LiveTVDataStore.tvheadendSourceId(for: tuner.account)
        // As `addDispatcharrSource` names one: the store has no function for it.
        case let server as LiveTVSourceConnector.ServerRequest: "dispatcharr:\(server.baseURL.absoluteString)"
        default: nil
        }
    }

    /// A source's page with Edit Source over Remove Source. A source that cannot be removed here,
    /// a server's own Live TV, is not saved here and cannot be changed here either: its page says
    /// where it is (`sayingWhere`).
    static func withEdit(_ rows: [SettingsRowItem]) -> [SettingsRowItem] {
        guard let id = SettingsContent.pendingSourceDetail?.id, let form = saved()[id].flatMap({ form(for: $0.type) }),
              let remove = rows.firstIndex(where: { $0.id == "removeSource" }) else { return rows }
        var rows = rows
        rows.insert(SettingsRowItem(id: "editSource", title: "Edit Source", kind: .navigationAction(form, value: nil, prepare: {
            // Read as the form opens: the source can have changed since its page drew its rows. One that has
            // gone meanwhile (removed on another device, saved under another address) has nothing to fill a
            // form in with, and opens the form a source is added with.
            let draft = AddSourceDraft()
            let was = saved()[id]
            if let was {
                draft.displayName = was.name
                draft.serverURL = was.baseURL ?? ""
                draft.username = was.username ?? ""
                draft.channelProfile = was.channelProfile ?? ""
                draft.m3uURL = was.m3uURL ?? ""
                draft.epgURL = was.epgURL ?? ""
                // What a Dispatcharr source keeps is a key, not the password it was traded for.
                draft.password = was.type == "dispatcharr" ? "" : was.secret ?? ""
            }
            SettingsContent.addSourceDraft = draft
            editing = was.map { _ in (id, draft, !draft.password.isEmpty) }
        })), at: remove)
        return rows
    }

    /// The page of a server's own Live TV, which has no Edit Source and no Remove Source: the
    /// source comes with the server's sign-in, and what it plays is set up on the server. Nothing
    /// on the page said so, and it read as the page of a source that cannot be removed, though it
    /// is changed and removed in Jellyfin.
    /// Where Remove Source stands on the page of a source added here, this page ends in a line
    /// that says where: one to read, which cannot be selected. Not on the page of one that is
    /// switched off, which is its switch alone.
    static func sayingWhere(_ rows: [SettingsRowItem]) -> [SettingsRowItem] {
        guard let type = SettingsContent.pendingSourceDetail?.sourceType, type.followsServer,
              let server = MediaProviderKind(rawValue: type.rawValue)?.displayName,
              rows.contains(where: { $0.id == "refreshChannels" }) else { return rows }
        return rows + [SettingsRowItem(id: "src_changedIn", title: "Change or Remove", kind: .info(value: {
            String(localized: "source.changedIn", defaultValue: "In \(server)")
        }))]
    }

    /// A source's form while that source is being changed: its last row saves. The form a source
    /// is added with keeps its own last row, since its picker gives it fields of its own.
    static func asEdit(_ rows: [SettingsRowItem]) -> [SettingsRowItem] {
        guard let draft = SettingsContent.addSourceDraft, source(of: draft) != nil else { return rows }
        return rows.map { row in
            guard row.id == "addSourceConfirm" else { return row }
            return SettingsRowItem(id: "saveSource", title: draft.status == .checking ? "Checking…" : "Save", kind: row.kind)
        }
    }

    /// The title of the card a failed check shows. A source that was being changed was not being
    /// added (one marked line in `AddLiveTVSourceContent.fail`).
    static func failureTitle(_ title: String, for draft: AddSourceDraft?) -> String {
        source(of: draft) == nil ? title : String(localized: "Couldn't Save Source")
    }

    /// A saved password goes to the address it was saved for, and to no other. The form of a login
    /// (Xtream Codes, Tvheadend) is filled in with the password its source has, shown as dots, and
    /// the form's check sends what the form holds to whatever address it names. With the address
    /// changed to a server of their own, whoever holds the remote could have had the password sent
    /// there without ever reading it. So the first save of such a form under another address is
    /// refused before anything is sent, and the form asks for the password again: its field is
    /// emptied, and a card says why. What is typed into the emptied field is the user's own to send.
    ///
    /// Another address is another scheme, host or port (`origin`). Another port is another server.
    /// And with `https` changed to `http` on the same host the password would cross the network in
    /// the clear, for whoever is on that network to read. Another path there is the same server: a
    /// slip in the address is mended without typing the password again.
    ///
    /// Whatever the field holds by then, not only the saved password as it was. A filled field's
    /// keyboard opens on the saved password, so what it hands back can be that password with a
    /// letter added, which tells it as well. A new password typed before that first save is
    /// therefore asked for once more too.
    ///
    /// The other kinds need none of this. A Dispatcharr key stays only with a save under the
    /// address it has (`addDispatcharrSource` in the store), and the form never holds it. A
    /// playlist's two links, to the playlist and to its guide, are each a field shown in full,
    /// login and all: nothing of them is sent that the form does not show.
    ///
    /// ponytail: a password typed before the first save under a new address is typed twice. Open a
    /// filled field's keyboard empty, and count what it hands back as typed, if that is ever met.
    private static func asksForThePasswordAgain(_ draft: AddSourceDraft, of old: String, as request: Any) throws {
        guard let editing, editing.draft === draft, editing.filled else { return }
        // An emptied field holds nothing of the saved password: what is typed into it from here on is the user's own.
        guard !draft.password.isEmpty else { Self.editing?.filled = false; return }
        let server: URL
        switch request {
        case let login as LiveTVSourceConnector.XtreamRequest: server = login.account.server
        case let tuner as LiveTVSourceConnector.TvheadendRequest: server = tuner.account.server
        default: return
        }
        // Only there. An address with no scheme or host to go by is not that address.
        if let to = origin(of: server), to == origin(of: saved()[old]?.baseURL.flatMap { URL(string: $0) }) { return }
        draft.password = ""
        Self.editing?.filled = false
        throw LiveTVConnectError.source(String(localized: "The address has changed. Enter the password again."))
    }

    /// Where a password goes: an address's scheme, host and port, the port its scheme stands for
    /// where none is written. Nil for an address with no scheme or no host.
    static func origin(of url: URL?) -> String? {
        guard let scheme = url?.scheme?.lowercased(), let host = url?.host?.lowercased(), !host.isEmpty else { return nil }
        return "\(scheme)://\(host):\(url?.port ?? (scheme == "https" ? 443 : 80))"
    }

    /// The form's check and add of its fields, which made `request`. For a form that is
    /// adding a source that is all: `add` is run. For a source that is being changed, see the
    /// head of this file.
    static func saving(_ draft: AddSourceDraft, as request: Any, _ add: () async throws -> Void) async throws {
        guard let old = source(of: draft), let new = id(savedBy: request) else { return try await add() }
        let store = LiveTVDataStore.shared
        // One save of a source at a time. A form can be saved again while its check is out: typing in any field
        // but the name lets its last row be pressed again, and so does opening Edit Source anew.
        guard store.remediaChanging.insert(old).inserted else {
            throw LiveTVConnectError.source(String(localized: "This source is still being saved. Try again in a moment."))
        }
        defer { store.remediaChanging.remove(old) }
        // And only of a source that is there. This form's source can have gone since the form was opened: saved
        // under another address by a save that was out then, or removed on another device. One that is in use
        // is asked for, not one that is saved: a source withheld from a profile held to limits is refused too.
        // It is not that profile's to change, and a save of it would be held beside the one it has.
        guard store.hasSource(id: old) else {
            throw LiveTVConnectError.source(String(localized: "This source has changed or is no longer here. Go back to Live TV Sources and start again."))
        }
        if new != old, saved()[new] != nil {
            throw LiveTVConnectError.source(String(localized: "Another source already uses this address."))
        }
        try asksForThePasswordAgain(draft, of: old, as: request)
        // ponytail: `add` is the form's check, its add, and the load of every source's channels and guide, and the
        // hand-over below waits for all of it. If the app is ended in between, both sources are left, with the
        // channels' places on the old one. Hand over inside the store's add if that is ever met.
        try await add()
        if editing?.draft === draft { editing = nil }
        // Its page is on its way out, and a form that was typed in while its check was out can be pressed once
        // more as it goes. It is no longer an edit by then, so nothing would ask where its password is going.
        draft.password = ""   // the form is done with
        // Saved under another address, and both are there: the one it was gives way as Remove Source's "all
        // devices" removes one, so on every device that shares it where iCloud holds it, and the new one reaches
        // them as any added source does. Its channels' places move in this Apple TV's settings.
        guard new != old, store.hasSource(id: new), store.hasSource(id: old) else { return }
        store.remediaMoveChannels(ofSource: old, to: new)
        await store.removeSource(id: old, scope: .everywhere)
    }
}
