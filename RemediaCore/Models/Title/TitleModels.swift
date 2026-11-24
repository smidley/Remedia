// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2025-2026 Bain Gurley

//
//  TitleModels.swift
//  Remedia
//
//  Original created by Bain Gurley on 4/19/24.
//

import Foundation

// MARK: - API Configuration

/// API constants: how the app names itself and its device to a server
enum ClientIdentity: Sendable {
    static let productName = "Remedia"

    /// Host-injected, defaulting to the tvOS app's values. The iOS app
    /// overrides both at launch (RemediaiOSApp.init), before any request is
    /// built. Injection rather than `#if os(...)` because shared code carries
    /// no platform conditionals (CLAUDE.md, Platform Boundary).
    static var deviceName = "Apple TV"
    static var platform = "tvOS"

    /// Per-install UUID generated on first launch and persisted in UserDefaults,
    /// sent to the server as the device's id (`DeviceId`).
    static let clientIdentifier: String = {
        let key = OldNames.deviceIDKey
        let defaults = UserDefaults.standard
        if let stored = defaults.string(forKey: key), !stored.isEmpty {
            return stored
        }
        let generated = UUID().uuidString
        defaults.set(generated, forKey: key)
        return generated
    }()
}

// MARK: - Media Item (Movie, Show, Episode, etc.)

nonisolated struct TitleMedia: Codable, Sendable {
    let id: Int
    let duration: Int?
    let bitrate: Int?
    let width: Int?
    let height: Int?
    let aspectRatio: Double?
    let audioChannels: Int?
    let audioCodec: String?
    let videoCodec: String?
    let videoResolution: String?
    let container: String?
    let videoFrameRate: String?
    let Part: [TitlePart]?
}

nonisolated struct TitlePart: Codable, Sendable {
    let id: Int
    let key: String?            // nil on the provider display shim
    let duration: Int?
    let file: String?
    let size: Int?
    let container: String?
    let Stream: [TitleStream]?
}

nonisolated struct TitleChapter: Codable, Sendable {
    let id: Int?
    let tag: String?              // Chapter name (e.g., "Chapter 1", "Opening")
    let index: Int?               // Chapter sequence number
    let startTimeOffset: Int?     // Start time in milliseconds
    let endTimeOffset: Int?       // End time in milliseconds
    let thumb: String?            // Chapter thumbnail path (e.g., "/library/media/202357/chapterImages/1")
}
