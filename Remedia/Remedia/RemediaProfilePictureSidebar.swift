// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaProfilePictureSidebar.swift
//  Remedia
//
//  The Apple TV sidebar's picture of whoever is watching: a chosen picture, the server's, or the
//  user's initial drawn by `RemediaProfileDisc` into a file the sidebar can load.
//

import UIKit

extension RemediaProfilePictures {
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
}
