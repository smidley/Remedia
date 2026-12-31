//
//  Scene cast on Jellyfin, from the X-Ray plugin (0.1.20, on Jellyfin 12.4): `XRay/Items/{mediaSourceID}`.
//  A server without the plugin, or a title it has not analyzed, answers 404.
//

import Foundation

extension JellyfinProvider {
    func sceneCast(sourceID: String) async -> SceneCast? {
        let dto: JFSceneCast? = try? await client.get("XRay/Items/\(sourceID)")
        return dto?.cast(baseURL: baseURL)
    }
}

nonisolated struct JFSceneCast: Decodable, Sendable {
    struct Person: Decodable, Sendable {
        let id: String?
        let name: String?
        let role: String?
    }

    struct Scene: Decodable, Sendable {
        let start: Double
        let end: Double
        let people: [Int]
    }

    let people: [Person]
    let scenes: [Scene]

    func cast(baseURL: URL) -> SceneCast {
        SceneCast(
            people: people.map { person in
                SceneCast.Person(
                    id: person.id,
                    name: person.name ?? "",
                    role: person.role.flatMap { $0.isEmpty ? nil : $0 },
                    imageURL: person.id.map {
                        baseURL.appending(path: "Items/\($0)/Images/Primary")
                            .appending(queryItems: [URLQueryItem(name: "fillWidth", value: "240"),
                                                    URLQueryItem(name: "fillHeight", value: "240")])
                    })
            },
            scenes: scenes.map { SceneCast.Scene(start: $0.start, end: $0.end, people: $0.people) })
    }
}
