// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaThroughput.swift
//  Remedia
//
//  One measurement of the link to a server, kept for its ten minutes and shared by every title.
//
//  With quality on Auto, which is how a server reached by a name plays unless the user chose
//  otherwise (a reverse proxy, a Tailscale name), a title's start measures the link first: a
//  read of the file for up to two seconds. `ProviderPlayback.measure` reuses a measurement for
//  ten minutes, but only where one is handed on, which is inside one player (Up Next, a quality
//  change). Play hands none on, so every title pressed Play into a new measurement. The
//  measurement is of the link, not of the title, so it is kept here by server, where
//  `ProviderPlayback.measure` looks before it measures.
//
//  Kept while the app runs, and nothing of it is a user's or a secret: a server's scheme, host
//  and port, a rate and a time. The address's path and query, which hold the token, are not kept.
//

import Foundation
import os

nonisolated enum RemediaThroughput {
    /// How long a measurement stands: the ten minutes `ProviderPlayback.measure` reuses one for.
    static let life: TimeInterval = 600

    private static let kept = OSAllocatedUnfairLock(initialState: [String: (kbps: Int, at: Date)]())

    /// What a measurement is kept by: the kind of network the device is on, and the server's
    /// scheme, host and port. nil for an address with no host.
    // ponytail: by the kind of network (wifi, ethernet, cellular), not by the network itself. A
    // phone that moves from one Wi-Fi network to another plays by the old one's measurement for
    // what is left of ten minutes, until Auto steps down. Key by the path's gateway if that shows.
    static func link(to url: URL, over network: String = NetworkPathMonitor.shared.interfaceKind) -> String? {
        guard let host = url.host?.lowercased(), !host.isEmpty else { return nil }
        return "\(network)|\(url.scheme?.lowercased() ?? "")://\(host):\(url.port.map(String.init) ?? "")"
    }

    /// The measurement kept for `url`'s server, while it is younger than ten minutes.
    static func fresh(for url: URL?, now: Date = Date()) -> (kbps: Int, at: Date)? {
        guard let key = url.flatMap({ link(to: $0) }) else { return nil }
        return kept.withLock { $0[key] }.flatMap { now.timeIntervalSince($0.at) < life ? $0 : nil }
    }

    /// Keeps `measured` for `url`'s server, and hands it back.
    // ponytail: every measurement is kept, also one taken on a file far smaller than the 4 MiB the
    // measuring read asks for. Such a read is over in a moment, and what it measures is mostly how
    // long a request takes: a clip of a few hundred kilobytes can rate a fast link at 20 Mbit/s,
    // and a large title started inside the ten minutes then plays converted. Keep only a read that
    // ran its whole time or was offered the whole 4 MiB (the response says) if that shows.
    @discardableResult
    static func keep(_ measured: (kbps: Int, at: Date), for url: URL) -> (kbps: Int, at: Date) {
        if let key = link(to: url) { kept.withLock { $0[key] = measured } }
        return measured
    }
}
