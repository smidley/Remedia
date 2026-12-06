// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import XCTest
@testable import Remedia_Vision

/// The season line over a show's episodes, and the lines of the related map, as the Apple TV draws them.
@MainActor
final class VisionDetailLinesTests: XCTestCase {
    private func episode(_ number: Int, played: Bool = false, offset: TimeInterval = 0) -> MediaItem {
        MediaItem(
            ref: MediaItemRef(providerID: "jellyfin:srv", itemID: "e\(number)"), kind: .episode, title: "E\(number)",
            sortTitle: nil, overview: nil, year: nil, runtime: 1000, parentRef: nil, grandparentRef: nil,
            episodeNumber: number, seasonNumber: 1, childProgress: nil,
            userState: MediaUserState(isPlayed: played, viewOffset: offset, isFavorite: false, lastViewedAt: nil),
            artwork: MediaArtwork(poster: nil, backdrop: nil, thumbnail: nil, logo: nil), parentArtwork: nil, grandparentArtwork: nil)
    }

    // MARK: - The season line

    func test_eachCardsStretch_reachesHalfTheGapPastIt_butNotPastTheSeasonsEnds() {
        let line = VisionSeasonLine(episodes: [episode(1), episode(2), episode(3)], cardWidth: 100, gap: 20)
        XCTAssertEqual(line.stretches[0].start, 0)
        XCTAssertEqual(line.stretches[0].end, 110)
        XCTAssertEqual(line.stretches[1].start, 110)
        XCTAssertEqual(line.stretches[1].end, 230)
        XCTAssertEqual(line.stretches[2].end, 340)
        // The point sits over the card's middle; the next episode's is the larger one.
        XCTAssertEqual(line.stretches[0].point, 37...63)
        XCTAssertEqual(line.stretches[1].point, 163...177)
    }

    func test_theLineIsFilled_asFarAsTheSeasonIsWatched_withTheRingOnTheEpisodeUpNext() {
        let line = VisionSeasonLine(episodes: [episode(1, played: true), episode(2, offset: 500), episode(3)],
                                    cardWidth: 100, gap: 20)
        XCTAssertEqual(line.nextIndex, 1)
        XCTAssertEqual(line.resting[0], 110, "a watched episode fills its stretch to its end")
        XCTAssertEqual(line.resting[1], 110 + (157 - 110) * 0.5, accuracy: 0.01, "half watched: half way to its point")
        XCTAssertEqual(line.resting[2], 230, "not started: nothing")
    }

    func test_theRailRests_withTheEpisodeUpNextJustPastTheMiddle_andOnlyTheCardsOnScreenDrawIn() throws {
        let episodes = (1...12).map { episode($0, played: $0 <= 10) }
        let line = VisionSeasonLine(episodes: episodes, cardWidth: 100, gap: 20)
        XCTAssertEqual(line.nextIndex, 10)
        XCTAssertEqual(line.leadingIndex, 7, "never past the season's last screenful")
        XCTAssertEqual(line.arriving, 6...11)
        let travel: RemediaSeasonFlow.Travel? = try XCTUnwrap(line.drawIn())
        XCTAssertNil(travel?.spans[0], "a card off screen is simply there")
        XCTAssertNotNil(travel?.spans[6])
        XCTAssertEqual(travel?.from, line.stretches[6].start, "one front, from the first card that comes on screen")
        XCTAssertEqual(travel?.to, line.resting[9])
    }

    func test_oneFront_fillsTheStretches_inOrder() throws {
        let line = VisionSeasonLine(episodes: [episode(1, played: true), episode(2, played: true), episode(3)],
                                    cardWidth: 100, gap: 20)
        let travel = try XCTUnwrap(line.drawIn())
        let middle: CGFloat = 150
        XCTAssertEqual(line.shown(0, travel: travel, front: middle), 110, "a stretch the front has passed is full")
        XCTAssertEqual(line.shown(1, travel: travel, front: middle), 150, "the stretch under the front is filled to it")
        XCTAssertEqual(line.shown(0, travel: travel, front: travel.from), 0)
        XCTAssertEqual(line.shown(1, travel: travel, front: travel.to), line.resting[1])
    }

