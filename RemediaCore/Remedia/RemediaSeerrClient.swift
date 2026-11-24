// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaSeerrClient.swift
//  Remedia
//
//  Transport for one Seerr server: the cookies it sets, the header it wants on a write when
//  its CSRF protection is on, JSON both ways, and the sign-in. A Jellyfin user signs in to
//  Seerr with a Quick Connect code. The app holds that user's Jellyfin sign-in, so it approves
//  the code itself and nobody types a password. Seerr got that sign-in in 3.4.0: an older one
//  takes the user's Jellyfin password. Measured on Seerr 3.5.2 and 3.3.0 beside a Jellyfin
//  12.4.0.
//

import Foundation

nonisolated enum RemediaSeerrError: Error, Equatable {
    case unreachable
    case untrustedCertificate
    /// The address answers, but not as a Seerr server.
    case notSeerr
    /// Seerr's own setup is not finished.
    case notSetUp
    /// Seerr is linked to another kind of media server.
    case notJellyfin
    /// Seerr's admin has switched Jellyfin sign-in off.
    case signInOff
    /// Seerr's Jellyfin server is not the one the app is signed in to.
    case otherJellyfin
    /// The Jellyfin server could not be asked, and Seerr signs a user in through it.
    case jellyfinUnreachable
    /// Seerr can only be given the password: Quick Connect is off on Jellyfin, or this Seerr is
    /// older than 3.4.0 and has none.
    case needsPassword
    case wrongPassword
    /// Seerr turned down a sign-in, or a request from a session that is alive.
    case refused
    /// There is no session, and none could be made. From a sign-in: Jellyfin no longer takes the
    /// sign-in the app holds.
    case signedOut
    case failed(status: Int)
}

/// What the client needs of the Jellyfin sign-in. The token stays behind the closures: it is
/// sent to the Jellyfin server and nowhere else.
nonisolated struct RemediaSeerrJellyfin: Sendable {
    let userName: String
    /// Approves a Quick Connect code as the signed-in user. Jellyfin answers `unauthorized`
    /// when Quick Connect is off and `notFound` to a code it did not give.
    let approve: @Sendable (_ code: String) async throws -> Void
    /// Whether Quick Connect is on at the Jellyfin server. Throws when Jellyfin cannot be asked.
    let quickConnectIsOn: @Sendable () async throws -> Bool
}

nonisolated struct RemediaSeerrUser: Decodable, Sendable, Equatable {
    let id: Int
    let displayName: String?
    let jellyfinUsername: String?
    /// Seerr's permissions for the user, a bit mask. nil when Seerr does not say.
    var permissions: Int?
}

