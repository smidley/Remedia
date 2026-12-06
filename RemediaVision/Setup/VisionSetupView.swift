// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import Combine
import SwiftUI

/// The sign-in iCloud holds for a device new to Remedia, offered on the first screen. The look
/// changes nothing (`RemediaCloud.signInOnOffer`); taking it signs in, puts the sign-in on the
/// sync's books as one taken from iCloud and switches iCloud Sync on, as the Apple TV's card does.
@MainActor
final class VisionCloudOffer: ObservableObject {
    @Published private(set) var signIn: RemediaCloud.SignIn?
    @Published private(set) var line: String?
    @Published private(set) var asking = false

    func look() async {
        guard signIn == nil, JellyfinSession.account == nil, let found = await RemediaCloud.signInOnOffer() else { return }
        signIn = found
        line = String(localized: "Signing in from iCloud turns on iCloud Sync for this Vision Pro.")
    }

    func take() async {
        guard let signIn, !asking else { return }
        asking = true
        line = String(localized: "Signing In…")
        let outcome = await JellyfinSession.adopt(account: signIn.account, token: signIn.token) { request in
            var request = request
            request.timeoutInterval = 10
            return try await URLSession.shared.data(for: request)
        }
        asking = false
        let taking = "iCloud sign-in to offer: "
        switch outcome {
        case .adopted:
            RemediaSyncReport.note(taking + "taken")
            RemediaCloud.sync.remediaTook(signIn.entry)
            if !RemediaCloud.sync.isEnabled { RemediaCloud.sync.setEnabled(true) }
            self.signIn = nil
            line = nil
        case .refused:
            RemediaSyncReport.note(taking + "the server would not take it")
            self.signIn = nil
            line = String(localized: "That sign-in no longer works. Sign in to your Jellyfin server.")
        case .unavailable:
            RemediaSyncReport.note(taking + "the server did not answer")
            line = String(localized: "Couldn't reach the server.")
        }
    }
}

/// The first screen, with no Jellyfin server signed in: the sign-in iCloud holds when there is
/// one, the Jellyfin card, and the QR Code card that sets this device up from a phone.
struct VisionSetupView: View {
    @StateObject private var offer = VisionCloudOffer()
    @State private var connecting = false
    @State private var pairing = false

    var body: some View {
        VStack(spacing: 40) {
            VStack(spacing: 12) {
                Text("Welcome to Remedia").font(.extraLargeTitle)
                Text(offer.signIn.map { String(localized: "Your sign-in to \($0.account.serverName) is in iCloud.") }
                     ?? String(localized: "Watch your Jellyfin libraries on Apple Vision Pro."))
                    .foregroundStyle(.secondary)
            }
            HStack(spacing: 32) {
                if let signIn = offer.signIn {
                    card("iCloud", detail: String(localized: "Sign In as \(signIn.account.userName)"), icon: "icloud") {
                        Task { await offer.take() }
                    }
                    .disabled(offer.asking)
                }
                card("Jellyfin", detail: String(localized: "Sign In"), icon: "server.rack") { connecting = true }
                if RemediaPairingSession.isOffered() {
                    card(String(localized: "QR Code"), detail: String(localized: "Set Up with Your Phone"), icon: "qrcode") { pairing = true }
                }
            }
            if let line = offer.line { Text(line).foregroundStyle(.secondary) }
        }
        .padding(60)
        .task { await offer.look() }
        .sheet(isPresented: $connecting) {
            NavigationStack { VisionConnectView { connecting = false } }
                .frame(minWidth: 700, minHeight: 600)
        }
        .sheet(isPresented: $pairing) {
            NavigationStack {
                VisionPairingView { pairing = false }
                    .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { pairing = false } } }
            }
            .frame(minWidth: 800, minHeight: 760)
        }
    }

    private func card(_ title: String, detail: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 16) {
                Image(systemName: icon).font(.system(size: 56))
                Text(verbatim: title).font(.title)
                Text(verbatim: detail).foregroundStyle(.secondary)
            }
            .frame(width: 280, height: 240)
        }
        .buttonStyle(.plain)
        .glassBackgroundEffect(in: .rect(cornerRadius: 32))
        .hoverEffect()
    }
}
