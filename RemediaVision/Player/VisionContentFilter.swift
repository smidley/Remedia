// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import SwiftUI

/// What the content filter reads of a title's subtitle tracks, as on the Apple TV: the notice the
/// controls show while it has no language to work from, and the track it reads without showing it
/// (subtitles off, no other language source). `tracks` is empty on a conversion, which gives the
/// filter no cues of its own.
nonisolated struct VisionFilterReading: Equatable {
    var notice: String?
    var silent: Int?

    static func of(enabled: Bool, paused: Bool, readsText: Bool, hasLanguageSource: Bool,
                   tracks: [MediaTrack], shown: Int?) -> Self {
        let notice = enabled ? ContentFilterSources.languageNotice(
            hasLanguageSource: hasLanguageSource, shown: tracks.first { $0.id == shown }, tracks: tracks) : nil
        let silent = !enabled || paused || !readsText ? nil : ContentFilterSources.silentTrack(
            in: tracks, shownTrackId: shown, hasLanguageSource: hasLanguageSource)?.id
        return Self(notice: notice, silent: silent)
    }
}

/// The controls' content filter button, the Apple TV's rail button: there only while filtering is on
/// in Settings (and never for a profile with limits), its menu pauses filtering for this title only.
/// The glyph is filled while the filter acts and outlined while paused or with nothing to act on.
struct VisionContentFilterButton: View {
    @ObservedObject var session: VisionPlayback
    @ObservedObject var filter: ContentFilterManager
    @ObservedObject var chrome: VisionChromeTimer

    var body: some View {
        if session.offersFilterPause {
            Menu {
                Section("Content Filter") {
                    // Each is a choice, as the Apple TV's rows: picking one sets it, also when it is already set.
                    Toggle(isOn: Binding(get: { !filter.isPaused }, set: { _ in session.setFilterPaused(false) })) {
                        Text("Filtering On")
                        // The menu's second line: what the filter cannot read.
                        if let notice = session.contentFilterNotice { Text(verbatim: notice) }
                    }
                    Toggle("Pause for This Title", isOn: Binding(get: { filter.isPaused },
                                                                 set: { _ in session.setFilterPaused(true) }))
                }
            } label: {
                Image(systemName: session.filterActs ? "hand.raised.fill" : "hand.raised")
            }
            .accessibilityLabel(String(localized: "Content Filter"))
            .onChange(of: filter.isPaused) { _, _ in chrome.poke(playing: session.player.state == .playing) }
        }
    }
}
