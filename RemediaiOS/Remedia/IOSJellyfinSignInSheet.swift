// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  IOSJellyfinSignInSheet.swift
//  Remedia
//
//  The Jellyfin sign-in as a sheet of its own, for the signed-out prompt on Home, Library
//  and Search. Account > Jellyfin Server shows the same form.
//

import SwiftUI

struct IOSJellyfinSignInSheet: View {
    @EnvironmentObject private var browse: BrowseStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            IOSServerSignInView(server: .jellyfin)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(role: .close) { dismiss() }
                    }
                }
        }
        // Signed in: back to the page that asked, which has content now.
        .onChange(of: browse.hasServers) { _, signedIn in
            if signedIn { dismiss() }
        }
    }
}
