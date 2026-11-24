// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaPlaylistRead.swift
//  Remedia
//
//  Reads what a server sends where a playlist is expected, and stops when it is not one.
//
//  Before a conversion plays, the player asks for its playlist to see that the server has begun.
//  Before, it read each answer whole, with no limit. On an Apple TV (2026-11-12, build 6) a
//  Jellyfin answered a conversion with the episode itself, 2.9 GB in one continuous stream: the
//  app took in what arrived, the system warned eight times that memory was low, and 25 seconds in
//  it closed the app. Why that server sends a file where a playlist was asked for is not yet
//  known. Whatever a server sends, the read is bounded here.
//

import Foundation

nonisolated enum RemediaPlaylistRead {
    /// The body is no playlist, and asking again will not make it one. `type` is what the server
    /// called it ("video/x-matroska"), for the log.
    struct NotAPlaylist: Error, Equatable {
        let type: String?
    }

    /// A playlist says `#EXTM3U` as it starts, and a server's error page is shorter than this. A
    /// body that reaches it without having said so is read no further.
    static let probe = 64 << 10
    /// No playlist comes near this: three hours in two-second segments, each with a long query,
    /// is about 5 MB.
    static let limit = 32 << 20

    /// The answer to `request`, whole when it is a playlist or is short. Throws `NotAPlaylist`
    /// for anything else, and drops the request there.
    /// Off the caller's actor: read from the main actor, each byte is a hop.
    /// `bytes` opens the request.
    @concurrent static func data(
        for request: URLRequest,
        bytes open: @Sendable (URLRequest) async throws -> (URLSession.AsyncBytes, URLResponse) = { try await URLSession.shared.bytes(for: $0) }
    ) async throws -> (Data, URLResponse) {
        let (bytes, response) = try await open(request)
        defer { bytes.task.cancel() }
        var body = Data()
        for try await byte in bytes {
            body.append(byte)
            let saidNothing = body.count == probe && body.range(of: marker) == nil
            if saidNothing || body.count > limit { throw NotAPlaylist(type: response.mimeType) }
        }
        return (body, response)
    }

    private static let marker = Data("#EXTM3U".utf8)
}
