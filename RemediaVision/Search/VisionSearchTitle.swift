// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import SwiftUI

/// A Search result's title with the letters the query matches a step heavier, in the title's own
/// size (`RemediaSearchEmphasis` says which). Only an episode's card draws its title in Search:
/// a poster's caption names the film or show the poster already shows, as the Apple TV's draws none.
enum VisionSearchTitle {
    static let font = Font.headline
    static let heavier = Font.headline.weight(.heavy)

    static func text(_ title: String, matching query: String) -> AttributedString {
        var text = AttributedString(title)
        text.font = font
        for range in RemediaSearchEmphasis.ranges(in: title, query: query) {
            guard let letters = Range(range, in: title), let stretch = Range(letters, in: text) else { continue }
            text[stretch].font = heavier
        }
        return text
    }

    /// The stretches of `text` drawn heavier (tests).
    static func emphasized(in text: AttributedString) -> [String] {
        text.runs.filter { $0.font == heavier }.map { String(text[$0.range].characters) }
    }
}

/// An episode (or a season) found by Search: its still, its own name with the matched letters
/// heavier, and under it where it stands: "S1, E2 · Show", or a season's show.
struct VisionSearchEpisodeCard: View {
    static let aspectRatio: CGFloat = 16 / 9

    let item: MediaItem
    let width: CGFloat
    let query: String

    private var line: String? {
        item.kind == .season ? item.seriesTitle : item.subtitle
    }

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            VisionItemArtwork(item: item, kind: item.kind == .season ? .backdrop : .thumb,
                              width: width, aspectRatio: Self.aspectRatio)
            LinearGradient(colors: [.clear, .black.opacity(0.7)], startPoint: .center, endPoint: .bottom)
            VStack(alignment: .leading, spacing: 6) {
                Text(VisionSearchTitle.text(item.displayTitle, matching: query)).lineLimit(1)
                if let line {
                    Text(verbatim: line).font(.caption.weight(.medium)).foregroundStyle(.white.opacity(0.85)).lineLimit(1)
                }
            }
            .foregroundStyle(.white)
            .padding(14)
            // Clear of the progress bar along the foot.
            .padding(.bottom, item.progressBarFraction == nil ? 0 : 12)
        }
        .frame(width: width, height: width / Self.aspectRatio)
        .visionWatchState(item)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([item.displayTitle, line].compactMap { $0 }.joined(separator: ", "))
        .accessibilityValue(item.watchStateDescription)
    }
}
