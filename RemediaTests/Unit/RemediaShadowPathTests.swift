// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaShadowPathTests.swift
//  RemediaTests
//
//  A shadow on a layer with no `shadowPath` is drawn offscreen, from the layer's own pixels, on every
//  frame it moves. The views whose shadow lifts or grows in focus carry a path in the shape the shadow
//  would have had, set where their bounds are laid out, so the shadow looks the same and costs nothing.
//

import XCTest
@testable import Remedia

@MainActor
final class RemediaShadowPathTests: XCTestCase {

    private func roundedRect(_ rect: CGRect, _ radius: CGFloat) -> CGPath {
        UIBezierPath(roundedRect: rect, cornerRadius: radius).cgPath
    }

    func test_aPostersCountPill_hasAShadowPath_inItsShape() {
        let badge = PosterWatchedBadge(frame: CGRect(x: 0, y: 0, width: 34, height: 22))
        badge.setStyle(.unwatchedCount(3))
        badge.layoutIfNeeded()
        guard let pill = badge.subviews.first else { return XCTFail("no pill") }
        XCTAssertEqual(pill.layer.shadowPath, roundedRect(pill.bounds, pill.layer.cornerRadius))
    }

    func test_aLiveCard_hasAShadowPath_inItsCardsShape() {
        let cell = LiveCardCell(frame: CGRect(x: 0, y: 0, width: 410, height: 231))
        cell.layoutIfNeeded()
        XCTAssertEqual(cell.contentView.layer.shadowPath, roundedRect(cell.contentView.bounds, 16))
        cell.frame = CGRect(x: 0, y: 0, width: 560, height: 315)
        cell.layoutIfNeeded()
        XCTAssertEqual(cell.contentView.layer.shadowPath, roundedRect(CGRect(x: 0, y: 0, width: 560, height: 315), 16))
    }

    func test_aGuideCategoryPill_hasAShadowPath_inItsCapsule() {
        let cell = GuideCategoryPillCell(frame: CGRect(x: 0, y: 0, width: 140, height: 48))
        cell.configure(title: "Sports", selected: false)
        cell.layoutIfNeeded()
        guard let pill = cell.contentView.subviews.first else { return XCTFail("no pill") }
        XCTAssertEqual(pill.layer.shadowPath, roundedRect(pill.bounds, 24))
    }

    func test_aSettingsRow_hasAShadowPath_thatFollowsItsGrowth() {
        let cell = SettingsCell(frame: CGRect(x: 0, y: 0, width: 816, height: 72))
        cell.configure(title: "Hero", value: "On", showsChevron: false, destructive: false)
        guard let capsule = cell.contentView.subviews.first(where: { $0 is CapsuleBackgroundView }) else {
            return XCTFail("no capsule")
        }
        for focused in [false, true, false] {
            cell.applyAppearance(focused: focused)
            cell.layoutIfNeeded()
            XCTAssertEqual(capsule.layer.shadowPath, roundedRect(capsule.bounds, capsule.bounds.height / 2),
                           "focused \(focused)")
        }
    }

    /// The capsule grows inside the focus animation: the path goes along on the same clock, not at once.
    func test_aSettingsRowGrownInAnAnimation_carriesItsShadowPathAlong() {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 1920, height: 1080))
        let cell = SettingsCell(frame: CGRect(x: 0, y: 0, width: 816, height: 72))
        cell.configure(title: "Hero", value: "On", showsChevron: false, destructive: false)
        window.addSubview(cell)
        window.isHidden = false
        defer { window.isHidden = true }
        cell.layoutIfNeeded()
        guard let capsule = cell.contentView.subviews.first(where: { $0 is CapsuleBackgroundView }) else {
            return XCTFail("no capsule")
        }
        UIView.animate(withDuration: 0.3) { cell.applyAppearance(focused: true) }
        let move = capsule.layer.animation(forKey: "shadowPath") as? CABasicAnimation
        XCTAssertNotNil(move, "the path should move with the capsule")
        XCTAssertEqual(move?.duration ?? 0, capsule.layer.animation(forKey: "bounds.size")?.duration ?? -1)
        XCTAssertEqual(capsule.layer.shadowPath, roundedRect(capsule.bounds, capsule.bounds.height / 2))
    }

    func test_theWhoIsWatchingRing_hasAShadowPath_inItsBand() {
        let ring = RemediaProfileFace.ring(around: CGRect(x: 0, y: 0, width: 250, height: 250))
        let band = UIBezierPath(ovalIn: ring.bounds)
        band.append(UIBezierPath(ovalIn: ring.bounds.insetBy(dx: 6, dy: 6)).reversing())
        XCTAssertEqual(ring.layer.shadowPath, band.cgPath)
        XCTAssertEqual(ring.layer.shadowPath?.boundingBoxOfPath, ring.bounds)
    }
}
