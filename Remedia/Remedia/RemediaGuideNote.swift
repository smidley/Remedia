// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaGuideNote.swift
//  Remedia
//
//  What the Guide says of a guide link that failed: a small note at the foot of the header's column
//  of words, under the programme's description.
//
//  The Guide said it in a banner across its top, over the channel's name and the programme's
//  title, and over the top of the picture of a channel playing in the corner. It said it
//  of a source that simply has no guide link too, for as long as that source was there. Such a
//  source gets no note: it is no longer listed as a guide that failed (one marked line of
//  `LiveTVDataStore.loadEPG`), the banner is not drawn (`replacesBanner`, one marked condition in
//  `GuideLayoutView`), and a link that does fail is said here (one marked line in `GuideInfoBar`).
//
//  The note is as fresh as the store's list of guides that failed, which was written only at a
//  full load of the guide, hours apart. A source whose rows have a guide again is taken off it
//  (`RemediaGuideUpdate.cameBack`, one marked line of `LiveTVDataStore.mergeEPG`), so the note
//  clears by itself as soon as its guide link works again.
//
//  Nothing is animated, and no word is new: the note's words are the banner's own, which the String
//  Catalog has in every language.
//

import SwiftUI

struct RemediaGuideNote: View {
    /// The banner across the top of the Guide is not drawn: this note says what it said.
    static let replacesBanner = true

    /// The store itself, so the note follows it whoever draws the header, and whenever.
    @ObservedObject private var store = LiveTVDataStore.shared
    /// The one source this Guide lists. Nil on the Guide of every source.
    @Environment(\.remediaGuideSource) private var source

    var body: some View {
        // A Guide speaks for the source it lists: another source's guide link is not said on it.
        if let said = Self.said(of: store.epgIssues.filter { source == nil || $0.sourceId == source }) {
            // With these 8 pt under it the note is 60 pt of the header's 299, which leaves a
            // description of three lines its three lines (about 5 pt to spare, by the header's own type).
            Box(said: said).padding(.bottom, 8)
        }
    }

    // MARK: - What it says

    struct Said: Equatable {
        let lead: String
        let why: String
    }

    /// One source: its name and the reason. Two or more: how many and their names, with the reason
    /// when they share one.
    static func said(of issues: [LiveTVDataStore.EPGFetchIssue]) -> Said? {
        guard let first = issues.first else { return nil }
        guard issues.count > 1 else {
            return Said(lead: String(localized: "Guide data unavailable"),
                        why: String(localized: "\(first.sourceName): \(first.reason)"))
        }
        // ponytail: one line for every source, since the header has room for one under a description
        // of three lines. Sources that failed for one reason are named with it. With several reasons
        // the note names the sources and leaves the reasons to the log ("Guide failed for source ...").
        // The banner had a line for each.
        let names = ListFormatter.localizedString(
            byJoining: issues.map(\.sourceName).sorted { $0.localizedStandardCompare($1) == .orderedAscending })
        let oneReason = issues.allSatisfy { $0.reason == first.reason }
        return Said(lead: String(localized: "Guide data unavailable (\(issues.count) sources)"),
                    why: oneReason ? String(localized: "\(names): \(first.reason)") : names)
    }

    // MARK: - How it is drawn

    /// The note in UIKit, so that a test can find it and read it. As large as its words, and no
    /// wider than the description over it.
    private struct Box: UIViewRepresentable {
        let said: Said

        func makeUIView(context: Context) -> Lines { Lines() }
        func updateUIView(_ lines: Lines, context: Context) { lines.say(said) }
        func sizeThatFits(_ proposal: ProposedViewSize, uiView lines: Lines, context: Context) -> CGSize? {
            let fit = lines.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize)
            return CGSize(width: min(fit.width, Lines.widest, proposal.width ?? .infinity), height: fit.height)
        }
    }

    /// A warning mark, and beside it two lines: what is wrong, and with which source and why.
    final class Lines: UIView {
        /// As wide as the header lets a description be.
        static let widest: CGFloat = 820

        private let lead = UILabel()
        private let why = UILabel()

        override init(frame: CGRect) {
            super.init(frame: frame)
            isUserInteractionEnabled = false
            let mark = UIImageView(image: UIImage(systemName: "exclamationmark.triangle.fill",
                                                  withConfiguration: UIImage.SymbolConfiguration(pointSize: 20, weight: .semibold)))
            mark.tintColor = UIColor.systemYellow.withAlphaComponent(0.9)
            mark.setContentHuggingPriority(.required, for: .horizontal)
            mark.setContentCompressionResistancePriority(.required, for: .horizontal)
            lead.font = .systemFont(ofSize: 20, weight: .semibold)
            lead.textColor = UIColor(EPGTheme.textPrimary)
            why.font = .systemFont(ofSize: 20)
            why.textColor = UIColor(EPGTheme.textSecondary)
            // A line too long for the header is cut in its middle, so its end stays: the reason, or the
            // end of one longer than about half the line.
            why.lineBreakMode = .byTruncatingMiddle
            let words = UIStackView(arrangedSubviews: [lead, why])
            words.axis = .vertical
            words.spacing = 4
            let row = UIStackView(arrangedSubviews: [mark, words])
            row.alignment = .firstBaseline
            row.spacing = 12
            row.translatesAutoresizingMaskIntoConstraints = false
            addSubview(row)
            NSLayoutConstraint.activate([
                row.topAnchor.constraint(equalTo: topAnchor),
                row.bottomAnchor.constraint(equalTo: bottomAnchor),
                row.leadingAnchor.constraint(equalTo: leadingAnchor),
                row.trailingAnchor.constraint(equalTo: trailingAnchor),
            ])
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

        func say(_ said: Said) {
            guard lead.text != said.lead || why.text != said.why else { return }
            lead.text = said.lead
            why.text = said.why
            invalidateIntrinsicContentSize()    // other words are another width: SwiftUI measures the note again
        }
    }
}

extension EnvironmentValues {
    /// The one source a Guide lists: with Combine Sources off the sidebar has a Guide for each source.
    /// Nil on the Guide of every source. `GuideLayoutView` says it (one marked line), and the header's
    /// note reads it, so a source's own Guide says its own guide link that failed and no other's.
    /// The inherited banner, which the note stands in for, named every source on every Guide.
    @Entry var remediaGuideSource: String? = nil
}
