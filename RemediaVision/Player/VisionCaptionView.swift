// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2025-2026 Bain Gurley

import SwiftUI
import UIKit

/// Captions over the picture, copied from the Mac's overlay. There is no libass for visionOS, so an
/// ASS track's events arrive as plain text with their `\an` and `\pos` as a placement, and are laid
/// out like any positioned cue. The controls sit outside the picture (an ornament below the window,
/// or under the cinema's screen), so captions never move out of their way.
struct VisionCaptionView: View {
    @ObservedObject var player: AetherPlayer
    @State private var style = CaptionAppearance.current()
    /// The global Height setting.
    @AppStorage(CaptionHeight.key) private var heightUnits = 0

    var body: some View {
        GeometryReader { proxy in
            // A track the content filter reads unseen is never drawn.
            let engineCues = player.unseenSubtitleTrackId == nil ? player.subtitleCues : []
            let cues = VisionCaptions.showing(engineCues, at: player.sourceTime, delay: player.subtitleDelay)
                + player.nativeSubtitleCues
            let picture = VisionCaptions.pictureRect(in: proxy.size, videoSize: player.videoSize)
            let pointSize = VisionCaptions.pointSize(pictureHeight: picture.height, reported: style.fontScale,
                                                     font: style.font(ofSize: 100) as UIFont)
            let band = bandRect(container: proxy.size, picture: picture)
            ZStack {
                ForEach(cues) { cue in
                    if case .image(let image, let position) = cue.body {
                        let frame = CGRect(x: picture.minX + picture.width * position.minX,
                                           y: picture.minY + picture.height * position.minY,
                                           width: picture.width * position.width,
                                           height: picture.height * position.height)
                        Image(uiImage: image).resizable()
                            .frame(width: frame.width, height: frame.height)
                            .position(x: frame.midX, y: frame.midY)
                    }
                }
                ForEach(cues) { cue in
                    if VisionCaptions.plainText(of: cue.body) != nil, let placement = cue.placement {
                        PositionedCaption(placement: placement, picture: picture) {
                            caption(cue.body, pointSize: pointSize, alignment: VisionCaptions.lineAlignment(for: placement))
                        }
                        .frame(width: proxy.size.width, height: proxy.size.height)
                    }
                }
                VStack(spacing: 6) {
                    ForEach(cues) { cue in
                        if VisionCaptions.plainText(of: cue.body) != nil, cue.placement == nil {
                            caption(cue.body, pointSize: pointSize)
                        }
                    }
                }
                .frame(width: band.width, height: band.height, alignment: .bottom)
                .position(x: band.midX, y: band.midY)
            }
        }
        .allowsHitTesting(false)
        .onReceive(NotificationCenter.default.publisher(for: CaptionAppearance.changedNotification)) { _ in
            style = CaptionAppearance.current()
        }
    }

    /// The Height setting moves the band against the picture.
    private func bandRect(container: CGSize, picture: CGRect) -> CGRect {
        let side = picture.width * VisionCaptions.sideSafeFraction
        let resting = picture.maxY - picture.height * VisionCaptions.unpositionedBottomFraction
        let maxY = CaptionHeight.bandBottom(resting: resting, units: heightUnits, containerHeight: container.height, cap: nil)
        return CGRect(x: picture.minX + side, y: 0, width: max(0, picture.width - side * 2), height: max(0, maxY))
    }

    private func caption(_ body: AetherPlayer.SubtitleCue.Body, pointSize: CGFloat,
                         alignment: TextAlignment = .center) -> some View {
        text(body, pointSize: pointSize)
            .multilineTextAlignment(alignment)
            .padding(.horizontal, pointSize * 0.30)
            .padding(.vertical, pointSize * 0.075)
            .background(style.edge == .uniform ? Color.clear : Color(cgColor: style.boxColor).opacity(style.boxOpacity),
                        in: RoundedRectangle(cornerRadius: pointSize * 0.25))
            .modifier(CaptionEdge(style: style.edge, pointSize: pointSize))
    }

    private func text(_ body: AetherPlayer.SubtitleCue.Body, pointSize: CGFloat) -> Text {
        let userColor = Color(cgColor: style.foreground).opacity(style.foregroundOpacity)
        switch body {
        case .text(let string):
            return Text(string).font(Font(style.font(ofSize: pointSize))).foregroundColor(userColor)
        case .styledText(let runs):
            return runs.reduce(Text("")) { result, run in
                let color = style.allowsContentColor ? run.color : nil
                var base = AttributedString(run.text)
                if style.allowsContentBackground, let background = run.backgroundColor { base.backgroundColor = Color(uiColor: background) }
                var piece = Text(base)
                    .font(Font(font(for: run, baseSize: pointSize)))
                    .foregroundColor(color.map { Color(uiColor: $0).opacity(style.foregroundOpacity) } ?? userColor)
                if style.allowsContentFont {
                    if run.isUnderlined { piece = piece.underline() }
                    if run.isStruckThrough { piece = piece.strikethrough() }
                }
                return Text("\(result)\(piece)")
            }
        case .image:
            return Text("")
        }
    }

