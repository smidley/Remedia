// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2025-2026 Bain Gurley

//
//  TMDBConfig.swift
//  Remedia
//
//  Centralized configuration for TMDB proxy access.
//

import Foundation

nonisolated enum TMDBConfig {
    /// Proxy base URL (Cloudflare Worker) that forwards TMDB requests with caching.
    /// A placeholder that never resolves until this app has a Worker of its own: the
    /// Worker this code was written for checks App Attest and serves only its own app.
    static let proxyBaseURL = URL(string: "https://tmdb.backend.invalid")!

    /// Cache TTL for TMDB responses when stored locally (in seconds).
    static let localCacheTTL: TimeInterval = 60 * 60 * 24 * 30  // 30 days
}
