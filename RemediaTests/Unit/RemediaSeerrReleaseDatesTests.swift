// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaSeerrReleaseDatesTests.swift
//  RemediaTests
//
//  When a title Seerr describes but the library lacks comes out: a film's theatrical and digital
//  dates, a series' first air date, the words the facts line says, and what the detail carries to
//  the page. Read from made-up answers of Seerr.
//

import XCTest
@testable import Remedia

final class RemediaSeerrReleaseDatesTests: XCTestCase {
    /// 21 December 2026, noon in Greenwich.
    private let now = Date(timeIntervalSince1970: 1_797_854_400)
    private let locale = Locale(identifier: "en_US")
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    /// A film as Seerr describes it: each country with its releases, `(type, date)`. 2 is a limited
    /// theatrical release, 3 a theatrical one, 4 a digital one, 5 a physical one.
    private func film(_ countries: [(String, [(Int, String)])], date: String = "2027-01-15") throws -> RemediaSeerrDetails {
        let results = countries.map { country, releases in
            let dates = releases.map { #"{"certification":"PG","type":\#($0.0),"release_date":"\#($0.1)"}"# }.joined(separator: ",")
            return #"{"iso_3166_1":"\#(country)","release_dates":[\#(dates)]}"#
        }.joined(separator: ",")
        let json = #"{"id":9,"title":"Paper Boats","releaseDate":"\#(date)","releases":{"results":[\#(results)]}}"#
        return try JSONDecoder().decode(RemediaSeerrDetails.self, from: Data(json.utf8))
    }

    private func series(firstAired: String?) throws -> RemediaSeerrDetails {
        let aired = firstAired.map { #","firstAirDate":"\#($0)""# } ?? ""
        let json = #"{"id":9,"name":"The Greenhouse"\#(aired)}"#
        return try JSONDecoder().decode(RemediaSeerrDetails.self, from: Data(json.utf8))
    }

    private func says(_ details: RemediaSeerrDetails, isFilm: Bool = true) -> String? {
        details.comingOut(isFilm: isFilm, now: now, calendar: calendar, locale: locale)
    }

    func test_aFilmWithAFutureTheatricalAndDigitalDate_saysBoth() throws {
        let details = try film([("US", [(3, "2027-01-15T00:00:00.000Z"), (4, "2027-02-20T00:00:00.000Z")])])
        XCTAssertEqual(says(details), "In theaters Jan 15, 2027 · Digital Feb 20, 2027")
    }

    func test_aFilmWithOnlyADigitalDate_saysThatOne() throws {
        let details = try film([("US", [(4, "2027-02-20T00:00:00.000Z"), (5, "2027-03-01T00:00:00.000Z")])])
        XCTAssertEqual(says(details), "Digital Feb 20, 2027", "a physical release is left out")
    }

    func test_aFilmAlreadyInTheaters_withNoDigitalDate_saysWhenItCameOut() throws {
        // A film whose theatrical date passed three days ago, and no digital date known.
        let details = try film([("US", [(3, "2026-12-18T00:00:00.000Z")])], date: "2026-12-18")
        XCTAssertEqual(says(details), "In theaters Dec 18, 2026")
    }

    func test_aFilmAlreadyInTheaters_withADigitalDateToCome_saysBoth() throws {
        let details = try film([("US", [(3, "2026-11-20T00:00:00.000Z"), (4, "2027-02-20T00:00:00.000Z")])])
        XCTAssertEqual(says(details), "In theaters Nov 20, 2026 · Digital Feb 20, 2027")
    }

    func test_aFilmWhoseDigitalDateHasPassed_isOutAtHome_whateverItsTheatricalDate() throws {
        XCTAssertNil(says(try film([("US", [(3, "2026-11-20T00:00:00.000Z"), (4, "2026-12-20T00:00:00.000Z")])])))
        XCTAssertNil(says(try film([("US", [(3, "2027-01-15T00:00:00.000Z"), (4, "2026-12-01T00:00:00.000Z")])])),
                      "digital before theaters: out at home all the same")
    }

    func test_aPastTheatricalDate_isTheLatestPastOne_aWideReleaseBeforeALimitedOne() throws {
        let details = try film([("US", [(3, "2026-06-01T00:00:00.000Z"), (3, "2026-12-18T00:00:00.000Z"), (2, "2026-12-19T00:00:00.000Z")])])
        XCTAssertEqual(says(details), "In theaters Dec 18, 2026", "the limited release (2) stands in only when there is no wide one")
        let limited = try film([("US", [(2, "2026-12-19T00:00:00.000Z"), (2, "2026-10-19T00:00:00.000Z")])])
        XCTAssertEqual(says(limited), "In theaters Dec 19, 2026")
    }

    func test_aPastTheatricalDate_countsOnlyWithinTheLast90Days() throws {
        XCTAssertEqual(says(try film([("US", [(3, "2026-09-23T00:00:00.000Z")])])), "In theaters Sep 23, 2026", "89 days ago")
        XCTAssertEqual(says(try film([("US", [(3, "2026-09-22T00:00:00.000Z")])])), "In theaters Sep 22, 2026", "90 days ago")
        XCTAssertNil(says(try film([("US", [(3, "2026-09-21T00:00:00.000Z")])])), "91 days ago: the film keeps its year")
        XCTAssertNil(says(try film([("US", [(3, "1999-03-31T00:00:00.000Z")])])), "an old film with no digital date keeps its year")
    }

    func test_anOldTheatricalDate_doesNotHideADigitalDateToCome() throws {
        let details = try film([("US", [(3, "2026-01-10T00:00:00.000Z"), (4, "2027-02-20T00:00:00.000Z")])])
        XCTAssertEqual(says(details), "Digital Feb 20, 2027")
    }

    func test_aFutureTheatricalDate_winsOverAPastOne() throws {
        let details = try film([("US", [(3, "2026-06-01T00:00:00.000Z"), (3, "2027-03-05T00:00:00.000Z")])])
        XCTAssertEqual(says(details), "In theaters Mar 5, 2027")
    }

    func test_aDigitalDateOfToday_hasNotPassed_soThePastTheatricalDateStillStands() throws {
        let details = try film([("US", [(3, "2026-12-01T00:00:00.000Z"), (4, "2026-12-21T00:00:00.000Z")])])
        XCTAssertEqual(says(details), "In theaters Dec 1, 2026 · Digital Dec 21, 2026")
    }

    func test_aFilmWhoseDatesHavePassed_orWithNone_sayNothing() throws {
        XCTAssertNil(says(try film([("US", [(3, "2026-06-01T00:00:00.000Z"), (4, "2026-08-01T00:00:00.000Z")])])))
        XCTAssertNil(says(try film([("US", [(5, "2027-03-01T00:00:00.000Z")])])), "physical alone is out of scope")
        XCTAssertNil(says(try film([])))
    }

    func test_aDateOfToday_hasNotPassed() throws {
        let details = try film([("US", [(3, "2026-12-21T00:00:00.000Z")])])
        XCTAssertEqual(says(details), "In theaters Dec 21, 2026")
    }

    func test_severalDatesOfOneType_takeTheEarliestFutureOne() throws {
        let details = try film([("US", [(3, "2027-03-05T00:00:00.000Z"), (3, "2026-10-01T00:00:00.000Z"), (3, "2027-02-01T00:00:00.000Z"),
                                        (2, "2027-01-10T00:00:00.000Z")])])
        XCTAssertEqual(says(details), "In theaters Feb 1, 2027", "a wide release (3) wins over a limited one (2)")
    }

    func test_aLimitedRelease_standsInWhenThereIsNoWideOne() throws {
        let details = try film([("US", [(2, "2027-01-10T00:00:00.000Z")])])
        XCTAssertEqual(says(details), "In theaters Jan 10, 2027")
    }

    func test_theUnitedStatesComeFirst_andAnotherCountryStandsInForAMissingDate() throws {
        let details = try film([
            ("DE", [(3, "2027-01-08T00:00:00.000Z"), (4, "2027-02-01T00:00:00.000Z")]),
            ("US", [(3, "2027-01-15T00:00:00.000Z")])])
        XCTAssertEqual(says(details), "In theaters Jan 15, 2027 · Digital Feb 1, 2027",
                       "the United States' theatrical date, the first country's digital one")
    }

    func test_aFilmWithNoUnitedStatesRelease_takesTheFirstCountryThatHasOne() throws {
        let details = try film([("FR", [(3, "2027-01-12T00:00:00.000Z")]), ("DE", [(3, "2027-01-08T00:00:00.000Z")])])
        XCTAssertEqual(says(details), "In theaters Jan 12, 2027")
    }

    func test_aSeriesNotYetAired_saysWhenItPremieres() throws {
        XCTAssertEqual(says(try series(firstAired: "2027-01-15"), isFilm: false), "Premieres Jan 15, 2027")
    }

    func test_aSeriesAlreadyAired_orWithNoDate_saysNothing() throws {
        XCTAssertNil(says(try series(firstAired: "2019-05-06"), isFilm: false))
        XCTAssertNil(says(try series(firstAired: nil), isFilm: false))
    }

    func test_aDateWithOnlyAYear_isNoDate() throws {
        XCTAssertNil(says(try series(firstAired: "2027"), isFilm: false))
        XCTAssertNil(says(try film([("US", [(3, "2027")])])))
    }

    func test_aDateIsReadInTheDevicesCalendar_notShiftedByItsZone() throws {
        var west = calendar
        west.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        let details = try film([("US", [(3, "2027-01-15T00:00:00.000Z")])])
        XCTAssertEqual(details.comingOut(isFilm: true, now: now, calendar: west, locale: locale), "In theaters Jan 15, 2027")
    }

    func test_theDetailCarriesTheNote_andAnEmptyOneWhenThereIsNone() async throws {
        let coming = try film([("US", [(3, "2999-01-15T00:00:00.000Z")])])
        let ref = MediaItemRef(providerID: "tmdb", itemID: "movie:9")
        let detail = await coming.detail(of: ref, isFilm: true, picture: { _, _ in nil })
        XCTAssertNotNil(detail.comingOut, "a date far in the future is always still to come")
        let out = try film([("US", [(3, "2001-01-15T00:00:00.000Z"), (4, "2001-06-15T00:00:00.000Z")])])
        let released = await out.detail(of: ref, isFilm: true, picture: { _, _ in nil })
        XCTAssertNil(released.comingOut)
    }
}
