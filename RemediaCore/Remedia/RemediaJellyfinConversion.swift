// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaJellyfinConversion.swift
//  Remedia
//
//  What a Jellyfin server is asked for once a title would not play as it is. The request as
//  `JellyfinProvider` builds it lets the server copy the picture and the sound into MPEG-TS
//  segments. Apple's player shows no picture for HEVC in MPEG-TS. And when the sound is what the
//  Apple TV refused (AAC with six channels and a program config element, as in a real episode on
//  2026-11-10), the copy is refused again in MP4 segments, with the same error.
//
//  Measured on 2026-11-11 against a Jellyfin 12.4 server, with Apple's player on a Mac:
//    MPEG-TS, sound copied (the provider's own)  sound, no picture
//    MPEG-TS, sound made again                   sound, no picture
//    MP4, sound copied                           refused (-11829 over -12848)
//    MP4, sound made again                       picture and sound
//

import Foundation

extension JFPlaybackInfoRequest {
    /// The request as `JellyfinProvider` builds it, or the one above when direct play is off
    /// (`forced`) and nothing caps the quality: that is the conversion the player goes to after a
    /// failed start. The server still copies the picture when it can, so a 4K file costs it little
    /// and keeps its HDR; the sound becomes AAC, and Dolby sound is lost on this path.
    ///
    /// A capped conversion keeps the request as built: the server makes the picture again as H.264
    /// there, which shows in MPEG-TS, and the refused kind of sound plays when copied into MPEG-TS.
    func remediaConversion(forced: Bool, cap: Int?) -> Self {
        guard forced, cap == nil else { return self }
        var request = self
        request.allowAudioStreamCopy = false
        for index in request.deviceProfile.transcodingProfiles.indices {
            request.deviceProfile.transcodingProfiles[index].container = "mp4"
        }
        return request
    }
}
