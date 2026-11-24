// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2026 Bain Gurley

import SwiftUI

/// The servers. Shown as the Settings Account tab and, with `showsDone`,
/// as the sheet the toolbar avatar opens. Parity source: RemediaiOS/Settings/IOSAccountView.swift.
struct MacAccountView: View {
    var showsDone = false
    @Environment(\.dismiss) private var dismiss
    @State private var signInServer: OtherServerKind?
    /// Bumped when a server sheet closes, so the rows re-read their stored accounts.
    @State private var serverRevision = 0

    var body: some View {
        Form {
            serversSection
        }
        .formStyle(.grouped)
        .sheet(item: $signInServer, onDismiss: { serverRevision += 1 }) { MacServerSignInSheet(server: $0) }
        .onAppear { serverRevision += 1 }
        .toolbar {
            if showsDone { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .frame(minWidth: 460, minHeight: 360)
    }

    private var serversSection: some View {
        Section("Servers") {
            let _ = serverRevision
            ForEach(OtherServerKind.all, id: \.kind) { server in
                LabeledContent("\(server.kind.displayName) Server") {
                    Button(server.account()?.name ?? String(localized: "Sign In…")) { signInServer = server }
                }
            }
        }
    }
}

extension OtherServerKind: Identifiable {
    var id: String { kind.displayName }
}