    private func font(for run: AetherPlayer.SubtitleCue.StyledRun, baseSize: CGFloat) -> UIFont {
        var size = baseSize
        if style.allowsContentFontSize, let contentSize = run.fontSize, contentSize > 0 {
            size *= min(max(CGFloat(contentSize) / 16, 0.5), 2)
        }
        var font: UIFont = style.allowsContentFont ? run.fontName.flatMap { UIFont(name: $0, size: size) }
            ?? (style.font(ofSize: size) as UIFont) : (style.font(ofSize: size) as UIFont)
        guard style.allowsContentFont else { return font }
        var traits: UIFontDescriptor.SymbolicTraits = []
        if run.isBold { traits.insert(.traitBold) }
        if run.isItalic { traits.insert(.traitItalic) }
        if !traits.isEmpty,
           let descriptor = font.fontDescriptor.withSymbolicTraits(font.fontDescriptor.symbolicTraits.union(traits)) {
            font = UIFont(descriptor: descriptor, size: size)
        }
        return font
    }
}

/// The caption rules, apart from the view so they can be checked.
nonisolated enum VisionCaptions {
    static let sideSafeFraction: CGFloat = 0.05
    static let unpositionedBottomFraction: CGFloat = 0.06
    static let minimumPointSize: CGFloat = 8
    /// AVPlayerViewController's caption line pitch over the video height, per reported relative
    /// size, as on the Mac. Not linear in the reported value: never reduce it to a multiplier.
    static let pitchLadder: [(reported: CGFloat, pitchFraction: CGFloat)] = [
        (0.60, 0.04475), (1.00, 0.07215), (1.50, 0.11231), (2.00, 0.13945)
    ]

    /// The engine's lines on screen at `time`, each `delay` seconds later than its own time, as the
    /// Apple TV's Delay stepper moves them. AVPlayer's own lines (a native HLS stream) arrive as they
    /// show and are not moved.
    static func showing(_ cues: [AetherPlayer.SubtitleCue], at time: Double, delay: Double) -> [AetherPlayer.SubtitleCue] {
        let shifted = time - delay
        return cues.filter { $0.startTime <= shifted && $0.endTime >= shifted }
    }

    /// A cue's text with its styling dropped, nil when it has none to show.
    static func plainText(of body: AetherPlayer.SubtitleCue.Body) -> String? {
        let text = switch body {
        case .text(let string): string
        case .styledText(let runs): runs.map(\.text).joined()
        case .image: ""
        }
        return text.isEmpty ? nil : text
    }

    static func pointSize(pictureHeight: CGFloat, reported: CGFloat, font: UIFont) -> CGFloat {
        let leading = font.lineHeight / max(font.pointSize, 1)
        return max(minimumPointSize, pictureHeight * pitchFraction(forReported: reported) / max(leading, 0.5))
    }

    /// Linear between measured rungs, clamped at the ends.
    static func pitchFraction(forReported reported: CGFloat) -> CGFloat {
        guard let first = pitchLadder.first, let last = pitchLadder.last else { return 0 }
        if reported <= first.reported { return first.pitchFraction }
        for (lo, hi) in zip(pitchLadder, pitchLadder.dropFirst()) where reported <= hi.reported {
            return lo.pitchFraction + (reported - lo.reported) / (hi.reported - lo.reported) * (hi.pitchFraction - lo.pitchFraction)
        }
        return last.pitchFraction
    }

    /// The aspect-fit picture inside the view; the whole view while the size is unknown.
    static func pictureRect(in container: CGSize, videoSize: CGSize) -> CGRect {
        guard videoSize.width > 0, videoSize.height > 0, container.width > 0, container.height > 0 else {
            return CGRect(origin: .zero, size: container)
        }
        let scale = min(container.width / videoSize.width, container.height / videoSize.height)
        let size = CGSize(width: videoSize.width * scale, height: videoSize.height * scale)
        return CGRect(x: (container.width - size.width) / 2, y: (container.height - size.height) / 2,
                      width: size.width, height: size.height)
    }

    /// Which column a positioned cue anchors to: 0 leading, 1 centre, 2 trailing. An explicit
    /// numpad alignment wins; otherwise `position.x` names the start edge.
    static func column(for placement: AetherPlayer.SubtitleCue.TextPlacement) -> Int {
        if let alignment = placement.alignment { return (min(max(alignment, 1), 9) - 1) % 3 }
        guard let x = placement.position?.x else { return 1 }
        return x <= 0.4 ? 0 : (x >= 0.6 ? 2 : 1)
    }

    static func lineAlignment(for placement: AetherPlayer.SubtitleCue.TextPlacement) -> TextAlignment {
        switch column(for: placement) {
        case 0: .leading
        case 2: .trailing
        default: .center
        }
    }

    private static func safeEdges(of picture: CGRect) -> (min: CGFloat, max: CGFloat) {
        (picture.minX + picture.width * sideSafeFraction, picture.maxX - picture.width * sideSafeFraction)
    }

    private static func anchor(for placement: AetherPlayer.SubtitleCue.TextPlacement, in picture: CGRect) -> CGFloat {
        let safe = safeEdges(of: picture)
        let requested: CGFloat = if let x = placement.position?.x {
            picture.minX + min(max(x, 0), 1) * picture.width
        } else {
            switch column(for: placement) {
            case 0: picture.minX + picture.width * 0.10
            case 2: picture.minX + picture.width * 0.90
            default: picture.midX
            }
        }
        return min(max(requested, safe.min), max(safe.min, safe.max))
    }

    /// How wide a positioned cue may wrap: a side-anchored cue into the room between its anchor and
    /// the far safe edge, so a longer line cannot drag the box off its anchor.
    static func widthLimit(for placement: AetherPlayer.SubtitleCue.TextPlacement, in picture: CGRect) -> CGFloat {
        let safe = safeEdges(of: picture)
        let anchor = anchor(for: placement, in: picture)
        switch column(for: placement) {
        case 0: return max(0, safe.max - anchor)
        case 2: return max(0, anchor - safe.min)
        default: return max(0, safe.max - safe.min)
        }
    }

    /// Where a positioned cue of `fitted` size goes in the picture: fine x positions belong to the
    /// box edge the alignment selects, fine y positions name the box's top edge, and coarse ones
    /// resolve to the 10/50/90% bands. The tvOS and Mac overlays' rules.
    static func frame(for placement: AetherPlayer.SubtitleCue.TextPlacement, fitted: CGSize, in picture: CGRect) -> CGRect {
        let safe = safeEdges(of: picture)
        let anchor = anchor(for: placement, in: picture)
        let width = min(fitted.width, widthLimit(for: placement, in: picture))
        let height = fitted.height
        let requestedX: CGFloat = switch column(for: placement) {
        case 0: anchor
        case 2: anchor - width
        default: anchor - width / 2
        }
        let x = min(max(requestedX, safe.min), max(safe.min, safe.max - width))
        let row = (min(max(placement.alignment ?? 2, 1), 9) - 1) / 3
        let requestedY: CGFloat = if let y = placement.position?.y {
            picture.minY + min(max(y, 0), 1) * picture.height
        } else if row == 2 {
            picture.minY + picture.height * 0.10
        } else if row == 1 {
            picture.midY - height / 2
        } else {
            picture.minY + picture.height * 0.90 - height
        }
        let y = min(max(requestedY, picture.minY), max(picture.minY, picture.maxY - height))
        return CGRect(x: x.rounded(), y: y.rounded(), width: width, height: height)
    }
}

