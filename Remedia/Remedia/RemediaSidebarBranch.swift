// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaSidebarBranch.swift
//  Remedia
//
//  The rows set in under a movie library (Collections, Time Machine, Journeys)
//  are joined to it, so that whose they are reads at a glance. A
//  fine line comes down under the middle of the library's icon, turns in toward the icon of each
//  row set in, and ends at the last of them. While one of those rows is in focus, its library's
//  row is a little brighter than a row at rest, and no other library's is.
//
//  In Remedia those rows are listed whenever the sidebar is open: there is no branch to open or
//  to close. Each row's part of the line is drawn in the row's own cell, inside the cell's frame.
//  So it comes and goes with the list of rows, which the closed sidebar does not show, and it is
//  over no other row: a view over a row's frame keeps focus from that row.
//

import UIKit

@MainActor
enum RemediaSidebarBranch {
    /// Where a row stands on the line: on which library's, and at which part of it.
    /// `RemediaCollectionsRow.added` says so as it lists the rows.
    struct Place: Hashable {
        let library: SidebarTab
        let part: Part
    }

    /// The library's own row, where the line starts under its icon; a row set in under it, which
    /// the line passes on its way down; and the last of those rows, where the line ends.
    enum Part {
        case start, through, end
    }

    /// How heavy the line is, how far it turns in toward a row's icon, and its colour. A row's
    /// icon is set in by `RemediaCollectionsRow.indent` and reaches up to 15 points to either
    /// side of its middle, so the turn ends about 5 points short of it.
    static let weight: CGFloat = 2
    static let reach: CGFloat = 6
    static let color = UIColor.white.withAlphaComponent(0.3)
    /// How far under the middle of the library's own row the line starts: under the row's icon, and clear of it.
    static let drop: CGFloat = 21
    /// How much more of its own colour a library's row shows while a row set in under it is in focus.
    static let lift: CGFloat = 0.15

    /// One row's part of the line, for a row `height` tall. In the library's own row: from under
    /// the row's icon down to the row's foot. In a row set in under it: from the row's top edge
    /// down, and in toward the row's icon at the row's middle; in a row that is not the last it
    /// also runs on down to the row's foot. One row's part ends where the next row's begins.
    static func path(_ part: Part, height: CGFloat) -> CGPath {
        let x = weight / 2, middle = height / 2, turn = middle - reach
        let path = CGMutablePath()
        guard part != .start else {
            path.move(to: CGPoint(x: x, y: middle + drop))
            path.addLine(to: CGPoint(x: x, y: height))
            return path
        }
        path.move(to: CGPoint(x: x, y: 0))
        path.addLine(to: CGPoint(x: x, y: turn))
        path.addArc(tangent1End: CGPoint(x: x, y: middle), tangent2End: CGPoint(x: x + reach, y: middle), radius: reach)
        if part == .through {
            path.move(to: CGPoint(x: x, y: turn))
            path.addLine(to: CGPoint(x: x, y: height))
        }
        return path
    }

    /// A little brighter: the same colour with more of it. A row in focus and the row of the page
    /// that is open are drawn whole already, and stay as they are.
    static func lit(_ color: UIColor) -> UIColor {
        var white: CGFloat = 0, alpha: CGFloat = 0
        guard color.getWhite(&white, alpha: &alpha) else { return color }
        return UIColor(white: white, alpha: min(1, alpha + lift))
    }

    /// Notes where `item`'s row stands, in the row's cell, and shows the row's part of the line
    /// when it stands on one. Called each time a row's cell is filled in. `icon` is the row's
    /// icon as the sidebar placed it: the line comes down under the middle of a library's icon,
    /// which is where every row's icon stands before it is set in.
    static func mark(_ item: ShellSidebarItem, under icon: UIView?) {
        guard let icon, let content = icon.superview else { return }
        let line = part(of: content) ?? Line(under: icon, in: content)
        line.tab = item.tab
        line.place = item.remediaBranch
        line.isHidden = item.remediaBranch == nil
    }

