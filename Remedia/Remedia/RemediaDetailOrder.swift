// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaDetailOrder.swift
//  Remedia
//
//  The order of what a movie's or show's page lists under its title: the related titles come
//  under the other information (cast and crew, media info), the cast comes before the crew, and
//  a divider stands between them. `BelowFoldCollectionView` builds its rows and its Cast & Crew
//  rail as before. These put them in Remedia's order. With Related last, a movie
//  that has no trailer opens on Cast & Crew, so that row's first screen is looked after here too.
//
//  And what the page lists there, for fewer choices on screen but better choices at every step:
//  no About row, and a Cast & Crew rail of twelve people.
//

import UIKit

enum RemediaDetailOrder {

    // MARK: - The rows

    /// The page's rows as Remedia lists them: Related last, the others in the order the page
    /// builds them, and no About. Its three cards repeat the top of the page: the synopsis, the age
    /// rating and the scores. About stays only where it would be the page's first row, on a title
    /// with no episodes, trailer, extra, collection or cast: the page has a first screen for that
    /// row and none for the information, which would be first without it.
    static func rows(_ built: [BelowFoldSectionKind]) -> [BelowFoldSectionKind] {
        let ordered = built.filter { $0 != .related } + built.filter { $0 == .related }
        return ordered.first == .about ? ordered : ordered.filter { $0 != .about }
    }

    /// Puts the rows of a snapshot the page has filled into that order, and returns them. A row
    /// that goes takes what is in it along. Call before the snapshot is applied.
    static func arrange(_ snapshot: inout NSDiffableDataSourceSnapshot<BelowFoldSectionKind, BelowFoldItem>)
        -> [BelowFoldSectionKind] {
        let rows = rows(snapshot.sectionIdentifiers)
        snapshot.deleteSections(snapshot.sectionIdentifiers.filter { !rows.contains($0) })
        for (place, row) in rows.enumerated() where snapshot.sectionIdentifiers[place] != row {
            snapshot.moveSection(row, beforeSection: snapshot.sectionIdentifiers[place])
        }
        return rows
    }

    // MARK: - The first row's name

    /// How much of the name over a page's first row shows when the page has moved `scrolled`
    /// points from where it opens. Cast & Crew is the first row of a movie with no trailer, and
    /// the one row that keeps its name there. That name rests where the page's buttons are, and
    /// shows through the Play button once focus leaves it. So it stays out while the buttons
    /// show, and comes in as the page's small logo does (300 to 550), which is after they have gone.
    static func firstRowTitleAlpha(scrolled: CGFloat) -> CGFloat {
        min(1, max(0, (scrolled - 300) / 250))
    }

    /// Shows the name `title` over `section` of the page's rows as far as it should show: only
    /// the first row's is ever out of sight. Call it for every name the page hands out, since the
    /// views are used again. The fade goes on what the view holds: a collection sets a reusable
    /// view's own alpha back from its layout whenever it lays the view out.
    static func fade(_ title: UICollectionReusableView?, ofSection section: Int, in rows: UICollectionView) {
        let alpha = section == 0 ? firstRowTitleAlpha(scrolled: rows.contentOffset.y + rows.adjustedContentInset.top) : 1
        title?.subviews.forEach { $0.alpha = alpha }
    }

    /// Keeps the first row's name in step with the page. Call when the page scrolls.
    static func fadeFirstRowTitle(in rows: UICollectionView) {
        let first = IndexPath(item: 0, section: 0)
        fade(rows.supplementaryView(forElementKind: UICollectionView.elementKindSectionHeader, at: first),
             ofSection: first.section, in: rows)
    }

    /// How much lower than a row with no name over it the page's first row begins. The page's
    /// slide into the rows stops where such a row rests (`rest`). Cast & Crew begins under its
    /// name, so the slide goes this much further, to where focus rests that row. Without it the
    /// page moves a second time once focus has landed.
    static func firstRowDrop(of row: BelowFoldSectionKind?, in rows: UICollectionView, restingAt rest: CGFloat) -> CGFloat {
        guard row == .cast, let first = rows.layoutAttributesForItem(at: IndexPath(item: 0, section: 0)) else { return 0 }
        return first.frame.minY - rest
    }

