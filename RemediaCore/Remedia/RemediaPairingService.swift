// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaPairingService.swift
//  Remedia
//
//  The three requests an Apple TV makes of the pairing service: open a code, take what was sent
//  to it, close it. Every answer is checked before it is believed: a captive portal's page, a
//  rate limit or a body that is not the service's reads as "unavailable", never as a result.
//

import Foundation

nonisolated struct RemediaPairingService: Sendable {
    enum Failure: Error, Equatable {
        /// take, close: the code is no code any more (404).
        case gone
        /// open: the id is somebody else's (409).
        case taken
        /// Anything else. The text is for the log: an error's domain and code, "HTTP 429", or "not the service's answer".
        case unavailable(String)
    }

    struct Times: Equatable, Sendable {
        let now: Int
        let expires: Int
    }

    struct Taken: Equatable, Sendable {
        let times: Times
        let count: Int
        /// What was sent, when `count` is above `have`: its bytes, or empty when it is not base64.
        let package: Data?
    }

    let site: URL
    let transport: JellyfinClient.Transport

    init(site: URL = RemediaPairing.site, transport: @escaping JellyfinClient.Transport) {
        self.site = site
        self.transport = transport
    }

    /// The real service, or a walk's own; in a test run with no walk's service it refuses.
    static var live: RemediaPairingService {
        let walk = RemediaPairing.walkSite
        return RemediaPairingService(site: walk ?? RemediaPairing.site) { request in
            if walk == nil, RemediaCloud.isTestRun {
                throw Failure.unavailable("not asked in a test run")
            }
            return try await BoundedDownload.data(for: request, limit: 65_536, configuration: .ephemeral)
        }
    }

    func open(_ code: RemediaPairing.Code) async throws -> Times {
        let (times, _) = try await send("open", ["id": code.id, "proof": code.proof, "key": code.publicKeyHex], expecting: 201)
        return times
    }

    func take(_ code: RemediaPairing.Code, have: Int) async throws -> Taken {
        let (times, object) = try await send("take", ["id": code.id, "secret": code.secretText, "have": have], expecting: 200)
        guard let count = object["count"] as? Int else { throw Failure.unavailable("not the service's answer") }
        var package: Data?
        if let text = object["package"] as? String, count > have {
            package = Data(base64Encoded: text) ?? Data()
        }
        return Taken(times: times, count: count, package: package)
    }

    func close(_ code: RemediaPairing.Code) async throws {
        _ = try await send("close", ["id": code.id, "secret": code.secretText], expecting: 200)
    }

    private func send(_ name: String, _ fields: [String: Any], expecting status: Int) async throws -> (Times, [String: Any]) {
        var request = URLRequest(url: site.appendingPathComponent("api/\(name)"))
        request.httpMethod = "POST"
        request.timeoutInterval = 15
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: fields.merging(["v": RemediaPairing.version]) { a, _ in a })
        let data: Data, response: URLResponse
        do {
            (data, response) = try await transport(request)
        } catch let failure as Failure {
            throw failure
        } catch {
            let e = error as NSError
            throw Failure.unavailable("\(e.domain) \(e.code)")
        }
        guard let http = response as? HTTPURLResponse else { throw Failure.unavailable("not the service's answer") }
        // A 404 or a 409 counts only when the body is the service's own: anything else in front of it can say them too.
        let said = ((try? JSONSerialization.jsonObject(with: data)) as? [String: Any])?["error"] as? String
        if http.statusCode == 404, name != "open", said == "unavailable" { throw Failure.gone }
        if http.statusCode == 409, name == "open", said == "taken" { throw Failure.taken }
        guard http.statusCode == status else { throw Failure.unavailable("HTTP \(http.statusCode)") }
        guard let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let now = object["now"] as? Int, let expires = object["expires"] as? Int else {
            throw Failure.unavailable("not the service's answer")
        }
        return (Times(now: now, expires: expires), object)
    }
}

nonisolated extension RemediaPairing {
    /// A walk's own service on this machine, in a debug build: REMEDIA_PAIRING_SITE, when its host is 127.0.0.1.
    static var walkSite: URL? {
        #if DEBUG
        guard let text = ProcessInfo.processInfo.environment["REMEDIA_PAIRING_SITE"],
              let url = URL(string: text), url.host == "127.0.0.1" else { return nil }
        return url
        #else
        return nil
        #endif
    }
}