    /// Called last where the sidebar has dressed `row`, in focus or out of it, so what the sidebar
    /// set stands. A row in focus is its white capsule with its icon and its name, as any row in
    /// focus is, with no line on it: the line is seen to pass behind it. And while a row set in
    /// under a library is in focus, its library's row is a little brighter. That row is not told
    /// when focus moves among the rows under it, so a row set in has it drawn again when it is
    /// dressed itself.
    static func dress(_ row: UICollectionViewCell, focused: Bool, icon: UIView, name: UILabel) {
        guard let line = part(of: row.contentView) else { return }
        line.inFocus = focused
        line.alpha = focused ? 0 : 1
        // The list's other rows, read from the list's own views: a row is also dressed while the list is filling its
        // cells in. A row the list has hidden is among them: the list keeps a row that has just left the screen,
        // hidden, and shows it again as it is, so such a row is drawn again like any other.
        let others = (row.superview?.subviews ?? []).compactMap { view -> (row: ShellSidebarRowCell, line: Line)? in
            guard let other = view as? ShellSidebarRowCell, other !== row, let its = part(of: other.contentView) else { return nil }
            return (row: other, line: its)
        }
        // Brighter by what the rows set in were last dressed as, which is the sidebar's own word of who is in focus.
        // Only a row on screen counts: a cell the list has put away keeps what it was last dressed as.
        if let own = line.tab, others.contains(where: { !$0.row.isHidden && $0.line.inFocus && $0.line.place?.library == own }) {
            let brighter = lit(name.textColor)
            name.textColor = brighter
            icon.tintColor = brighter
        }
        // Only a row set in has its library's row drawn again. The library's own row has no row drawn again, so
        // no two rows can ever dress each other in a round: two cells that carry one library's tab, as the list's
        // put-away cells do when the rows are set again, would otherwise dress each other without end.
        guard let place = line.place, place.part != .start else { return }
        // A row that focus has left for another row of the same line leaves the library's row as it is: the row
        // focus went to dresses it, inside that move's animation, so the library's row does not dim in between.
        guard focused || !others.contains(where: { $0.row.isFocused && $0.line.place?.library == place.library }) else { return }
        for other in others where other.line.tab == place.library { other.row.remediaRepaint() }
    }

    /// A row's part of the line, in the row's content view: nil for a row that was never filled in.
    private static func part(of content: UIView) -> Line? {
        content.subviews.lazy.compactMap { $0 as? Line }.first
    }

    /// A row's part of the line. It takes no focus and no press. Every row has one, hidden unless
    /// the row stands on a library's line: it is also where a row's place is kept, since the
    /// sidebar keeps no row's item and a cell is used again for other rows.
    final class Line: UIView {
        override class var layerClass: AnyClass { CAShapeLayer.self }

        /// The row, and where it stands if it is on a library's line.
        fileprivate var tab: SidebarTab?
        fileprivate var place: Place? {
            didSet { if place != oldValue { setNeedsLayout() } }
        }
        /// Whether the row was last dressed as the row in focus.
        fileprivate var inFocus = false

        /// Under `icon`'s middle, in `content`, which is the row's content view and `icon`'s own.
        /// It is drawn over the row's capsule and under its icon and its name.
        fileprivate init(under icon: UIView, in content: UIView) {
            super.init(frame: .zero)
            isUserInteractionEnabled = false
            let shape = layer as? CAShapeLayer
            shape?.fillColor = nil
            shape?.strokeColor = RemediaSidebarBranch.color.cgColor
            shape?.lineWidth = RemediaSidebarBranch.weight
            translatesAutoresizingMaskIntoConstraints = false
            content.insertSubview(self, belowSubview: icon)
            // A layout anchor is where a view stands before its transform, so the line stays under the
            // middle of a library's icon in a row whose own icon is set in.
            NSLayoutConstraint.activate([
                leadingAnchor.constraint(equalTo: icon.centerXAnchor, constant: -RemediaSidebarBranch.weight / 2),
                widthAnchor.constraint(equalToConstant: RemediaSidebarBranch.reach + RemediaSidebarBranch.weight),
                topAnchor.constraint(equalTo: content.topAnchor),
                bottomAnchor.constraint(equalTo: content.bottomAnchor),
            ])
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("RemediaSidebarBranch.Line is not Storyboard-backed") }

        override func layoutSubviews() {
            super.layoutSubviews()
            (layer as? CAShapeLayer)?.path = RemediaSidebarBranch.path(place?.part ?? .end, height: bounds.height)
        }
    }
}