    // MARK: - Cast & Crew

    /// How many people the rail lists: two screenfuls of six. Before, it listed everyone the server
    /// names.
    static let people = 12
    /// How many of those places the crew keeps when the cast could fill them all. The crew is at
    /// the end of the rail, so twelve of the cast would push it off.
    static let crewPlaces = 4

    /// The Cast & Crew rail: the cast, then the crew, with a divider between them when both have
    /// someone, and twelve people at most. Each group takes the places the other leaves. The page's
    /// `ingest` lists the directors first, and names the people of the rail "dir:" and "cast:" with
    /// their id. Everyone who is not cast is crew, in that order: directors, then writers.
    static func castAndCrew(_ listed: [(String, BelowFoldItem)]) -> [(String, BelowFoldItem)] {
        let everyCast = listed.filter { $0.0.hasPrefix("cast:") }
        let crew = listed.filter { !$0.0.hasPrefix("cast:") }.prefix(max(crewPlaces, people - everyCast.count))
        let cast = everyCast.prefix(people - crew.count)
        guard !cast.isEmpty, !crew.isEmpty else { return Array(cast + crew) }
        return Array(cast) + [("remedia:crew", .crewDivider)] + Array(crew)
    }

    /// The writers to list with the crew: the title's, less any who directed it. A director who
    /// also wrote is in the rail once, as the director.
    static func writers(_ writers: [MediaPerson], besides directors: [MediaPerson]) -> [MediaPerson] {
        let directed = Set(directors.map(\.id))
        return writers.filter { !directed.contains($0.id) }
    }

    /// Where each place of a rail with the divider sits: a person as wide as the page lays one
    /// out, the divider slim, `gap` between neighbours. nil for a rail with no divider, which the
    /// page lays out itself.
    static func frames(of rail: [BelowFoldItem], person: CGSize, gap: CGFloat) -> [CGRect]? {
        guard rail.contains(.crewDivider) else { return nil }
        var x: CGFloat = 0
        return rail.map { item in
            let width = item == .crewDivider ? RemediaCrewDividerCell.width : person.width
            defer { x += width + gap }
            return CGRect(x: x, y: 0, width: width, height: person.height)
        }
    }

    /// Those places as a layout group, for the rail's section. The page's own group is one person
    /// repeated, which has no room for a slimmer place.
    static func group(of rail: [BelowFoldItem], person: CGSize, gap: CGFloat) -> NSCollectionLayoutGroup? {
        guard let frames = frames(of: rail, person: person, gap: gap), let width = frames.last?.maxX else { return nil }
        let size = NSCollectionLayoutSize(widthDimension: .absolute(width), heightDimension: .absolute(person.height))
        return .custom(layoutSize: size) { _ in frames.map { NSCollectionLayoutGroupCustomItem(frame: $0) } }
    }
}

/// The divider between the cast and the crew: a place wider than the gap between two people, so the
/// groups stand apart, with a clear line in its middle as tall as the photos. It has no label: the
/// people after it carry their job under their name. Never a focus stop.
final class RemediaCrewDividerCell: UICollectionViewCell {
    static let reuseID = "RemediaCrewDividerCell"
    /// The place's width, so the groups stand `width` plus two gaps apart.
    static let width: CGFloat = 80
    static let lineWidth: CGFloat = 4

    override var canBecomeFocused: Bool { false }

    override init(frame: CGRect) {
        super.init(frame: frame)
        let line = UIView()
        line.translatesAutoresizingMaskIntoConstraints = false
        line.backgroundColor = UIColor.white.withAlphaComponent(0.4)
        line.layer.cornerRadius = Self.lineWidth / 2
        contentView.addSubview(line)
        NSLayoutConstraint.activate([
            line.centerXAnchor.constraint(equalTo: contentView.centerXAnchor),
            line.widthAnchor.constraint(equalToConstant: Self.lineWidth),
            line.centerYAnchor.constraint(equalTo: contentView.topAnchor, constant: CastCell.circleSize / 2),
            line.heightAnchor.constraint(equalToConstant: CastCell.circleSize),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("RemediaCrewDividerCell is not Storyboard-backed") }
}
