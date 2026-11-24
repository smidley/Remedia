// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2025-2026 Bain Gurley

//
//  MediaItemRef.swift
//  Remedia
//
//  Stable identity for any media item across the agnostic layer.
//  Hashable + Codable so it works as NavigationDestination value,
//  FocusMemory key, and cache key.
//

import Foundation

nonisolated struct MediaItemRef: Hashable, Codable, Sendable {
    /// Provider identifier: "jellyfin:<serverId>" or "tmdb".
    let providerID: String
    /// Provider-native item identifier (TMDB id / Jellyfin Guid).
    let itemID: String
}
