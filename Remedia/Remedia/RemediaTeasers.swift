// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaTeasers.swift
//  Remedia
//
//  Whether a title's clips, its trailer and its theme videos, play by themselves, in each of the two
//  places they do: two switches in Settings, Appearance, one for each place, both on unless
//  switched off.
//
//  Each switch is read where its place's theme player asks whether a clip may play: a top picture's
//  preview (`RemediaHeroPreview`), a title's own page's, and the player a theme-video view makes for
//  itself (`ThemeVideoBackdropView`: a season's page, an episode's). Off, no clip plays there and the
//  server is asked for none. tvOS's own setting still decides first.
//

import Foundation

enum RemediaTeasers {
    /// The switches. The Apple TV's, not a user's, and not carried by iCloud.
    nonisolated static let heroRotationKey = "remediaHeroRotationTeasers"
    nonisolated static let backdropKey = "remediaBackdropTeasers"

    /// Settings, Appearance, Hero Rotation: the clips of the title a top picture rests on.
    static var inHeroRotation: Bool {
        get { UserDefaults.standard.object(forKey: heroRotationKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: heroRotationKey) }
    }

    /// Settings, Appearance, Backdrop: the clips behind a title's own page.
    static var inBackdrop: Bool {
        get { UserDefaults.standard.object(forKey: backdropKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: backdropKey) }
    }
}
