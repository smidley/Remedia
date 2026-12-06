// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import SwiftUI

/// A labelled form row for an address, name or login.
struct VisionFormField: View {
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
                .textContentType(.password)
        } else {
            TextField(label, text: $text, prompt: Text(prompt))
                .keyboardType(kind == .url ? .URL : .default)
                .textInputAutocapitalization(kind == .text ? .sentences : .never)
                .autocorrectionDisabled(kind != .text)
        }
    }
}

/// Signs in to a Jellyfin server: its address, a user name and a password, or Quick Connect
/// where the server has it. An address typed with no scheme is read as the Apple TV reads one
/// (`RemediaServerAddress`). `done` runs once signed in.
struct VisionJellyfinSignInForm: View {
    @State var address: String
    var done: () -> Void = {}
    @State private var username = ""
    @State private var password = ""
    @State private var isChecking = false
    @State private var failure: String?
    @State private var quickConnectCode: String?
    @State private var quickConnectTask: Task<Void, Never>?

    private let server = OtherServerKind.jellyfin

    var body: some View {
        Form {
            Section {
                VisionFormField("Address", text: $address, prompt: "Required", kind: .url)
            } header: {
                Text("Jellyfin Server")
            } footer: {
                Text("Your Jellyfin server's address, with its port.")
            }
            Section {
                VisionFormField("Username", text: $username, prompt: "Required", kind: .username)
                VisionFormField("Password", text: $password, prompt: "None", kind: .password)
            } footer: {
                Text("Leave the password empty if the user has none.")
            }
            Section {
                Button(action: signIn) {
                    HStack {
                        Text(isChecking && quickConnectTask == nil ? String(localized: "Signing In…") : String(localized: "Sign In"))
                        if isChecking, quickConnectTask == nil { ProgressView() }
                    }
                }
                Button("Use Quick Connect", action: startQuickConnect)
            }
        }
        .navigationTitle("Sign In")
        .disabled(isChecking)
        .alert("Couldn't Sign In", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(failure ?? "")
        }
        .alert(quickConnectCode ?? "", isPresented: Binding(get: { quickConnectCode != nil },
                                                             set: { if !$0 { quickConnectCode = nil } })) {
            Button("Cancel", role: .cancel) { quickConnectTask?.cancel() }
        } message: {
            Text("On a device signed in to Jellyfin, open Settings, choose Quick Connect and enter this code.")
        }
        .onDisappear { quickConnectTask?.cancel() }
    }

    private var serverURL: URL? { RemediaServerAddress.url(typed: address) }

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
                done()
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
                done()
            } catch where isCancellationError(error) {
            } catch {
                // One alert at a time: the code alert goes before the failure shows.
                quickConnectCode = nil
                failure = server.quickConnectFailureMessage(error)
            }
        }
    }
}
