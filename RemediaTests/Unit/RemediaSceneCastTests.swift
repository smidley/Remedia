import XCTest
@testable import Remedia

@MainActor
final class RemediaSceneCastTests: XCTestCase {
    private let json = Data("""
    {"Preview":false,
     "People":[{"Id":"a1","Name":"Ada","Role":"Clara"},{"Name":"Ben"}],
     "Scenes":[{"Start":10,"End":20,"People":[0,1]},{"Start":20,"End":30,"People":[1,7,-1]}]}
    """.utf8)

    private func cast() throws -> SceneCast {
        let dto = try JellyfinJSON.decoder().decode(JFSceneCast.self, from: json)
        return dto.cast(baseURL: URL(string: "http://192.168.1.100:8096")!)
    }

    func test_theSceneAtTheTime_namesItsPeople() throws {
        let cast = try cast()
        XCTAssertEqual(cast.people(at: 10).map(\.name), ["Ada", "Ben"])
        XCTAssertEqual(cast.people(at: 10).first?.role, "Clara")
        // The end of a scene is the next one's start, and an index the list lacks is passed over.
        XCTAssertEqual(cast.people(at: 20).map(\.name), ["Ben"])
    }

    func test_outsideEveryScene_nobodyIsNamed() throws {
        let cast = try cast()
        XCTAssertTrue(cast.people(at: 9.9).isEmpty)
        XCTAssertTrue(cast.people(at: 30).isEmpty)
    }

    func test_aPortraitIsAskedOfTheServer_onlyForAPersonWithAnID() throws {
        let people = try cast().people(at: 10)
        XCTAssertEqual(people.first?.imageURL?.path, "/Items/a1/Images/Primary")
        XCTAssertNil(people.last?.imageURL)
    }

    func test_theRowShows_thePeopleItIsGiven_andNothingWhenThereAreNone() throws {
        let view = RemediaSceneCastView()
        XCTAssertTrue(view.isHidden)
        view.show(try cast().people(at: 10))
        XCTAssertFalse(view.isHidden)
        XCTAssertEqual(view.shownNames, ["Ada", "Ben"])
        view.show([])
        XCTAssertTrue(view.shownNames.isEmpty)
    }

    func test_selectingAFace_handsBackThatPerson() throws {
        let view = RemediaSceneCastView()
        var selected: [String] = []
        view.onSelect = { selected.append($0.name) }
        view.show(try cast().people(at: 10))
        let faces = view.faces
        XCTAssertEqual(faces.map(\.canBecomeFocused), [true, false], "only a person the server can look up")
        faces.first?.select()
        XCTAssertEqual(selected, ["Ada"])
    }

    func test_thePersonOpened_belongsToTheServerThatNamedThem() throws {
        let person = try XCTUnwrap(cast().people(at: 10).first?.mediaPerson(providerID: "srv"))
        XCTAssertEqual(person.id, "a1")
        XCTAssertEqual(person.providerID, "srv")
        XCTAssertEqual(person.role, "Clara")
        XCTAssertNil(try cast().people(at: 20).first?.mediaPerson(providerID: "srv"))
    }

    func test_theRow_givesWayToTheBackdrop() {
        XCTAssertTrue(RemediaSceneCastView.shows(under: .frame))
        XCTAssertTrue(RemediaSceneCastView.shows(under: .info))
        XCTAssertFalse(RemediaSceneCastView.shows(under: .art))
        XCTAssertFalse(RemediaSceneCastView.shows(under: .dimmed))
    }

    func test_theRowFadesAway_takingNoFocusOnTheWayOut() throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let window = UIWindow(windowScene: scene)
        window.isHidden = false
        defer { window.isHidden = true }
        let view = RemediaSceneCastView(frame: CGRect(x: 0, y: 0, width: 1920, height: 340))
        window.addSubview(view)
        view.show(try cast().people(at: 10))
        view.show([])
        XCTAssertFalse(view.isHidden, "gone at once, with nothing to fade")
        XCTAssertFalse(view.isUserInteractionEnabled)
        XCTAssertFalse(view.isShowing)
        let deadline = Date().addingTimeInterval(3)
        while !view.isHidden, Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
        XCTAssertTrue(view.isHidden)
        XCTAssertTrue(view.faces.isEmpty)
    }

    func test_selectingAFilmOfTheActor_handsItBack() {
        let view = InsightsActorView(person: MediaPerson(id: "a1", name: "Ada", role: nil, imageURL: nil, providerID: "srv"))
        var opened: [String] = []
        view.onSelectItem = { opened.append($0.title) }
        let film = MediaItem(
            ref: MediaItemRef(providerID: "srv", itemID: "f1"), kind: .movie, title: "The Long Crossing",
            sortTitle: nil, overview: nil, year: 2020, runtime: 5400, parentRef: nil, grandparentRef: nil,
            episodeNumber: nil, seasonNumber: nil, childProgress: nil,
            userState: MediaUserState(isPlayed: false, viewOffset: 0, isFavorite: false, lastViewedAt: nil),
            artwork: MediaArtwork(poster: nil, backdrop: nil, thumbnail: nil, logo: nil), parentArtwork: nil,
            grandparentArtwork: nil)
        view.populate(PersonDetail(id: "a1", name: "Ada", biography: nil, portraitURL: nil,
                                   movies: [FilmographyEntry(item: film, isOnServer: true)], shows: []))
        XCTAssertEqual(view.posterCards.count, 1)
        view.posterCards.first?.select()
        XCTAssertEqual(opened, ["The Long Crossing"])
        // With nothing listening a poster leaves Select alone.
        let silent = InsightsActorView(person: MediaPerson(id: "a1", name: "Ada", role: nil, imageURL: nil, providerID: "srv"))
        silent.populate(PersonDetail(id: "a1", name: "Ada", biography: nil, portraitURL: nil,
                                     movies: [FilmographyEntry(item: film, isOnServer: true)], shows: []))
        XCTAssertNil(silent.posterCards.first?.onSelect)
    }
}
