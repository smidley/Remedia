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
}
