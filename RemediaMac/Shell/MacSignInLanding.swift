// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2026 Bain Gurley

import SwiftUI

/// Call to action shown in place of content when no server is signed in.
struct MacSignInLanding: View {
    @State private var showingSignIn = false

    var body: some View {
        ContentUnavailableView {
            Label("Sign In to Jellyfin", systemImage: "person.crop.circle")
        } description: {
            Text("Sign in to watch your Jellyfin libraries on your Mac.")
        } actions: {
            Button("Sign In") { showingSignIn = true }.buttonStyle(.borderedProminent)
        }
        .sheet(isPresented: $showingSignIn) { MacServerSignInSheet(server: .jellyfin) }
    }
}
