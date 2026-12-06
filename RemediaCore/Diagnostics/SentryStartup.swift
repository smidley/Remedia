// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2025-2026 Bain Gurley

//
//  SentryStartup.swift
//  RemediaCore
//
//  The one Sentry configuration for both apps: the tracesSampler and the
//  beforeSend credential scrubbing must hold on each. Callers own deferral and
//  DEBUG gating.
//

import Sentry

public enum SentryStartup {
    /// Which app sent the event (both report into one project). Passed in by the
    /// caller: no `#if os` here, and `UIDevice.systemName` splits iPads across
    /// "iOS" and "iPadOS". `macOS` is the iOS app running on a Mac (Designed for
    /// iPad), so Mac-only runtime failures can be told apart from iPad ones.
    public enum Platform: String {
        case tvOS
        case iOS
        case macOS
        case visionOS
    }

    // Remedia: the gate every app asks before it starts Sentry.
    /// Whether a DSN names a real project. Empty, the template's placeholder and
    /// anything that is no https or http address with a key start nothing, so a
    /// build made from the template sends no crash reports.
    nonisolated static func isConfigured(_ dsn: String) -> Bool {
        guard let url = URL(string: dsn.trimmingCharacters(in: .whitespaces)),
              ["https", "http"].contains(url.scheme?.lowercased() ?? ""),
              url.host?.isEmpty == false,
              url.user?.isEmpty == false
        else { return false }
        return true
    }

    /// MUST be main-actor isolated: `SentrySDK.start` builds the SDK's
    /// dependency container, which reads `UIApplication.applicationState` and
    /// installs swizzling plus session / app-hang tracking. Called off the main
    /// actor it trips the Main Thread Checker on every launch.
    @MainActor
    /// `configure` sets options that only exist on the caller's platform.
    public static func start(platform: Platform, configure: @escaping (Options) -> Void = { _ in }) {
        SentrySDK.start { options in
            options.dsn = Secrets.sentryDSN
            options.debug = false
            // Initial scope, so startup events carry the tag. It tags without
            // splitting grouping: a shared-code crash stays one issue.
            options.initialScope = { scope in
                scope.setTag(value: platform.rawValue, key: "platform")
                return scope
            }
            // Measured transactions at 1.0, everything else at 0.05. Swizzling
            // emits a transaction per view appearance and request, and a full
            // quota makes Sentry drop spans server-side, biasing the named ones.
            options.tracesSampler = { context in
                ["live.join", "live.av"].contains(context.transactionContext.name)
                    ? NSNumber(value: 1.0)
                    : NSNumber(value: 0.05)
            }
            // Only consulted if the sampler ever returns nil.
            options.tracesSampleRate = 0.05
            options.attachStacktrace = true
            options.enableAutoSessionTracking = true
            // Off: it files every 5xx from any host (IPTV proxies, picons) as an
            // error, which once took a quarter of the error quota. Our own
            // request paths log what they need.
            options.enableCaptureFailedRequests = false
            options.enableSwizzling = true
            options.beforeSendSpan = { SentryEventRedaction.redact($0) }
            // Default is every host: no trace headers to Jellyfin or IPTV servers.
            options.tracePropagationTargets = []
            // Logs skip beforeSend, so they get their own scrub.
            options.enableLogs = true
            options.beforeSendLog = { SentryEventRedaction.redact($0) }
            // Every crumb, SDK-made ones (network, screens) included, also goes to the diagnostics log.
            // Remedia:
            // The crumb is scrubbed as an event is before Sentry keeps it.
            options.beforeBreadcrumb = { crumb in
                DiagLog.mirror(crumb)
                return SentryEventRedaction.redact(crumb)
            }
            // App Hang tracking (ANR Tracker V2 on tvOS, no toggle in 9.x).
            // <unknown> in-app frames mean missing dSYMs for that build.
            options.enableAppHangTracking = true
            options.appHangTimeoutInterval = 2
            configure(options)

            options.beforeSend = { event in
                // Two non-fatal hangs per launch; "Fatal App Hang" (watchdog kills) always goes.
                if event.exceptions?.first?.type?.hasPrefix("App Hang") == true,
                   !SentryBridge.admit("app-hang", limit: 2) {
                    return nil
                }
                // Drop cancelled URL request errors — these are normal when
                // navigating away. "CancellationError" is listed explicitly:
                // Swift's structured-concurrency error stringifies as
                // "CancellationError()", which matches neither "Code=-999"
                // nor the lowercase double-l "cancelled". This is a backstop;
                // the real fix is not raising the event.
                func isCancellationText(_ text: String) -> Bool {
                    text.contains("Code=-999")
                        || text.contains("cancelled")
                        || text.contains("CancellationError")
                }
                if let exceptions = event.exceptions,
                   exceptions.contains(where: { isCancellationText($0.value ?? "") }) {
                    return nil
                }
                if let message = event.message?.formatted,
                   message.contains("Code=-999")
                    || message.contains("CancellationError")
                    || (message.contains("NSURLErrorDomain") && message.contains("cancelled")) {
                    return nil
                }
                // Tokens and IPTV credentials ride in URL queries. This hook
                // covers SDK-built events and NSError URLs no call site can reach.
                return SentryEventRedaction.redact(event)
            }
        }
        SentryBridge.isActive = true
    }
}