    func test_progressThatChanges_movesOnlyFromWhereItChanged() throws {
        let before = VisionSeasonLine(episodes: [episode(1, played: true), episode(2), episode(3)], cardWidth: 100, gap: 20)
        let after = VisionSeasonLine(episodes: [episode(1, played: true), episode(2, played: true), episode(3)],
                                     cardWidth: 100, gap: 20)
        let travel = try XCTUnwrap(after.change(from: before))
        XCTAssertNil(travel.spans[0], "what was watched before takes no part")
        XCTAssertEqual(travel.from, before.resting[1])
        XCTAssertNil(after.change(from: after), "nothing moves")
        let other = VisionSeasonLine(episodes: [episode(7)], cardWidth: 100, gap: 20)
        XCTAssertNil(other.change(from: before), "other episodes draw in instead")
    }

    func test_theFlow_drawsANewSeasonIn_fromEmpty() {
        let flow = VisionSeasonLineFlow()
        let line = VisionSeasonLine(episodes: [episode(1, played: true), episode(2)], cardWidth: 100, gap: 20)
        flow.show(line, reduceMotion: false)
        XCTAssertEqual(flow.travel, line.drawIn())
        XCTAssertEqual(flow.front, flow.travel?.from)
        flow.show(line, reduceMotion: true)
        XCTAssertEqual(flow.travel, line.drawIn(), "the same line shown again changes nothing")
        let other = VisionSeasonLine(episodes: [episode(3, played: true)], cardWidth: 100, gap: 20)
        flow.show(other, reduceMotion: true)
        XCTAssertNil(flow.travel, "with Reduce Motion each stretch is simply there")
    }

    func test_aCardsMark_movesInTheAppleTVsQuickLength_andWithReduceMotionIsSimplyMade() {
        XCTAssertNotNil(VisionSeasonLine.mark(reduced: false))
        XCTAssertNil(VisionSeasonLine.mark(reduced: true))
    }

    // MARK: - The related map's lines

    func test_relatedTitlesStand_inTheAppleTVsPlaces() {
        XCTAssertEqual(VisionRelatedMapSlots.column(left: true, count: 1).map { $0?.index }, [nil, 0, nil])
        XCTAssertEqual(VisionRelatedMapSlots.column(left: false, count: 1).map { $0?.index }, [nil, nil, nil])
        XCTAssertEqual(VisionRelatedMapSlots.column(left: true, count: 4).map { $0?.index }, [2, 0, nil])
        XCTAssertEqual(VisionRelatedMapSlots.column(left: false, count: 6).map { $0?.index }, [3, 1, 5])
        XCTAssertEqual(VisionRelatedMapSlots.column(left: false, count: 6).map { $0?.end }, [0.22, 0.5, 0.78])
    }

    func test_aLine_runsFromThePostersNearEdge_toTheMiddlesEdge() {
        let middle = CGRect(x: 400, y: 100, width: 200, height: 300)
        let left = VisionRelatedMapLink(from: CGRect(x: 0, y: 0, width: 90, height: 135), to: middle, end: 0.22)
        XCTAssertEqual(left.from, CGPoint(x: 90, y: 67.5))
        XCTAssertEqual(left.to, CGPoint(x: 400, y: 166))
        let right = VisionRelatedMapLink(from: CGRect(x: 800, y: 200, width: 90, height: 135), to: middle, end: 0.5)
        XCTAssertEqual(right.from, CGPoint(x: 800, y: 267.5))
        XCTAssertEqual(right.to, CGPoint(x: 600, y: 250))
        XCTAssertEqual(right.wordCentre, CGPoint(x: 700, y: 258.75))
        XCTAssertEqual(right.wordRoom, 184)
    }

    func test_theLight_isAPieceThatRunsOnceAlongTheLine_andLeavesNothing() {
        XCTAssertEqual(VisionRelatedMapLink.trace(at: 0).start, 0)
        XCTAssertEqual(VisionRelatedMapLink.trace(at: 0).end, 0)
        let mid = VisionRelatedMapLink.trace(at: 0.5)
        XCTAssertEqual(mid.end, 0.625, accuracy: 0.0001)
        XCTAssertEqual(mid.start, 0.375, accuracy: 0.0001)
        XCTAssertEqual(VisionRelatedMapLink.trace(at: 1).start, 1)
        XCTAssertEqual(VisionRelatedMapLink.trace(at: 1).end, 1)
    }
}
