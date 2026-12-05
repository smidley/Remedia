// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import SwiftUI

/// The Jellyfin server's page. Signed out: the search of the network and the sign-in form.
/// Signed in: the users saved on this device, Add User, When the App Opens, the server, Sign Out.
struct VisionJellyfinSettings: View {
    @ObservedObject var gate: VisionProfileGate
    @State private var adding = false
    @State private var choosingPicture: String?
    @State private var confirmingSignOut = false

    private var users: [RemediaProfiles.Profile] {
        _ = gate.roster
        return RemediaProfiles.all
    }

    var body: some View {
        if let account = JellyfinSession.account {
            signedIn(account)
        } else {
            VisionConnectView {}
        }
    }

    private func signedIn(_ account: JellyfinSession.Account) -> some View {
        List {
            Section("Users") {
                ForEach(users, id: \.id) { user in
                    NavigationLink { VisionUserSettings(userID: user.id, gate: gate) } label: {
                        HStack(spacing: 16) {
                            VisionProfileFace(profile: user, size: 44)
                            Text(verbatim: user.account.userName)
                        }
                    }
                }
                Button("Add User") { adding = true }
                if users.count > 1 {
                    Picker("When the App Opens", selection: Binding(
                        get: { RemediaProfiles.startUserID ?? "" },
                        set: { RemediaProfiles.startUserID = $0.isEmpty ? nil : $0 })) {
                        Text("Ask Who's Watching").tag("")
                        ForEach(users.filter { !RemediaProfilePIN.has($0.id) }, id: \.id) { Text(verbatim: $0.account.userName).tag($0.id) }
                    }
                }
            }
            Section("Server") {
                LabeledContent("Server", value: account.serverName)
                LabeledContent("User", value: account.userName)
            }
            Section {
                Button("Sign Out", role: .destructive) { confirmingSignOut = true }
            }
        }
        .navigationTitle("Jellyfin Server")
        .sheet(isPresented: $adding) {
            VisionAddUserSheet { added in
                adding = false
                // A user who has just signed in sends the picture chosen now to the server too.
                if let added { choosingPicture = added }
            }
        }
        .sheet(item: Binding(get: { choosingPicture.map(Chosen.init) }, set: { choosingPicture = $0?.id })) {
            VisionProfilePictureView(userID: $0.id, sends: true)
        }
        .confirmationDialog("Sign Out of Jellyfin?", isPresented: $confirmingSignOut, titleVisibility: .visible) {
            if CloudSync.shared.isSynced(accountID: account.providerID), !RemediaProfiles.activeHasLimits {
                Button("This Device Only") { signOut(.thisDevice) }
                Button("All Devices", role: .destructive) { signOut(.everywhere) }
            } else {
                Button("Sign Out", role: .destructive) { signOut(nil) }
            }
        } message: {
            Text(users.count > 1 ? String(localized: "Every user on this device is signed out.") : String(localized: "You can sign back in at any time."))
        }
    }

    private func signOut(_ scope: SignOutScope?) {
        Task { await OtherServerKind.jellyfin.signOut(scope) }
    }
}

private struct Chosen: Identifiable { let id: String }

/// One saved user: its picture where it is the one user (with more, the pencil on Who's Watching
/// does that), its PIN, and Remove.
struct VisionUserSettings: View {
    let userID: String
    @ObservedObject var gate: VisionProfileGate
    @Environment(\.dismiss) private var dismiss
    @State private var settingPIN = false
    @State private var askingCurrent: PINNext?
    @State private var choosingPicture = false
    @State private var confirmingRemove = false

    private enum PINNext: String, Identifiable { case change, remove; var id: String { rawValue } }

    private var profile: RemediaProfiles.Profile? {
        _ = gate.roster
        return RemediaProfiles.all.first { $0.id == userID }
    }

