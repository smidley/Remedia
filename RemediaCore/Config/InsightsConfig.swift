// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2025-2026 Bain Gurley

//
//  InsightsConfig.swift
//  Remedia
//
//  Configuration for the Insights trivia read API (Cloudflare Worker + R2).
//

import Foundation

nonisolated enum InsightsConfig {
    /// Base URL of the insights-api Worker that serves trivia JSON from R2.
    /// A placeholder that never resolves until this app has a Worker of its own: the
    /// Worker this code was written for checks App Attest and serves only its own app.
    static let apiBaseURL = URL(string: "https://insights.backend.invalid")!

    /// In-memory cache TTL for a fetched title's trivia within a session.
    /// Trivia is immutable per generatedAt, so a session-length cache is safe.
    static let sessionCacheTTL: TimeInterval = 60 * 30
}
