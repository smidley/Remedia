// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2025-2026 Bain Gurley

import SwiftUI
import UIKit

/// Call to action shown in place of content: sign in to the Jellyfin server.
struct IOSConnectView: View {
    @EnvironmentObject private var app: AppSession
    @State private var showingSignIn = false

    var body: some View {
        ContentUnavailableView {
            Label("Sign In to Jellyfin", systemImage: "person.crop.circle")
        } description: {
            Text("Sign in to watch your Jellyfin libraries on iPhone and iPad.")
        } actions: {
            Button("Sign In") { showingSignIn = true }
                .buttonStyle(.borderedProminent)
        }
        .sheet(isPresented: $showingSignIn) { IOSJellyfinSignInSheet().iosSessionObjects(app) }
    }
}

struct IOSAccountAvatar: View {
    let url: URL?
    var size: CGFloat = 44

    var body: some View {
        IOSShellArtwork(url: url) {
            Image(systemName: "person.fill")
                .font(.system(size: size * 0.45))
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(.thinMaterial)
        }
        .frame(width: size, height: size)
        .clipShape(.circle)
        .overlay { Circle().strokeBorder(.separator, lineWidth: 0.5) }
        .accessibilityHidden(true)
    }
}

/// A remote image through `IOSArtworkCache`, with a placeholder until it loads.
struct IOSShellArtwork<Placeholder: View>: View {
    let url: URL?
    @ViewBuilder let placeholder: () -> Placeholder
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                placeholder()
            }
        }
        .task(id: url) {
            image = nil
            guard let url, let loaded = await IOSArtworkCache.shared.image(for: url), !Task.isCancelled else { return }
            image = loaded
        }
    }
}