    var body: some View {
        List {
            if let profile {
                Section {
                    HStack(spacing: 20) {
                        VisionProfileFace(profile: profile, size: 96)
                        Text(verbatim: profile.account.userName).font(.title)
                    }
                    if RemediaProfiles.all.count == 1 {
                        Button("Change Picture") { choosingPicture = true }
                    }
                }
                Section {
                    if RemediaProfilePIN.has(userID) {
                        Button("Change PIN") { askingCurrent = .change }
                        Button("Remove PIN", role: .destructive) { askingCurrent = .remove }
                    } else {
                        Button("Set PIN") { settingPIN = true }
                    }
                } footer: {
                    Text("A PIN keeps others out of this profile on this device.")
                }
                if RemediaProfiles.first?.id != userID, JellyfinSession.account?.userID != userID {
                    Section {
                        Button("Remove from This Device", role: .destructive) { confirmingRemove = true }
                    }
                }
            }
        }
        .navigationTitle(profile?.account.userName ?? "")
        .sheet(isPresented: $settingPIN) { VisionNewPINSheet(userID: userID) { settingPIN = false; gate.touch() } }
        .sheet(item: $askingCurrent) { next in
            VisionPINSheet(userID: userID, name: profile?.account.userName ?? "") { entered in
                askingCurrent = nil
                guard entered else { return }
                if next == .remove {
                    RemediaProfilePIN.set(nil, for: userID)
                    gate.touch()
                } else {
                    settingPIN = true
                }
            }
        }
        .sheet(isPresented: $choosingPicture) { VisionProfilePictureView(userID: userID, sends: true) }
        .confirmationDialog("Remove \(profile?.account.userName ?? "") from This Device?", isPresented: $confirmingRemove,
                            titleVisibility: .visible) {
            Button("Remove", role: .destructive) {
                Task {
                    await RemediaProfiles.remove(userID)
                    dismiss()
                }
            }
        } message: {
            Text("Its sign-in, PIN and picture are forgotten here.")
        }
    }
}

/// A new PIN, typed twice.
private struct VisionNewPINSheet: View {
    let userID: String
    let done: () -> Void
    @State private var first: String?
    @State private var pin = ""
    @State private var message: String?

    var body: some View {
        VStack(spacing: 28) {
            Text(first == nil ? String(localized: "Enter a New PIN") : String(localized: "Enter the PIN Again")).font(.title)
            SecureField("PIN", text: $pin)
                .keyboardType(.numberPad)
                .multilineTextAlignment(.center)
                .font(.largeTitle)
                .frame(width: 280)
                .onChange(of: pin) { _, typed in typedChanged(typed) }
            if let message { Text(message).foregroundStyle(.secondary) }
            Button("Cancel", role: .cancel) { done() }
        }
        .padding(48)
    }

    private func typedChanged(_ typed: String) {
        let digits = VisionPINModel.digits(typed)
        if digits != typed { pin = digits; return }
        guard digits.count == 4 else { return }
        pin = ""
        guard let first else {
            self.first = digits
            message = nil
            return
        }
        if first == digits {
            RemediaProfilePIN.set(digits, for: userID)
            done()
        } else {
            self.first = nil
            message = String(localized: "The PINs didn't match. Try again.")
        }
    }
}

/// Add User: a Jellyfin Quick Connect code, approved by whoever is added on a phone or computer
/// signed in as that user, or that user's name and password. Nobody is listed: the server is
/// never asked for its users. `done` is handed the user added, or nil.
private struct VisionAddUserSheet: View {
    let done: (String?) -> Void
    @State private var code: String?
    @State private var usePassword = false
    @State private var name = ""
    @State private var password = ""
    @State private var failure: String?
    @State private var waiting: Task<Void, Never>?
    @State private var wanted = true

    var body: some View {
        NavigationStack {
            Form {
                if usePassword {
                    Section {
                        VisionFormField("Username", text: $name, prompt: "Required", kind: .username)
                        VisionFormField("Password", text: $password, prompt: "None", kind: .password)
                    }
                    Button("Add User", action: addByPassword)
                } else {
                    Section {
                        if let code {
                            Text(verbatim: code).font(.system(size: 56, weight: .bold).monospacedDigit())
                        } else {
                            ProgressView()
                        }
                    } footer: {
                        Text("On a phone or computer signed in to Jellyfin as the user to add, open Settings, choose Quick Connect and enter this code.")
                    }
                    Button("Use Password") { stopWaiting(); usePassword = true }
                }
                if let failure { Text(failure).foregroundStyle(.secondary) }
            }
            .navigationTitle("Add User")
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { stopWaiting(); done(nil) } } }
        }
        .task { waitForCode() }
        .onDisappear(perform: stopWaiting)
    }

    private func waitForCode() {
        waiting = Task {
            do {
                let profile = try await RemediaProfiles.addByCode(showCode: { code = $0 }, wanted: { wanted })
                done(profile.id)
            } catch where isCancellationError(error) {
            } catch MediaProviderError.unauthorized {
                // The server has Quick Connect off: the name and password are asked at once.
                usePassword = true
            } catch {
                failure = String(localized: "That code is no longer good.")
            }
        }
    }

    private func stopWaiting() {
        wanted = false
        waiting?.cancel()
    }

    private func addByPassword() {
        let user = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !user.isEmpty else { return }
        Task {
            do {
                let profile = try await RemediaProfiles.add(named: user, password: password)
                password = ""
                done(profile.id)
            } catch {
                failure = String(localized: "That name and password were not accepted.")
            }
        }
    }
}

