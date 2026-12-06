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
//  What is added around that add (`saving`, which `AddLiveTVSourceContent.save` runs its check and
//  add through, one marked line) is `RemediaSourceSave`'s, in RemediaCore, which every app's form
//  saves through:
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
    /// The form Edit Source opened last: its fields, and the save of the source it was opened on
    /// (`RemediaSourceSave`, which holds the rules and whether the form still holds a saved password).
    /// A form the picker opens has fields of its own, so it is never taken for this one. Let go
    /// when the form's save has landed. A save that is refused or that fails keeps it: the form
    /// still says Save, and its next save is still that source's. So does a form that is left,
    /// until Edit Source is next opened, as `addSourceDraft` keeps a form's fields.
    /// A save's check and the load after it can be out for a minute, and its form left and Edit
    /// Source opened again meanwhile: the save keeps the source it started with, so that save is
    /// still its own source's when it lands.
    private static var editing: (draft: AddSourceDraft, save: RemediaSourceSave)?

    /// The save of the source these fields are the form of, when they are one's.
    private static func save(of draft: AddSourceDraft?) -> RemediaSourceSave? { editing.flatMap { $0.draft === draft ? $0.save : nil } }
    /// Whether this form is Edit Source's, not one that adds a source (RemediaDispatcharrAway).
    static func edits(_ draft: AddSourceDraft) -> Bool { save(of: draft) != nil }

    /// The forms a source is added with, which are the forms it is changed with.
    static let forms: Set<SettingsPage> = [.addPlaylistURL, .addXtream, .addDispatcharr, .addTvheadend]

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

    /// A source's page with Edit Source over Remove Source. A source that cannot be removed here,
    /// a server's own Live TV, is not saved here and cannot be changed here either: its page says
    /// where it is (`sayingWhere`).
    static func withEdit(_ rows: [SettingsRowItem]) -> [SettingsRowItem] {
        guard let id = SettingsContent.pendingSourceDetail?.id, let form = RemediaSourceSave.saved()[id].flatMap({ form(for: $0.type) }),
              let remove = rows.firstIndex(where: { $0.id == "removeSource" }) else { return rows }
        var rows = rows
        rows.insert(SettingsRowItem(id: "editSource", title: "Edit Source", kind: .navigationAction(form, value: nil, prepare: {
            // Read as the form opens: the source can have changed since its page drew its rows. One that has
            // gone meanwhile (removed on another device, saved under another address) has nothing to fill a
            // form in with, and opens the form a source is added with.
            let draft = AddSourceDraft()
            let save = RemediaSourceSave(sourceID: id)
            if let was = save?.was {
                draft.displayName = was.name
                draft.serverURL = was.baseURL ?? ""
                draft.username = was.username ?? ""
                draft.channelProfile = was.channelProfile ?? ""
                draft.m3uURL = was.m3uURL ?? ""
                draft.epgURL = was.epgURL ?? ""
                draft.password = save?.password ?? ""
            }
            SettingsContent.addSourceDraft = draft
            editing = save.map { (draft, $0) }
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
        guard let draft = SettingsContent.addSourceDraft, save(of: draft) != nil else { return rows }
        return rows.map { row in
            guard row.id == "addSourceConfirm" else { return row }
            return SettingsRowItem(id: "saveSource", title: draft.status == .checking ? "Checking…" : "Save", kind: row.kind)
        }
    }

    /// The title of the card a failed check shows. A source that was being changed was not being
    /// added (one marked line in `AddLiveTVSourceContent.fail`).
    static func failureTitle(_ title: String, for draft: AddSourceDraft?) -> String {
        save(of: draft) == nil ? title : String(localized: "Couldn't Save Source")
    }

    /// Where a password goes (`RemediaSourceSave.origin`).
    static func origin(of url: URL?) -> String? { RemediaSourceSave.origin(of: url) }

    /// The form's check and add of its fields, which made `request`. For a form that is
    /// adding a source that is all: `add` is run. For a source that is being changed, see
    /// `RemediaSourceSave`.
    static func saving(_ draft: AddSourceDraft, as request: Any, _ add: () async throws -> Void) async throws {
        guard let save = save(of: draft) else { return try await add() }
        try await save.save(as: request, password: draft.password, emptyPassword: { draft.password = "" }) {
            try await add()
            if editing?.draft === draft { editing = nil }
        }
    }
}
