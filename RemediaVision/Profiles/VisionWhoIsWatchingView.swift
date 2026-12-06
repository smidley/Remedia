// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import SwiftUI

/// A saved user's face: the picture chosen here, else the user's picture on the server, else the
/// user's initial on two colours made from the name (the Apple TV's disc does the same).
struct VisionProfileFace: View {
    let profile: RemediaProfiles.Profile
    var size: CGFloat = 160

    var body: some View {
        Group {
            switch RemediaProfilePictures.face(of: profile) {
            case .chosen(let picture): VisionImage(url: picture.url)
            case .jellyfin(let url): VisionImage(url: url)
            case .initial(let letter): Self.initial(letter, name: profile.account.userName)
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
    }

    static func initial(_ letter: String, name: String) -> some View {
        let hue = RemediaProfileTint.initialHue(name: name)
        return LinearGradient(colors: [Color(hue: hue, saturation: 0.62, brightness: 0.92),
                                       Color(hue: (hue + 0.09).truncatingRemainder(dividingBy: 1), saturation: 0.7, brightness: 0.72)],
                              startPoint: .topLeading, endPoint: .bottomTrailing)
            .overlay { Text(letter).font(.system(size: 64, weight: .semibold)).foregroundStyle(.white) }
    }
}

/// Who's Watching: a face for each saved user, a lock on one with a PIN, and a pencil under each
/// that changes its picture.
struct VisionWhoIsWatchingView: View {
    @ObservedObject var gate: VisionProfileGate
    @State private var telling: (title: String, message: String)?
    @StateObject private var wash = VisionProfileWash()
    @FocusState private var focused: String?

    private var profiles: [RemediaProfiles.Profile] {
        _ = gate.roster
        return RemediaProfiles.all
    }

    var body: some View {
        VStack(spacing: 48) {
            Text("Who's Watching?").font(.extraLargeTitle)
            HStack(alignment: .top, spacing: 48) {
                ForEach(profiles, id: \.id) { profile in face(profile) }
            }
            if gate.screen == .asking(canClose: true) {
                Button("Close") { gate.close() }
            }
        }
        .padding(60)
        .backgroundPreferenceValue(VisionFaceCentres.self) { VisionProfileWashLight(wash: wash.shown, centres: $0) }
        // Focus going to a PIN sheet or a button leaves the colour as it is.
        .onChange(of: focused) { _, user in
            if let user, let profile = profiles.first(where: { $0.id == user }) { lightUp(profile) }
        }
        .sheet(item: $gate.over) { sheet($0) }
        // Back after the time away: nothing opened over the faces stays open.
        .onChange(of: gate.resets) { telling = nil }
        .alert(telling?.title ?? "", isPresented: Binding(get: { telling != nil }, set: { if !$0 { telling = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(telling?.message ?? "")
        }
    }

    @ViewBuilder
    private func sheet(_ open: VisionProfileGate.Over) -> some View {
        switch open {
        case .pin(let user):
            VisionPINSheet(userID: user, name: name(of: user)) { entered in
                gate.over = nil
                if entered { pick(user) }
            }
        case .pencilPIN(let user):
            VisionPINSheet(userID: user, name: name(of: user)) { entered in
                gate.over = entered ? .picture(user, sends: true) : nil
            }
        case .picture(let user, let sends):
            VisionProfilePictureView(userID: user, sends: sends)
        case .password(let user):
            VisionPasswordSheet(title: String(localized: "Sign In as \(name(of: user))"),
                                message: String(localized: "Enter the Jellyfin password of this user.")) { password in
                gate.over = nil
                guard let password else { return }
                Task { await signInAgain(user, password: password) }
            }
        }
    }

    private func face(_ profile: RemediaProfiles.Profile) -> some View {
        VStack(spacing: 16) {
            Button { select(profile.id) } label: {
                VisionProfileFace(profile: profile)
                    .overlay(alignment: .bottomTrailing) {
                        if RemediaProfilePIN.has(profile.id) {
                            Image(systemName: "lock.fill").padding(12).background(.regularMaterial, in: Circle())
                        }
                    }
                    .overlay {
                        if gate.screen == .entering(profile.id) { ProgressView() }
                    }
            }
            .buttonStyle(.plain)
            .buttonBorderShape(.circle)
            .hoverEffect()
            .focused($focused, equals: profile.id)
            .onHover { inside in
                if inside { lightUp(profile) } else { wash.left(profile.id) }
            }
            .anchorPreference(key: VisionFaceCentres.self, value: .center) { [profile.id: $0] }
            // The face's picture says nothing to VoiceOver: the button is named for whose it is.
            .accessibilityLabel(profile.account.userName)
            .disabled(gate.screen != .asking(canClose: true) && gate.screen != .asking(canClose: false))
            Text(profile.account.userName).font(.title3)
            if !RemediaProfilePictures.all.isEmpty {
                Button { changePicture(of: profile.id) } label: { Image(systemName: "pencil") }
                    .buttonBorderShape(.circle)
                    .accessibilityLabel("Change Picture")
            }
        }
        .frame(width: 200)
    }

    /// The wash takes the colour of `profile`'s face once it has been rested on.
    private func lightUp(_ profile: RemediaProfiles.Profile) {
        wash.rest(on: profile.id) {
            await VisionProfileWash.tint(of: RemediaProfilePictures.face(of: profile), name: profile.account.userName)
        }
    }

    private func name(of userID: String) -> String {
        RemediaProfiles.all.first { $0.id == userID }?.account.userName ?? ""
    }

    private func select(_ userID: String) {
        if gate.needsPIN(userID) { gate.over = .pin(userID) } else { pick(userID) }
    }

    private func pick(_ userID: String) {
        Task {
            switch await gate.picked(userID) {
            case .entered: break
            case .dead: gate.over = .password(userID)
            case .refused:
                telling = (String(localized: "\(name(of: userID)) Can't Watch Right Now"),
                           String(localized: "The server is not letting this user in at the moment."))
            }
        }
    }

    /// The selector, behind the profile's PIN where it has one. A picture chosen after the PIN was
    /// typed is also set on the Jellyfin server, and so is the one saved user's.
    private func changePicture(of userID: String) {
        gate.over = RemediaProfilePIN.has(userID) ? .pencilPIN(userID) : .picture(userID, sends: RemediaProfiles.all.count == 1)
    }

    private func signInAgain(_ userID: String, password: String) async {
        do {
            try await RemediaProfiles.signInAgain(userID, password: password)
            pick(userID)
        } catch {
            telling = (String(localized: "Couldn't Sign In"), String(localized: "That password was not accepted."))
        }
    }
}

/// Four digits for a profile's PIN. Forgot PIN takes the user's Jellyfin password, opens the
/// profile and takes the PIN off.
struct VisionPINSheet: View {
    let userID: String
    let name: String
    let done: (Bool) -> Void
    @State private var pin = ""
    @State private var message: String?
    @State private var forgot = false

    var body: some View {
        VStack(spacing: 28) {
            Text("Enter the PIN for \(name)").font(.title)
            SecureField("PIN", text: $pin)
                .keyboardType(.numberPad)
                .multilineTextAlignment(.center)
                .font(.largeTitle)
                .frame(width: 280)
                .onChange(of: pin) { _, typed in typedChanged(typed) }
            if let message { Text(message).foregroundStyle(.secondary) }
            HStack(spacing: 20) {
                Button("Forgot PIN") { forgot = true }
                Button("Cancel", role: .cancel) { done(false) }
            }
        }
        .padding(48)
        .sheet(isPresented: $forgot) {
            VisionPasswordSheet(title: String(localized: "Forgot PIN"),
                                message: String(localized: "Enter \(name)'s Jellyfin password. The PIN is taken off.")) { password in
                forgot = false
                guard let password else { return }
                Task { await takeOff(with: password) }
            }
        }
    }

    private func typedChanged(_ typed: String) {
        let digits = VisionPINModel.digits(typed)
        if digits != typed { pin = digits; return }
        guard digits.count == 4 else { return }
        let judged = VisionPINModel(userID: userID).judge(digits)
        pin = ""
        if judged == .accepted { done(true) } else { message = VisionPINModel.message(judged) }
    }

    private func takeOff(with password: String) async {
        do {
            try await RemediaProfiles.signInAgain(userID, password: password)
            RemediaProfilePIN.set(nil, for: userID)
            done(true)
        } catch {
            RemediaProfilePIN.missed(for: userID)
            message = String(localized: "That password was not accepted.")
        }
    }
}

/// One password, sent once and kept nowhere. nil: cancelled.
struct VisionPasswordSheet: View {
    let title: String
    let message: String
    let done: (String?) -> Void
    @State private var password = ""

    var body: some View {
        VStack(spacing: 28) {
            Text(title).font(.title)
            Text(message).foregroundStyle(.secondary)
            SecureField("Password", text: $password)
                .textContentType(.password)
                .frame(width: 420)
                .onSubmit { done(password) }
            HStack(spacing: 20) {
                Button("Cancel", role: .cancel) { done(nil) }
                Button("Sign In") { done(password) }.buttonStyle(.borderedProminent)
            }
        }
        .padding(48)
    }
}
