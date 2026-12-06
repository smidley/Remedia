// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import SwiftUI

/// The cover a film or a show with no poster wears, as the Apple TV's (`RemediaTypeCover`): its
/// title in large letters and its year under them, on a muted colour of its backdrop, or on a
/// neutral grey when there is no backdrop to take a colour from. It stands where a poster's failed
/// or missing artwork would leave an empty card, and is no artwork.
struct VisionTypeCover: View {
    let words: RemediaTypeCoverRules.Words
    @State private var ground: Color?

    /// The cover `item` wears should it have no poster.
    static func words(for item: MediaItem) -> RemediaTypeCoverRules.Words? { RemediaTypeCoverRules.words(for: item) }

    /// The ground of a cover whose backdrop averages to these: its hue, muted.
    static func ground(red: CGFloat, green: CGFloat, blue: CGFloat) -> UIColor {
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(red: red, green: green, blue: blue, alpha: 1).getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        let muted = RemediaTypeCoverRules.muted(hue: h, saturation: s, brightness: b)
        return UIColor(hue: muted.hue, saturation: muted.saturation, brightness: muted.brightness, alpha: 1)
    }

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            // The Apple TV's sizes on its 260-point tile: a 32-point title down to 24, a 24-point year.
            VStack(alignment: .leading, spacing: width * 0.03) {
                Text(words.title)
                    .font(.system(size: width * 0.123, weight: .bold))
                    .lineLimit(4)
                    .minimumScaleFactor(0.75)
                if let year = words.year {
                    Text(year).font(.system(size: width * 0.092, weight: .medium)).foregroundStyle(.white.opacity(0.7))
                }
            }
            .foregroundStyle(.white)
            .padding(.horizontal, width * 0.07)
            .frame(width: width, height: proxy.size.height, alignment: .leading)
        }
        .background(ground ?? Color(white: RemediaTypeCoverRules.neutralWhite))
        .animation(.easeOut(duration: 0.2), value: ground)
        .accessibilityHidden(true)   // the tile's own label says the title
        .task(id: words.backdrop) { await takeColour() }
    }

    /// The ground's colour, from a copy of the backdrop `sample` pixels wide. A server that sizes
    /// nothing would send the whole backdrop, too much for a colour: such a cover stays grey.
    private func takeColour() async {
        guard let backdrop = words.backdrop else { return }
        let small = ArtworkSizing.fitted(backdrop, maxPixel: RemediaTypeCoverRules.sample)
        guard small != backdrop, let picture = await VisionArtworkCache.shared.image(for: small), !Task.isCancelled,
              let image = picture.cgImage, let average = RemediaTypeCoverRules.average(of: image) else { return }
        ground = Color(uiColor: Self.ground(red: average.red, green: average.green, blue: average.blue))
    }
}

/// A poster's artwork, or the cover set in type for a film or a show whose poster the server never
/// named or could not send.
struct VisionPosterArtwork: View {
    let item: MediaItem
    let kind: BrowseStore.ArtworkKind
    let width: CGFloat
    let aspectRatio: CGFloat
    @EnvironmentObject private var browse: BrowseStore
    @Environment(\.displayScale) private var displayScale
    @State private var failed: URL?

    var body: some View {
        let url = VisionItemArtwork.url(browse, item: item, kind: kind, width: width, aspectRatio: aspectRatio, scale: displayScale)
        let cover = VisionTypeCover.words(for: item).flatMap { url == nil || failed == url ? $0 : nil }
        ZStack {
            VisionImage(url: url)
            if let cover { VisionTypeCover(words: cover) }
        }
        .task(id: url) {
            guard let url else { return }
            // One shared download with the image the tile draws (`VisionArtworkCache`).
            let image = await VisionArtworkCache.shared.image(for: url)
            if image == nil, !Task.isCancelled { failed = url }
        }
    }
}