/// Places one positioned cue by `VisionCaptions.frame`.
private struct PositionedCaption: Layout {
    let placement: AetherPlayer.SubtitleCue.TextPlacement
    let picture: CGRect

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let subview = subviews.first, picture.width > 0, picture.height > 0 else { return }
        let limit = VisionCaptions.widthLimit(for: placement, in: picture)
        let fitted = subview.sizeThatFits(ProposedViewSize(width: limit, height: picture.height))
        let frame = VisionCaptions.frame(for: placement, fitted: fitted, in: picture)
        subview.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY), anchor: .topLeading,
                      proposal: ProposedViewSize(width: frame.width, height: frame.height))
    }
}

/// The caption edge setting, as on the Mac.
private struct CaptionEdge: ViewModifier {
    let style: CaptionStyle.Edge
    let pointSize: CGFloat

    @ViewBuilder
    func body(content: Content) -> some View {
        let depth = max(1, pointSize * 0.04)
        switch style {
        case .none:
            content
        case .dropShadow:
            content.shadow(color: .black.opacity(0.85), radius: 3, y: 1)
        case .raised:
            content.shadow(color: .black.opacity(0.9), radius: 0, x: depth, y: depth)
        case .depressed:
            content.shadow(color: .black.opacity(0.9), radius: 0, x: -depth, y: -depth)
        case .uniform:
            content
                .shadow(color: .black, radius: 0, x: depth, y: 0)
                .shadow(color: .black, radius: 0, x: -depth, y: 0)
                .shadow(color: .black, radius: 0, x: 0, y: depth)
                .shadow(color: .black, radius: 0, x: 0, y: -depth)
        }
    }
}
