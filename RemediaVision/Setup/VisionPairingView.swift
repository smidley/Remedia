// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import CoreImage
import SwiftUI

/// Setting up from a phone: a QR code and a four-digit number. Whoever scans it fills in the
/// server on the phone, and what arrives is asked about here before any server is asked anything.
/// Connect signs in with the app's own sign-in. The flow is the shared `RemediaPairingSession`.
struct VisionPairingView: View {
    var done: () -> Void
    @State private var session = RemediaPairingSession()
    @State private var state: RemediaPairingSession.State = .idle
    @State private var missed: [RemediaPairing.Part] = []

    var body: some View {
        VStack(spacing: 32) {
            switch state {
            case .question(let setup): question(setup)
            case .connecting, .connected: ProgressView("Connecting…")
            default: code
            }
        }
        .padding(48)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .navigationTitle("Set Up with Your Phone")
        .onAppear {
            session.onChange = { new in
                state = new
                if new == .connected { connected() }
                if new == .declined { done() }
            }
            session.appear()
            state = session.state
        }
        .onDisappear {
            session.onChange = nil
            if session.state != .connected { session.leave() }
        }
        .alert(Self.missedTitle(missed), isPresented: Binding(get: { !missed.isEmpty }, set: { if !$0 { missed = [] } })) {
            Button("OK", role: .cancel) { done() }
        } message: {
            Text("This Vision Pro is signed in to Jellyfin. Add the rest in Settings.")
        }
    }

    @ViewBuilder private var code: some View {
        let shown: RemediaPairingSession.Shown? = if case .code(let shown) = state { shown } else { nil }
        if let shown, let image = Self.qr(of: shown.link) {
            Image(decorative: image, scale: 1)
                .interpolation(.none)
                .resizable()
                .frame(width: 360, height: 360)
                .padding(20)
                .background(.white, in: .rect(cornerRadius: 24))
                .accessibilityLabel("QR code. Point a phone's camera at it to set up this Vision Pro.")
            Text(verbatim: shown.number).font(.system(size: 64, weight: .bold).monospacedDigit())
            Text("Good until \(shown.deadline.formatted(.dateTime.weekday(.wide).hour().minute()))")
                .foregroundStyle(.secondary)
        } else if state == .opening || state == .idle {
            ProgressView()
        }
        VStack(spacing: 8) {
            Text("Point your phone's camera at the code.")
            Text("Fill in your server, or send the page to whoever runs it.")
            Text("This Vision Pro does the rest.")
        }
        .foregroundStyle(.secondary)
        if let words { Text(words) }
        HStack(spacing: 20) { buttons }
    }

    private var words: String? {
        switch state {
        case .unavailable: String(localized: "Setting up with a phone isn't available right now.")
        case .code(let shown):
            shown.note.map(Self.words) ?? (shown.looking ? String(localized: "Waiting for your phone…")
                : String(localized: "Stopped looking. Choose Look Again once the page has been sent."))
        case .gone(_, let note): note.map(Self.words) ?? String(localized: "This code is no longer good.")
        default: nil
        }
    }

    @ViewBuilder private var buttons: some View {
        switch state {
        case .unavailable:
            Button("Try Again") { session.openAgain() }
        case .code(let shown):
            Button("Show a New Code") { session.newCode() }
            if shown.retry { Button("Try Again") { session.connectAgain() } }
            if !shown.looking { Button("Look Again") { session.lookAgain() } }
        case .gone(let retry, _):
            Button("Show a New Code") { session.newCode() }
            if retry { Button("Try Again") { session.connectAgain() } }
        default:
            EmptyView()
        }
    }

    private func question(_ setup: RemediaPairing.Setup) -> some View {
        VStack(spacing: 24) {
            Text("Connect This Vision Pro?").font(.largeTitle.bold())
            Text("Connect only if you were expecting this.").foregroundStyle(.secondary)
            Grid(alignment: .leading, horizontalSpacing: 24, verticalSpacing: 12) {
                row(String(localized: "Server"), setup.serverLine)
                row(String(localized: "User"), setup.username)
                if let seerr = setup.seerrLine { row("Seerr", seerr) }
                if let liveTV = setup.liveTV {
                    row(String(localized: "Live TV"), liveTV.username.isEmpty ? liveTV.serverLine
                        : String(localized: "\(liveTV.serverLine) as \(liveTV.username)"))
                }
            }
            HStack(spacing: 20) {
                Button("Don't Connect") { session.decline() }
                Button("Connect") { session.connect() }.buttonStyle(.borderedProminent)
            }
        }
    }

    private func row(_ name: String, _ value: String) -> some View {
        GridRow {
            Text(name).foregroundStyle(.secondary)
            Text(verbatim: value)
        }
    }

    /// What was not added is said once, and the screen goes after it.
    private func connected() {
        let missed = session.takeMissed()
        if missed.isEmpty { done() } else { self.missed = missed }
    }

    private static func missedTitle(_ missed: [RemediaPairing.Part]) -> String {
        switch (missed.contains(.seerr), missed.contains(.liveTV)) {
        case (true, true): String(localized: "Seerr and Live TV Weren't Added")
        case (true, false): String(localized: "Seerr Wasn't Connected")
        default: String(localized: "Live TV Wasn't Added")
        }
    }

    private static func words(_ note: RemediaPairingSession.Note) -> String {
        switch note {
        case .unreadable: String(localized: "What was sent couldn't be used. Show a new code and send it again.")
        case .failed(let words): words
        }
    }

    /// A QR code of `text`, one module a pixel; drawn sharp by `.interpolation(.none)`.
    static func qr(of text: String) -> CGImage? {
        guard let filter = CIFilter(name: "CIQRCodeGenerator") else { return nil }
        filter.setValue(Data(text.utf8), forKey: "inputMessage")
        filter.setValue("M", forKey: "inputCorrectionLevel")
        guard let code = filter.outputImage, code.extent.width > 0 else { return nil }
        return CIContext().createCGImage(code, from: code.extent)
    }
}
