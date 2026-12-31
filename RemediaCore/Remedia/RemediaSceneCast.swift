//
//  Who is on screen, scene by scene, where the server can say. A Jellyfin server says it only with the
//  X-Ray plugin, which recognizes faces in the title's own file.
//

import Foundation

nonisolated struct SceneCast: Sendable, Equatable {
    struct Person: Sendable, Equatable {
        let name: String
        let role: String?
        let imageURL: URL?
    }

    struct Scene: Sendable, Equatable {
        /// Seconds into the title.
        let start: TimeInterval
        let end: TimeInterval
        /// Indexes into `people`.
        let people: [Int]
    }

    let people: [Person]
    let scenes: [Scene]

    /// Who the scene at `time` shows; nobody between scenes.
    func people(at time: TimeInterval) -> [Person] {
        guard let scene = scenes.first(where: { $0.start <= time && time < $0.end }) else { return [] }
        return scene.people.compactMap { people.indices.contains($0) ? people[$0] : nil }
    }
}
