// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2025-2026 Bain Gurley

import Foundation

/// Downloads a playlist or guide into memory, giving up past `limit` bytes.
/// Counted after URLSession's transparent decompression, so a gzip-encoded
/// body that inflates to gigabytes stops at the cap instead of the app.
nonisolated enum BoundedDownload {
    // Remedia: held to what an Apple TV can keep in memory beside the app. A playlist of 50,000 channels is
    // about 15 MB and a week's guide for 3,000 channels about 60 MB, inflated. ponytail: a source past these
    // is refused as too large; raise them if a real one is.
    static let playlistLimit = 64 << 20
    static let guideLimit = 128 << 20

    // Remedia: a login answers its own server only: the host and port the request was made to, never a server
    // a redirect led to. A plain login (Basic) goes over http only to a server at home, where it stays on the
    // home network; away from home it waits for https. Digest sends no password.
    static func answers(_ space: URLProtectionSpace, for url: URL) -> Bool {
        let method = space.authenticationMethod
        guard method == NSURLAuthenticationMethodHTTPBasic || method == NSURLAuthenticationMethodHTTPDigest,
              let host = url.host()?.lowercased(), host == space.host.lowercased()
                .trimmingCharacters(in: CharacterSet(charactersIn: "[]")),
              space.port == (url.port ?? (url.scheme?.lowercased() == "https" ? 443 : 80))
        else { return false }
        return method == NSURLAuthenticationMethodHTTPDigest || space.receivesCredentialSecurely
            || RemediaServerAddress.isAtHome(url)
    }

    // Remedia: a redirect to another scheme, host or port is handed no key or login of the source's.
    static func keepingKeysAtHome(_ next: URLRequest, from original: URL?) -> URLRequest {
        guard let original, let target = next.url, !sameServer(original, target) else { return next }
        var stripped = next
        for field in ["Authorization", "X-API-Key"] { stripped.setValue(nil, forHTTPHeaderField: field) }
        return stripped
    }

    private static func sameServer(_ one: URL, _ other: URL) -> Bool {
        func origin(_ url: URL) -> (String, String, Int) {
            let scheme = url.scheme?.lowercased() ?? ""
            return (scheme, url.host()?.lowercased() ?? "", url.port ?? (scheme == "https" ? 443 : 80))
        }
        return origin(one) == origin(other)
    }

    // Remedia: for a plain `session.data(for:delegate:)` that carries a key, the same rule as a bounded download.
    static let redirectGuard = RedirectGuard()

    final class RedirectGuard: NSObject, URLSessionTaskDelegate, Sendable {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
            completionHandler(BoundedDownload.keepingKeysAtHome(request, from: task.originalRequest?.url))
        }
    }

    struct TooLarge: LocalizedError {
        var errorDescription: String? { String(localized: "The download is too large.") }
    }

    /// `credential` answers a Basic or Digest challenge once; a refused login
    /// comes back as its status rather than a thrown error.
    static func data(for request: URLRequest, limit: Int,
                     configuration: URLSessionConfiguration = .default,
                     credential: URLCredential? = nil,
                     session shared: URLSession? = nil) async throws -> (Data, URLResponse) {  // Remedia: `session`
        let loader = Loader(limit: limit, credential: credential)
        // Remedia: a caller's own session (with no delegate of its own) keeps its connections from one download to
        // the next: the loader is then the task's delegate, and the session is the caller's to keep.
        let session = shared ?? URLSession(configuration: configuration, delegate: loader, delegateQueue: nil)
        defer { if shared == nil { session.finishTasksAndInvalidate() } }  // Remedia
        let task = session.dataTask(with: request)
        if shared != nil { task.delegate = loader }  // Remedia
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                loader.start(task, continuation: continuation)
            }
        } onCancel: {
            task.cancel()
        }
    }

    private final class Loader: NSObject, URLSessionDataDelegate, @unchecked Sendable {
        private let limit: Int
        private let credential: URLCredential?
        private let lock = NSLock()
        private var data = Data()
        private var tooLarge = false
        private var continuation: CheckedContinuation<(Data, URLResponse), Error>?

        init(limit: Int, credential: URLCredential?) {
            self.limit = limit
            self.credential = credential
        }

        func start(_ task: URLSessionDataTask, continuation: CheckedContinuation<(Data, URLResponse), Error>) {
            lock.withLock { self.continuation = continuation }
            task.resume()
        }

        func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                        completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
            if response.expectedContentLength > limit {
                lock.withLock { tooLarge = true }
                completionHandler(.cancel)
            } else {
                completionHandler(.allow)
            }
        }

        func urlSession(_ session: URLSession, task: URLSessionTask, didReceive challenge: URLAuthenticationChallenge,
                        completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
            // Remedia: answered only for the server the request was made to (`answers`).
            if let credential, challenge.previousFailureCount == 0, let asked = task.originalRequest?.url,
               BoundedDownload.answers(challenge.protectionSpace, for: asked) {
                completionHandler(.useCredential, credential)
            } else {
                completionHandler(.performDefaultHandling, nil)
            }
        }

        // Remedia: a redirect to another server is handed none of the source's keys.
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
            completionHandler(BoundedDownload.keepingKeysAtHome(request, from: task.originalRequest?.url))
        }

        func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive chunk: Data) {
            let over = lock.withLock {
                data.append(chunk)
                if data.count > limit { tooLarge = true }
                return tooLarge
            }
            if over { dataTask.cancel() }
        }

        func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
            let (continuation, body, tooLarge) = lock.withLock {
                defer { self.continuation = nil; data = Data() }
                return (self.continuation, data, self.tooLarge)
            }
            if tooLarge {
                continuation?.resume(throwing: TooLarge())
            } else if let error {
                continuation?.resume(throwing: error)
            } else if let response = task.response {
                continuation?.resume(returning: (body, response))
            } else {
                continuation?.resume(throwing: URLError(.badServerResponse))
            }
        }
    }
}
