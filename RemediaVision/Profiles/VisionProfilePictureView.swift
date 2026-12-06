// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import SwiftUI

/// The pictures a profile can have. The first place is the user's own face (the server's picture
/// or the initial). With `sends`, a chosen picture is also set as the user's picture on the
/// Jellyfin server, by the shared rules: asked first where the server has a picture this app did
/// not put there.
struct VisionProfilePictureView: View {
    let userID: String
    let sends: Bool
    @Environment(\.dismiss) private var dismiss
    @State private var standing: RemediaProfiles.PictureStanding?
    @State private var replacing: (name: String, tag: String)?

    private var profile: RemediaProfiles.Profile? { RemediaProfiles.all.first { $0.id == userID } }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 120), spacing: 24)], spacing: 24) {
                    if let profile {
                        place(chosen: profile.picture == nil) { VisionProfileFace(profile: Self.own(profile), size: 120) } action: { choose(nil) }
                            .accessibilityLabel(profile.account.userName)
                    }
                    ForEach(RemediaProfilePictures.all, id: \.name) { picture in
                        place(chosen: profile?.picture == picture.name) {
                            VisionImage(url: picture.url).frame(width: 120, height: 120).clipShape(Circle())
                        } action: { choose(picture.name) }
                        .accessibilityLabel(picture.spoken)
                    }
                }
                .padding(32)
            }
            .navigationTitle(profile.map { Text("Picture for \($0.account.userName)") } ?? Text("Picture"))
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
        .task {
            guard sends else { return }
            standing = await RemediaProfiles.pictureStanding(of: userID)
        }
        .confirmationDialog(Text("Replace \(profile?.account.userName ?? "")'s Picture on Jellyfin?"),
                            isPresented: Binding(get: { replacing != nil }, set: { if !$0 { replacing = nil } }),
                            titleVisibility: .visible) {
            if let replacing {
                Button("Replace on Jellyfin") { keep(replacing.name, sends: true, over: replacing.tag) }
                Button("This Vision Pro Only") { keep(replacing.name, sends: false) }
            }
        } message: {
            Text("The picture there now was not chosen on this Vision Pro. The server keeps no copy of it.")
        }
    }

    /// The face the user has with no picture chosen here.
    private static func own(_ profile: RemediaProfiles.Profile) -> RemediaProfiles.Profile {
        var own = profile
        own.picture = nil
        return own
    }

    private func place(chosen: Bool, @ViewBuilder _ image: () -> some View, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            image()
                .overlay { if chosen { Circle().stroke(.white, lineWidth: 4) } }
        }
        .buttonStyle(.plain)
        .buttonBorderShape(.circle)
        .hoverEffect()
    }

    /// The user's own face takes nothing off the server: nothing here deletes a picture there.
    private func choose(_ name: String?) {
        guard let name, sends, let profile else { return keep(name, sends: false) }
        switch RemediaProfiles.picturePlan(standing, of: profile) {
        case .send: keep(name, sends: true)
        case .ask(let tag): replacing = (name, tag)
        case .local(let why):
            RemediaProfiles.pictureNote("Profile picture: kept on this device only, " + why)
            keep(name, sends: false)
        }
    }

    private func keep(_ name: String?, sends: Bool, over tag: String? = nil) {
        RemediaProfiles.setPicture(name, for: userID, sends: sends, replacing: tag)
        if sends { Task { await RemediaProfilePictures.send(for: userID) } }
        dismiss()
    }
}