actor RemediaSeerrClient {
    /// No shared cookie store: the cookies are this client's, kept where `save` puts them.
    static let defaultTransport: JellyfinClient.Transport = {
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.httpCookieStorage = nil
        config.timeoutIntervalForRequest = 30
        let session = URLSession(configuration: config)
        return { try await session.data(for: $0) }
    }()

    nonisolated let baseURL: URL
    private(set) var cookies: [String: String]
    private let jellyfin: RemediaSeerrJellyfin
    private let transport: JellyfinClient.Transport
    private let save: @Sendable ([String: String]) async -> Void
    /// The sign-in shared by the requests that found the session dead together.
    private var renewal: Task<RemediaSeerrUser, Error>?
    /// How many times this client has signed in. An answer can come back after another request
    /// has signed in again: it was asked with the cookie from before, and says nothing of the
    /// new session.
    private var signIns = 0
    /// Signed out is signed out: a client told so asks Seerr nothing more.
    private var isSignedOut = false

    /// `save` is handed the cookies when one that matters has changed, and an empty dictionary
    /// when the session is over.
    init(baseURL: URL, cookies: [String: String] = [:], jellyfin: RemediaSeerrJellyfin,
         transport: @escaping JellyfinClient.Transport = RemediaSeerrClient.defaultTransport,
         save: @escaping @Sendable ([String: String]) async -> Void = { _ in }) {
        self.baseURL = baseURL
        self.cookies = cookies
        self.jellyfin = jellyfin
        self.transport = transport
        self.save = save
    }

    // MARK: - Sign-in

    /// The address is a Seerr server that is set up, linked to Jellyfin, and lets a Jellyfin
    /// user sign in. Needs no sign-in.
    func check() async throws {
        let (status, data) = try await send("GET", "settings/public")
        guard (200...299).contains(status), let settings = try? JSONDecoder().decode(PublicSettings.self, from: data),
              let initialized = settings.initialized else { throw RemediaSeerrError.notSeerr }
        guard initialized else { throw RemediaSeerrError.notSetUp }
        guard settings.mediaServerType == Self.jellyfinServerType else { throw RemediaSeerrError.notJellyfin }
        // Seerr 3.5.2 lets a Quick Connect through with this switch off. The switch is its
        // admin's word, so the app does not go round it.
        guard settings.mediaServerLogin != false else { throw RemediaSeerrError.signInOff }
    }

    /// Signs in as the Jellyfin user: with a Quick Connect code the Jellyfin side approves, or
    /// with the user's Jellyfin password when one is given.
    func signIn(password: String? = nil) async throws -> RemediaSeerrUser {
        if let password {
            let (status, data) = try await send("POST", "auth/jellyfin", body: Password(username: jellyfin.userName, password: password))
            return signedIn(try user(status, data, unauthorized: .wrongPassword))
        }
        let (started, startedData) = try await send("POST", "auth/jellyfin/quickconnect/initiate")
        guard (200...299).contains(started), let quickConnect = try? JSONDecoder().decode(QuickConnect.self, from: startedData) else {
            // A Seerr older than 3.4.0 has no Quick Connect sign-in, and answers 404. To one it
            // cannot start, Seerr answers 500 whatever the cause, and Jellyfin knows whether it
            // is switched off. Those are the two cases a password gets past.
            if started != 404, try await quickConnectIsOn() { throw RemediaSeerrError.failed(status: started) }
            throw RemediaSeerrError.needsPassword
        }
        do {
            try await jellyfin.approve(quickConnect.code)
        } catch MediaProviderError.unauthorized {
            // Jellyfin's answer with Quick Connect off, and to a sign-in it no longer takes.
            if try await quickConnectIsOn() { throw RemediaSeerrError.signedOut }
            throw RemediaSeerrError.needsPassword
        } catch MediaProviderError.notFound {
            throw RemediaSeerrError.otherJellyfin
        } catch {
            throw RemediaSeerrError.jellyfinUnreachable
        }
        let (status, data) = try await send("POST", "auth/jellyfin/quickconnect/authenticate", body: Secret(secret: quickConnect.secret))
        return signedIn(try user(status, data, unauthorized: .refused))
    }

    /// Jellyfin's word on Quick Connect. No answer is not "off": it asks for no password, and
    /// ends no session.
    private func quickConnectIsOn() async throws -> Bool {
        do {
            return try await jellyfin.quickConnectIsOn()
        } catch {
            throw RemediaSeerrError.jellyfinUnreachable
        }
    }

    private func signedIn(_ user: RemediaSeerrUser) -> RemediaSeerrUser {
        signIns += 1
        return user
    }

    /// Ends the session at Seerr, and here whether or not Seerr could be told.
    func signOut() async {
        isSignedOut = true
        _ = try? await send("POST", "auth/logout")
        await forget()
    }

    // MARK: - Requests

    func get<T: Decodable & Sendable>(_ path: String, _ query: [URLQueryItem] = []) async throws -> T {
        try await request("GET", path, query: query, body: nil)
    }

    func post<T: Decodable & Sendable>(_ path: String, body: (any Encodable & Sendable)? = nil) async throws -> T {
        try await request("POST", path, query: [], body: body)
    }

    /// A request whose session has ended is sent once more, after one sign-in.
    private func request<T: Decodable & Sendable>(
        _ method: String, _ path: String, query: [URLQueryItem], body: (any Encodable & Sendable)?
    ) async throws -> T {
        guard !isSignedOut else { throw RemediaSeerrError.signedOut }
        let asked = signIns
        do {
            return try await answer(method, path, query: query, body: body)
        } catch RemediaSeerrError.signedOut {
            try await renew(unlessSignedInSince: asked)
        } catch RemediaSeerrError.refused {
            // Seerr answers 403 to a dead cookie, and to a live one that may not do this. Only
            // the cookie this request was asked with can be asked about.
            if signIns == asked {
                guard let me = try? await send("GET", "auth/me"), !(200...299).contains(me.status) else {
                    throw RemediaSeerrError.refused
                }
                try await renew(unlessSignedInSince: asked)
            }
        }
        return try await answer(method, path, query: query, body: body)
    }

    private func answer<T: Decodable & Sendable>(
        _ method: String, _ path: String, query: [URLQueryItem], body: (any Encodable & Sendable)?
    ) async throws -> T {
        let (status, data) = try await send(method, path, query: query, body: body)
        switch status {
        case 200...299:
            guard let decoded = try? JSONDecoder().decode(T.self, from: data) else { throw RemediaSeerrError.failed(status: status) }
            return decoded
        case 401: throw RemediaSeerrError.signedOut
        case 403: throw RemediaSeerrError.refused
        default: throw RemediaSeerrError.failed(status: status)
        }
    }

    /// Signs in again, once for every request waiting on it, unless a sign-in has finished
    /// since the request was asked. A sign-in that was turned down ends the session. One that
    /// failed in passing (nobody there, a 502, Jellyfin not answering) leaves it be.
    private func renew(unlessSignedInSince asked: Int) async throws {
        guard signIns == asked else { return }
        let shared: Task<RemediaSeerrUser, Error>
        if let renewal {
            shared = renewal
        } else {
            // The task clears itself: a waiter that cleared it could clear a newer one.
            shared = Task {
                defer { self.renewal = nil }
                return try await self.signIn()
            }
            renewal = shared
        }
        do {
            _ = try await shared.value
        } catch let error as RemediaSeerrError where Self.endsTheSession.contains(error) {
            await forget()
            throw RemediaSeerrError.signedOut
        }
    }

    private func forget() async {
        cookies = [:]
        await save([:])
    }

    // MARK: - Transport

    /// What a query may hold as it is: letters, digits and four marks.
    private static let bare = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")

    /// A query's name or value as Seerr takes it. Measured on 3.5.2: it answers 400 to a search
    /// unless every reserved character is percent-encoded. A `+` for a space, and a bare `'`,
    /// `!`, `(`, `)` or `*`, which Foundation leaves as they are, are each refused.
    private static func encoded(_ text: String) -> String {
        text.addingPercentEncoding(withAllowedCharacters: bare) ?? text
    }

    /// One request with the cookies Seerr set, and its answer whatever the status.
    private func send(
        _ method: String, _ path: String, query: [URLQueryItem] = [], body: (any Encodable & Sendable)? = nil
    ) async throws -> (status: Int, data: Data) {
        var url = baseURL.appending(path: "api/v1/" + path)
        if !query.isEmpty, var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) {
            parts.percentEncodedQuery = query.map { "\(Self.encoded($0.name))=\(Self.encoded($0.value ?? ""))" }.joined(separator: "&")
            url = parts.url ?? url
        }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if !cookies.isEmpty {
            let header = cookies.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: "; ")
            request.setValue(header, forHTTPHeaderField: "Cookie")
        }
        if method != "GET", let token = cookies[Self.csrfCookie] {
            request.setValue(token, forHTTPHeaderField: "X-XSRF-TOKEN")
        }
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONEncoder().encode(body)
        }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await transport(request)
        } catch let error as URLError where Self.certificateFailures.contains(error.code) {
            throw RemediaSeerrError.untrustedCertificate
        } catch let error as URLError where error.code != .cancelled {
            throw RemediaSeerrError.unreachable
        }
        guard let http = response as? HTTPURLResponse else { throw RemediaSeerrError.unreachable }
        await keep(cookiesSetBy: http)
        return (http.statusCode, data)
    }

    /// Seerr's cookies are kept as it wrote them: the session's value is URL-encoded, and goes
    /// back that way. They are read by hand because Foundation's reader drops a cookie marked
    /// Secure that came over plain http, as Seerr's CSRF cookies are on a home network. With
    /// CSRF protection on, the token changes with every answer and any of them stays good, so a
    /// new token alone is not worth a save.
    private func keep(cookiesSetBy response: HTTPURLResponse) async {
        guard let header = response.value(forHTTPHeaderField: "Set-Cookie") else { return }
        let before = cookies
        // Several Set-Cookie headers arrive joined by commas, and an Expires date has a comma of
        // its own. A new cookie starts only where a name and "=" follow the comma.
        for cookie in header.split(separator: #/,(?=\s*[^;,=\s]+=)/#) {
            let pair = cookie.prefix { $0 != ";" }.trimmingCharacters(in: .whitespaces)
            guard let equals = pair.firstIndex(of: "=") else { continue }
            let value = String(pair[pair.index(after: equals)...])
            cookies[String(pair[..<equals])] = value.isEmpty ? nil : value
        }
        let lasting: ([String: String]) -> [String: String] = { $0.filter { $0.key != Self.csrfCookie } }
        if lasting(cookies) != lasting(before) || (before[Self.csrfCookie] == nil && cookies[Self.csrfCookie] != nil) {
            await save(cookies)
        }
    }

    private func user(_ status: Int, _ data: Data, unauthorized: RemediaSeerrError) throws -> RemediaSeerrUser {
        switch status {
        case 200...299:
            guard let user = try? JSONDecoder().decode(RemediaSeerrUser.self, from: data) else {
                throw RemediaSeerrError.failed(status: status)
            }
            return user
        case 401: throw unauthorized
        case 403: throw RemediaSeerrError.refused
        default: throw RemediaSeerrError.failed(status: status)
        }
    }

    /// `mediaServerType` in Seerr's public settings when it is linked to Jellyfin.
    private static let jellyfinServerType = 2
    private static let csrfCookie = "XSRF-TOKEN"
    private static let endsTheSession: [RemediaSeerrError] = [.needsPassword, .wrongPassword, .refused, .otherJellyfin, .signedOut]
    private static let certificateFailures: Set<URLError.Code> = [
        .serverCertificateUntrusted, .serverCertificateHasUnknownRoot,
        .serverCertificateHasBadDate, .serverCertificateNotYetValid,
    ]

    private nonisolated struct PublicSettings: Decodable {
        let initialized: Bool?
        let mediaServerType: Int?
        /// Seerr's "Enable Jellyfin Sign-In". An older Seerr may not say.
        let mediaServerLogin: Bool?
    }

    private nonisolated struct QuickConnect: Decodable {
        let code: String
        let secret: String
    }

    private nonisolated struct Secret: Encodable, Sendable {
        let secret: String
    }

    private nonisolated struct Password: Encodable, Sendable {
        let username: String
        let password: String
    }
}
