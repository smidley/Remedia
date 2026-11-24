// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2025-2026 Bain Gurley

//
//  RemediaLink.swift
//  Remedia
//
//  The one definition of a `remedia://` deep link. Compiled into the app AND
//  the Top Shelf extension, so the builder and the parser cannot drift.
//

import Foundation

nonisolated struct RemediaLink: Equatable, Sendable {
    enum Action: String, Sendable {
        case play      // start playback at the resume point, or at `offset` (ms)
        case detail    // open the item's detail
    }

    static let scheme = "remedia"

    let action: Action
    let ratingKey: String
    /// The server the item was cached from: the provider the link is opened on.
    /// A link that names no server the app knows is not opened.
    var server: String?
    /// Explicit playback start in seconds. Only play links carry an offset.
    let startOffset: TimeInterval?

    init(_ action: Action, ratingKey: String, server: String? = nil,
         startOffset: TimeInterval? = nil) {
        self.action = action
        self.ratingKey = ratingKey
        self.server = server
        if action == .play, let startOffset, startOffset.isFinite, startOffset >= 0 {
            self.startOffset = startOffset
        } else {
            self.startOffset = nil
        }
    }

    /// Parses `remedia://<action>?ratingKey=<key>` and `remedia://<action>/<key>`.
    /// The path form exists for senders that drop the query string (the Apple TV
    /// Companion channel). A query ratingKey wins when both are present.
    init?(url: URL) {
        guard url.scheme == Self.scheme,
              let action = url.host.flatMap(Action.init(rawValue:)),
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        let items = components.queryItems ?? []
        let segments = components.path.split(separator: "/", omittingEmptySubsequences: true)
        let fromPath = segments.count == 1 ? String(segments[0]).removingPercentEncoding : nil
        let fromQuery = items.first(where: { $0.name == "ratingKey" })?.value
        guard let ratingKey = [fromQuery, fromPath].compactMap({ $0 }).first(where: { !$0.isEmpty })
        else { return nil }
        // The offset is in whole milliseconds. A malformed offset is dropped, not the link.
        let milliseconds = items.first(where: { $0.name == "offset" })?.value.flatMap { Int64($0) }
        self.init(action, ratingKey: ratingKey,
                  server: items.first(where: { $0.name == "server" })?.value,
                  startOffset: milliseconds.map { TimeInterval($0) / 1000 })
    }

    var url: URL? {
        var components = URLComponents()
        components.scheme = Self.scheme
        components.host = action.rawValue
        components.queryItems = [URLQueryItem(name: "ratingKey", value: ratingKey)]
        if let server { components.queryItems?.append(URLQueryItem(name: "server", value: server)) }
        if let startOffset, let milliseconds = Int64(exactly: (startOffset * 1000).rounded()) {
            components.queryItems?.append(URLQueryItem(name: "offset", value: String(milliseconds)))
        }
        return components.url
    }
}