/// Seerr: the server's address, and Connect, which signs in with the Jellyfin sign-in this device
/// holds. A password is asked only where Seerr cannot be signed in to that way.
struct VisionSeerrSettings: View {
    @State private var address = RemediaSeerr.lastAddress ?? ""
    @State private var password = ""
    @State private var asksPassword = false
    @State private var isConnecting = false
    @State private var failure: (title: String, message: String)?
    @State private var confirmingSignOut = false
    @State private var revision = 0

    var body: some View {
        let _ = revision
        Form {
            Section {
                VisionFormField("Server", text: $address, prompt: "http://seerr.local:5055", kind: .url)
                if asksPassword {
                    VisionFormField("Jellyfin Password", text: $password, prompt: "None", kind: .password)
                }
            } footer: {
                Text("Your Seerr server's address. Titles you don't have can then be requested.")
            }
            Section {
                Button(action: connect) {
                    HStack { Text(isConnecting ? String(localized: "Connecting…") : String(localized: "Connect")); if isConnecting { ProgressView() } }
                }
                .disabled(isConnecting)
                if let account = RemediaSeerr.account {
                    LabeledContent("User", value: account.userName)
                    Button("Sign Out", role: .destructive) { confirmingSignOut = true }
                }
            }
        }
        .navigationTitle("Seerr")
        .alert(failure?.title ?? "", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(failure?.message ?? "")
        }
        .confirmationDialog("Sign Out of Seerr?", isPresented: $confirmingSignOut, titleVisibility: .visible) {
            Button("Sign Out", role: .destructive) {
                RemediaSeerr.signOut()
                address = ""
                revision += 1
            }
        } message: {
            Text("This device forgets the Seerr server. What you have requested stays in Seerr.")
        }
    }

    private func connect() {
        guard !address.trimmingCharacters(in: .whitespaces).isEmpty else {
            failure = (String(localized: "Couldn't Connect"), String(localized: "Enter your Seerr server's address."))
            return
        }
        isConnecting = true
        Task {
            defer { isConnecting = false }
            do {
                _ = try await RemediaSeerr.connect(typed: address, password: asksPassword ? password : nil)
                password = ""
                asksPassword = false
                revision += 1
            } catch RemediaSeerrError.needsPassword {
                asksPassword = true
                failure = (String(localized: "Jellyfin Password Needed"), Self.wording(for: RemediaSeerrError.needsPassword))
            } catch {
                failure = (String(localized: "Couldn't Connect"), Self.wording(for: error))
            }
        }
    }

    /// Why connecting did not work, in a sentence or two.
    static func wording(for error: Error) -> String {
        switch error as? RemediaSeerrError {
        case .unreachable: String(localized: "No server answered at that address. Check the address, and that this device can reach it.")
        case .untrustedCertificate: String(localized: "That server's certificate isn't one this device trusts.")
        case .notSeerr: String(localized: "That address didn't answer as a Seerr server. Check the address and its port. Seerr's is usually 5055.")
        case .notSetUp: String(localized: "This Seerr server isn't set up yet. Finish its setup in a browser, then connect here.")
        case .notJellyfin: String(localized: "This Seerr server isn't linked to a Jellyfin server, so your Jellyfin sign-in can't be used with it.")
        case .otherJellyfin: String(localized: "This Seerr server is linked to a different Jellyfin server than the one you are signed in to here.")
        case .signInOff: String(localized: "Jellyfin sign-in is switched off on this Seerr server. Its admin can switch it on in Seerr's settings, under Users.")
        case .jellyfinUnreachable: String(localized: "Your Jellyfin server didn't answer, and Seerr signs you in through it. Try again in a moment.")
        case .needsPassword: String(localized: "Seerr needs your Jellyfin password to sign you in. Enter it and choose Connect again. It is used once and not kept.")
        case .wrongPassword: String(localized: "Seerr didn't accept that password.")
        case .refused: String(localized: "Seerr turned the sign-in down. Its admin may need to add your account first.")
        case .signedOut: String(localized: "Your Jellyfin server no longer takes this device's sign-in. Sign in to it again, then connect here.")
        case .failed(let status): String(localized: "Seerr answered with an error (\(status)). Try again in a moment.")
        case nil: String(localized: "Something went wrong. Try again in a moment.")
        }
    }
}
