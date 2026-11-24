// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaProfilePictures.swift
//  Remedia
//
//  The pictures a profile can have, chosen in `RemediaProfilePictureViewController`. They are
//  files in the app, made from the pictures in `Branding/ProfilePictures/` by
//  `Scripts/make-icons.py`. A saved user holds the name of the one chosen, on this Apple TV. The
//  picture itself is also set as the user's picture on the Jellyfin server, where the server
//  takes it and whoever chose it gave the profile's PIN or had just signed in as the user:
//  `RemediaProfiles.sendPicture`.
//

import ImageIO
import UIKit
import UniformTypeIdentifiers

@MainActor
enum RemediaProfilePictures {
    struct Picture: Equatable {
        /// The file's own name, which a saved choice holds: "21-koi-fish". It never
        /// changes once it has shipped.
        let name: String
        let url: URL

        /// What VoiceOver says, which is the picture's name in the pictures' list: "Koi Fish".
        var spoken: String {
            name.split(separator: "-").dropFirst().map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined(separator: " ")
        }
    }

    /// What a user's face is drawn from.
    enum Face: Equatable {
        case chosen(Picture)
        /// The user's picture on the Jellyfin server.
        case jellyfin(URL)
        case initial(String)
    }

    private static let prefix = "RemediaProfile-"
    private static var listed: [Picture]?

    /// Where the pictures are. A test's own bundle has none.
    static var bundle: Bundle = .main { didSet { listed = nil } }

    /// Every picture in the app, in the order of their files' names.
    static var all: [Picture] {
        if let listed { return listed }
        let found = (bundle.urls(forResourcesWithExtension: "png", subdirectory: nil) ?? [])
            .filter { $0.lastPathComponent.hasPrefix(prefix) }
            .map { Picture(name: String($0.deletingPathExtension().lastPathComponent.dropFirst(prefix.count)), url: $0) }
            .sorted { $0.name < $1.name }
        listed = found
        return found
    }

    static func picture(named name: String?) -> Picture? {
        guard let name else { return nil }
        return all.first { $0.name == name }
    }

    /// The picture chosen for the user. With none, or one that is no longer in the app, the
    /// user's picture on the server, and with none there the user's initial.
    static func face(of profile: RemediaProfiles.Profile) -> Face {
        if let picture = picture(named: profile.picture) { return .chosen(picture) }
        if let url = jellyfin(of: profile) { return .jellyfin(url) }
        return .initial(String(profile.account.userName.prefix(1)).uppercased())
    }

    /// The picture of whoever is watching, for the sidebar: its top row and, closed, the disc its
    /// open page's glyph stood in, so the closed sidebar says whose profile is on without being
    /// opened. nil: nobody is watching, and the sidebar shows the open page's glyph, as before.
    static var watching: URL? {
        guard let id = JellyfinSession.account?.userID, let profile = RemediaProfiles.all.first(where: { $0.id == id }) else { return nil }
        switch face(of: profile) {
        case .chosen(let picture): return picture.url
        case .jellyfin(let url): return url
        case .initial: return drawing(of: profile)
        }
    }

    /// A user with no picture is an initial on two colours, which `RemediaProfileDisc` draws on
    /// Who's Watching. The sidebar draws a picture from a file or a server, so here that drawing
    /// is a file in the app's caches, made when it is not there. It is named for what it shows
    /// and nothing else, the initial and the colours' hue: it names no user, and two users who
    /// look alike share it. nil: it could not be written, and the sidebar keeps its glyph.
    /// ponytail: a file that is there is never drawn again. Give it another name when the disc's look changes.
    /// ponytail: a drawing that cannot be written (a full disk) is drawn and tried again each time the sidebar asks. Remember the failure if that ever shows as a slow sidebar.
    private static func drawing(of profile: RemediaProfiles.Profile) -> URL? {
        let name = profile.account.userName
        var hue: CGFloat = 0
        RemediaProfileDisc.colours(for: name)[0].getHue(&hue, saturation: nil, brightness: nil, alpha: nil)
        let initial = name.prefix(1).uppercased().unicodeScalars.map { String($0.value, radix: 16) }.joined(separator: "_")
        guard let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else { return nil }
        let file = caches.appendingPathComponent("RemediaInitial-\(initial)-\(Int((hue * 360).rounded())).png")
        if !FileManager.default.fileExists(atPath: file.path) {
            let disc = RemediaProfileDisc(size: 200)
            disc.show(profile)
            let drawn = UIGraphicsImageRenderer(bounds: disc.bounds).image { disc.layer.render(in: $0.cgContext) }
            guard (try? drawn.pngData()?.write(to: file, options: .atomic)) != nil else { return nil }
        }
        return file
    }

    /// The picture chosen for `userID` is set on the Jellyfin server too, where that is still to
    /// be done: after a choice, and again each time the servers are read, for a picture the
    /// server gave no answer for.
    @discardableResult
    static func send(for userID: String) async -> RemediaProfiles.PictureSent {
        await RemediaProfiles.sendPicture(for: userID) { name in
            guard let picture = picture(named: name) else { return nil }
            // Made off the main thread: the selector is closing as this runs.
            return await Task.detached { png(of: picture) }.value
        }
    }

    /// A picture as a PNG that any software reads, which is what a server is sent. Not the app's
    /// own file: Xcode rewrites a built app's PNG files into Apple's kind (a "CgBI" chunk first,
    /// measured in a built app), which Apple's software reads and a Jellyfin server's does not.
    /// It is ImageIO's own writer that writes it: the same pixels as `UIImage.pngData()` gives, in
    /// a file a fifth smaller (measured on every picture). That is what brings each under the
    /// 1 MiB that a proxy in front of a server takes unless it is told otherwise (nginx).
    /// ponytail: the largest is under it by a hundredth. A picture that comes out larger is answered 413 behind such a proxy, and the choice stays on the Apple TV: give that picture fewer pixels.
    nonisolated static func png(of picture: Picture) -> Data? {
        let written = NSMutableData()
        guard let source = CGImageSourceCreateWithURL(picture.url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
              let file = CGImageDestinationCreateWithData(written, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(file, image, nil)
        return CGImageDestinationFinalize(file) ? written as Data : nil
    }

    /// The user's picture on the Jellyfin server, which needs no token. nil: the user has none.
    private static func jellyfin(of profile: RemediaProfiles.Profile) -> URL? {
        guard let tag = profile.pictureTag,
              var parts = URLComponents(url: profile.account.serverURL.appendingPathComponent("Users/\(profile.id)/Images/Primary"),
                                        resolvingAgainstBaseURL: false) else { return nil }
        parts.queryItems = [URLQueryItem(name: "tag", value: tag), URLQueryItem(name: "maxWidth", value: "600"),
                            URLQueryItem(name: "quality", value: "90")]
        return parts.url
    }
}
