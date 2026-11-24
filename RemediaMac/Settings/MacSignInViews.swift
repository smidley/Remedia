// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2026 Bain Gurley

import AppKit
import SwiftUI

/// A labelled form row for an address, name or login.
struct MacFormField: View {
    enum Kind { case text, url, username, password }

    let label: LocalizedStringKey
    @Binding var text: String
    let prompt: LocalizedStringKey
    let kind: Kind

    init(_ label: LocalizedStringKey, text: Binding<String>, prompt: LocalizedStringKey, kind: Kind = .text) {
        self.label = label
        self._text = text
        self.prompt = prompt
        self.kind = kind
    }

    var body: some View {
        if kind == .password {
            SecureField(label, text: $text, prompt: Text(prompt))
        } else {
            TextField(label, text: $text, prompt: Text(prompt))
                .autocorrectionDisabled(kind != .text)
        }
    }
}

/// Jellyfin. Signed out: address, username and password (and Quick Connect where the
/// server has it). Signed in: the server, the user and Sign Out. Parity source: IOSServerSignInView.
struct MacServerSignInSheet: View {
    let server: OtherServerKind
    @Environment(\.dismiss) private var dismiss
    @State private var address = ""
    @State private var username = ""
    @State private var password = ""
    @State private var isChecking = false
    @State private var failure: String?
    @State private var quickConnectCode: String?
    @State private var quickConnectTask: Task<Void, Never>?
    /// Bumped after a sign-in or sign-out, so the page re-reads the stored account.
    @State private var revision = 0
    @State private var confirmingSignOut = false

    private var name: String { server.kind.displayName }

    var body: some View {
        let _ = revision
        VStack(spacing: 0) {
            Form {
                if let account = server.account() {
                    signedInSections(account)
                } else {
                    signInSections
                }
            }
            .formStyle(.grouped)
            .disabled(isChecking)
            Divider()
            HStack {
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            .padding(12)
        }
        .frame(width: 460, height: 420)
        .alert("Couldn’t Sign In", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(failure ?? "")
        }
        .alert(quickConnectCode ?? "", isPresented: Binding(get: { quickConnectCode != nil },
                                                             set: { if !$0 { quickConnectCode = nil } })) {
            Button("Cancel", role: .cancel) { quickConnectTask?.cancel() }
        } message: {
            Text("On a device signed in to \(name), open Settings, choose Quick Connect and enter this code.")
        }
        .onDisappear { quickConnectTask?.cancel() }
    }

    @ViewBuilder
    private func signedInSections(_ account: (providerID: String, name: String)) -> some View {
        let synced = CloudSync.shared.isSynced(accountID: account.providerID)
        Section(name) {
            LabeledContent("Server", value: account.name)
            if let user = server.userName(), !user.isEmpty {
                LabeledContent("User", value: user)
            }
        }
        Section {
            Button("Sign Out…", role: .destructive) { confirmingSignOut = true }
                .confirmationDialog("Sign out of \(name)?", isPresented: $confirmingSignOut, titleVisibility: .visible) {
                    if synced {
                        Button("This Device Only") { signOut(.thisDevice) }
                        Button("All Devices", role: .destructive) { signOut(.everywhere) }
                    } else {
                        Button("Sign Out", role: .destructive) { signOut(nil) }
                    }
                } message: {
                    if synced {
                        Text("Your \(name) sign-in is shared through iCloud. Sign out of this device only, or of every device?")
                    } else {
                        Text("You can sign back in at any time.")
                    }
                }
        }
    }

    @ViewBuilder private var signInSections: some View {
        Section {
            MacFormField("Address", text: $address, prompt: "Required", kind: .url)
        } header: {
            Text("\(name) Server")
        } footer: {
            Text("Your \(name) server's address, with its port.")
        }
        Section {
            MacFormField("Username", text: $username, prompt: "Required", kind: .username)
            MacFormField("Password", text: $password, prompt: "None", kind: .password)
        } footer: {
            Text("Leave the password empty if the user has none.")
        }
        Section {
            HStack {
                Button(action: signIn) {
                    if isChecking, quickConnectTask == nil {
                        ProgressView().controlSize(.small)
                        Text("Signing In…")
                    } else {
                        Text("Sign In")
                    }
                }
                .keyboardShortcut(.defaultAction)
                if server.quickConnect != nil {
                    Button("Quick Connect", action: startQuickConnect)
                }
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
    }

    private func signOut(_ scope: SignOutScope?) {
        Task {
            await server.signOut(scope)
            revision += 1
        }
    }

    private var serverURL: URL? { URL(string: sanitizeURL(address)) }

    private func signIn() {
        let user = username.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = serverURL, !user.isEmpty else {
            failure = String(localized: "Enter your server's address and your username.")
            return
        }
        isChecking = true
        Task {
            defer { isChecking = false }
            do {
                try await server.signIn(url, user, password)
                password = ""
                revision += 1
            } catch {
                failure = server.failureMessage(error)
            }
        }
    }

    private func startQuickConnect() {
        guard let quickConnect = server.quickConnect else { return }
        guard let url = serverURL else {
            failure = String(localized: "Enter your server's address.")
            return
        }
        isChecking = true
        quickConnectTask = Task {
            defer {
                isChecking = false
                quickConnectCode = nil
                quickConnectTask = nil
            }
            do {
                try await quickConnect(url) { quickConnectCode = $0 }
                revision += 1
            } catch where isCancellationError(error) {
            } catch {
                // One alert at a time: the code alert goes before the failure shows.
                quickConnectCode = nil
                failure = server.quickConnectFailureMessage(error)
            }
        }
    }
}
