// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2025-2026 Bain Gurley

import SwiftUI

/// The Account sheet behind every tab's avatar: profile, server, settings pages, About.
struct IOSAccountView: View {
    /// "1.0 (21)": the version and the build.
    private static var version: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "\(short) (\(build))"
    }

    @ObservedObject private var sync = CloudSync.shared
    @Environment(\.dismiss) private var dismiss
    @State private var appIcon = AppIcon.current
    /// Bumped when the sheet shows again, so the server rows re-read their stored accounts.
    @State private var serverRevision = 0

    var body: some View {
        NavigationStack {
            Form {
                serversSection

                Section("Settings") {
                    NavigationLink {
                        IOSHomeSettingsView()
                    } label: {
                        Label("Home", systemImage: "house")
                    }
                    NavigationLink {
                        IOSLibrarySettingsView()
                    } label: {
                        Label("Library", systemImage: "rectangle.stack")
                    }
                    NavigationLink {
                        IOSPlaybackSettingsView()
                    } label: {
                        Label("Playback", systemImage: "play.rectangle")
                    }
                    if RemediaScope.photos {
                        NavigationLink {
                            IOSPhotoSettingsView()
                        } label: {
                            Label("Photos", systemImage: "photo.on.rectangle")
                        }
                    }
                    NavigationLink {
                        IOSDownloadSettingsView()
                    } label: {
                        Label("Downloads", systemImage: "arrow.down.circle")
                    }
                    Picker(selection: Binding(get: { appIcon }, set: { appIcon = $0; $0.apply() })) {
                        ForEach(AppIcon.allCases) { Text($0.title).tag($0) }
                    } label: {
                        Label("App Icon", systemImage: "app.badge")
                    }
                    .pickerStyle(.navigationLink)
                    NavigationLink {
                        IOSLiveTVSettingsView()
                    } label: {
                        Label("Live TV", systemImage: "play.tv")
                    }
                }

                Section {
                    Toggle("iCloud Sync", isOn: Binding(get: { sync.isEnabled }, set: { sync.setEnabled($0) }))
                } footer: {
                    Text(sync.status == .noAccount
                         ? "Sign in to iCloud in the Settings app to sync."
                         : "Keeps your settings, servers and Live TV sources the same on your Apple TV, iPhone and iPad. Sign-ins are stored encrypted in iCloud. Watch progress comes from your servers and is not part of this.")
                }

                Section("About") {
                    LabeledContent("Version", value: Self.version)
                    NavigationLink("Licenses") { IOSLicensesView() }
                }
            }
            .onAppear { serverRevision += 1 }
            .navigationTitle("Account")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(role: .confirm) { dismiss() }
                }
            }
        }
    }

    private var serversSection: some View {
        Section("Servers") {
            let _ = serverRevision
            ForEach(OtherServerKind.all, id: \.kind) { server in
                NavigationLink {
                    IOSServerSignInView(server: server)
                } label: {
                    LabeledContent {
                        Text(server.account()?.name ?? "")
                    } label: {
                        Label("\(server.kind.displayName) Server", systemImage: "server.rack")
                    }
                }
            }
        }
    }
}
