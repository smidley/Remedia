// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaLiveTVTransportTests.swift
//  Remedia
//
//  How a Live TV source's login travels: the scheme an address typed with none is given, which
//  host a login answers, what a redirect to another server is handed, and how much a playlist
//  may be. The servers are stand-ins on this Mac's loopback address and nothing else is asked.
//

import Network
import XCTest
@testable import Remedia

@MainActor
final class RemediaLiveTVTransportTests: XCTestCase {

    // MARK: An address typed with no scheme

    func test_aDispatcharrOrTvheadendAddressAwayFromHome_typedWithNoScheme_isHttps() throws {
        let connector = LiveTVSourceConnector()
        let own = try connector.serverRequest(address: "tv.example.com:9191", username: "", password: "",
                                              channelProfile: "")
        XCTAssertEqual(own.baseURL.scheme, "https")
        let tvh = try connector.tvheadendRequest(address: "tv.example.com:9981", username: "", password: "")
        XCTAssertEqual(tvh.account.server.scheme, "https")
    }

    func test_anAddressAtHome_orTypedWithHttp_staysHttp() throws {
        let connector = LiveTVSourceConnector()
        XCTAssertEqual(try connector.serverRequest(address: "192.168.1.100:9191", username: "", password: "",
                                                   channelProfile: "").baseURL.scheme, "http")
        XCTAssertEqual(try connector.serverRequest(address: "http://tv.example.com:9191", username: "", password: "",
                                                   channelProfile: "").baseURL.scheme, "http")
        XCTAssertEqual(try connector.tvheadendRequest(address: "192.168.1.100:9981", username: "", password: "")
            .account.server.scheme, "http")
        let pasted = try connector.tvheadendRequest(address: "http://u:p@tv.example.com:9981", username: "", password: "")
        XCTAssertEqual(pasted.account.server.scheme, "http")
        XCTAssertEqual(pasted.account.username, "u")
    }

    // MARK: A login answers its own server

    func test_aLoginIsNotHandedToAnotherServer_thatARedirectLeadsTo() async throws {
        let elsewhere = try StandIn { _ in .challenge }
        defer { elsewhere.stop() }
        let source = try StandIn { _ in .redirect(to: "\(elsewhere.address)/api/serverinfo") }
        defer { source.stop() }
        try await source.ready(); try await elsewhere.ready()

        let credential = URLCredential(user: "user", password: "secret-pass", persistence: .forSession)
        let (_, response) = try await BoundedDownload.data(for: URLRequest(url: URL(string: "\(source.address)/api/serverinfo")!),
                                                           limit: 1 << 20, configuration: .ephemeral,
                                                           credential: credential)
        XCTAssertEqual((response as? HTTPURLResponse)?.statusCode, 401)
        XCTAssertFalse(elsewhere.requests.isEmpty, "premise: the redirect was followed")
        XCTAssertFalse(elsewhere.requests.contains { $0.lowercased().contains("authorization:") },
                       "the other server was handed the login")
    }

    func test_aLoginStillAnswersItsOwnServer() async throws {
        let source = try StandIn { $0.lowercased().contains("authorization: basic") ? .ok("{}") : .challenge }
        defer { source.stop() }
        try await source.ready()
        let credential = URLCredential(user: "user", password: "secret-pass", persistence: .forSession)
        let (_, response) = try await BoundedDownload.data(for: URLRequest(url: URL(string: "\(source.address)/api")!),
                                                           limit: 1 << 20, configuration: .ephemeral,
                                                           credential: credential)
        XCTAssertEqual((response as? HTTPURLResponse)?.statusCode, 200)
    }

    func test_aPlainLogin_overHttp_awayFromHome_isNotSent() {
        let away = URL(string: "http://tv.example.com:9981/api")!
        let basic = URLProtectionSpace(host: "tv.example.com", port: 9981, protocol: "http", realm: "tvh",
                                       authenticationMethod: NSURLAuthenticationMethodHTTPBasic)
        XCTAssertFalse(BoundedDownload.answers(basic, for: away))
        let digest = URLProtectionSpace(host: "tv.example.com", port: 9981, protocol: "http", realm: "tvh",
                                        authenticationMethod: NSURLAuthenticationMethodHTTPDigest)
        XCTAssertTrue(BoundedDownload.answers(digest, for: away))
        let secure = URLProtectionSpace(host: "tv.example.com", port: 443, protocol: "https", realm: "tvh",
                                        authenticationMethod: NSURLAuthenticationMethodHTTPBasic)
        XCTAssertTrue(BoundedDownload.answers(secure, for: URL(string: "https://tv.example.com/api")!))
        let home = URLProtectionSpace(host: "192.168.1.100", port: 9981, protocol: "http", realm: "tvh",
                                      authenticationMethod: NSURLAuthenticationMethodHTTPBasic)
        XCTAssertTrue(BoundedDownload.answers(home, for: URL(string: "http://192.168.1.100:9981/api")!))
        XCTAssertFalse(BoundedDownload.answers(digest, for: URL(string: "http://other.example.com:9981/api")!))
        XCTAssertFalse(BoundedDownload.answers(digest, for: URL(string: "http://tv.example.com:9982/api")!))
    }

    // MARK: A Dispatcharr key stays with its server

    func test_aDispatcharrKey_isNotHandedToAnotherServer_thatARedirectLeadsTo() async throws {
        let elsewhere = try StandIn { _ in .ok("#EXTM3U\n") }
        defer { elsewhere.stop() }
        let source = try StandIn { _ in .redirect(to: "\(elsewhere.address)/output/m3u") }
        defer { source.stop() }
        try await source.ready(); try await elsewhere.ready()
        let base = URL(string: source.address)!

        for token in ["made-up-key-1234", "eyJhbGciOiJub25lIn0.eyJzdWIiOiJ4In0.c2ln"] {
            let service = DispatcharrService(baseURL: base, apiToken: token)
            _ = try await service.fetchM3U()
            _ = try? await service.getStatus()
        }
        let asked = elsewhere.requests
        XCTAssertGreaterThanOrEqual(asked.count, 3, "premise: the redirects were followed")
        for request in asked {
            XCTAssertFalse(request.lowercased().contains("x-api-key:"), request)
            XCTAssertFalse(request.lowercased().contains("authorization:"), request)
        }
    }

    func test_aDispatcharrKey_followsARedirectOnItsOwnServer() async throws {
        let source = try StandIn { $0.hasPrefix("GET /output/m3u ") ? .redirect(to: "/output/m3u/") : .ok("#EXTM3U\n") }
        defer { source.stop() }
        try await source.ready()
        let service = DispatcharrService(baseURL: URL(string: source.address)!, apiToken: "made-up-key-1234")
        _ = try await service.fetchM3U()
        XCTAssertTrue(source.requests.contains { $0.hasPrefix("GET /output/m3u/ ") && $0.lowercased().contains("x-api-key:") },
                      "\(source.requests)")
    }

    // MARK: How much a playlist may be

    func test_theLimits_areWhatAnAppleTVCanHold() {
        XCTAssertLessThanOrEqual(BoundedDownload.playlistLimit, 64 << 20)
        XCTAssertLessThanOrEqual(BoundedDownload.guideLimit, 128 << 20)
    }

    func test_aPlaylistTooLargeToAdd_isRefusedAsTooLarge() async throws {
        let source = try StandIn { _ in .declared(BoundedDownload.playlistLimit + 1) }
        defer { source.stop() }
        try await source.ready()
        let request = try LiveTVSourceConnector.playlistRequest(m3uURL: "\(source.address)/list.m3u", epgURL: "")
        do {
            try await LiveTVSourceConnector().connect(request, name: "")
            XCTFail("a playlist past the limit was added")
        } catch {
            XCTAssertEqual(error.localizedDescription, BoundedDownload.TooLarge().errorDescription)
        }
    }

    func test_aPlaylist_withBlankLinesAndCarriageReturns_isRead() async throws {
        let text = "#EXTM3U\r\n\r\n  #EXTINF:-1 tvg-id=\"a\",One  \r\nhttp://127.0.0.1/1\r\n\n#EXTINF:-1,Two\nhttp://127.0.0.1/2\n"
        let channels = try await M3UParser().parse(content: text)
        XCTAssertEqual(channels.map(\.name), ["One", "Two"])
    }
}

/// A server on 127.0.0.1, bound to that address itself, that answers each request as `answer` says
/// and keeps what it was sent (the request line and headers).
private final class StandIn: @unchecked Sendable {
    enum Answer {
        case ok(String), redirect(to: String), challenge, declared(Int)

        var text: String {
            switch self {
            case .ok(let body):
                "HTTP/1.1 200 OK\r\nContent-Length: \(body.utf8.count)\r\nConnection: close\r\n\r\n\(body)"
            case .redirect(let location):
                "HTTP/1.1 302 Found\r\nLocation: \(location)\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
            case .challenge:
                "HTTP/1.1 401 Unauthorized\r\nWWW-Authenticate: Basic realm=\"stand-in\"\r\n"
                    + "Content-Length: 0\r\nConnection: close\r\n\r\n"
            case .declared(let length):
                "HTTP/1.1 200 OK\r\nContent-Length: \(length)\r\n\r\n#EXTM3U\n" + String(repeating: "#\n", count: 2048)
            }
        }
    }

    private let listener: NWListener
    private let queue = DispatchQueue(label: "remedia.tests.transport-stand-in")
    private let lock = NSLock()
    private var asked: [String] = []

    init(_ answer: @escaping @Sendable (String) -> Answer) throws {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: .any)
        listener = try NWListener(using: parameters)
        listener.newConnectionHandler = { [weak self] connection in
            guard let self else { return connection.cancel() }
            connection.start(queue: queue)
            connection.receive(minimumIncompleteLength: 1, maximumLength: 16_384) { [weak self] data, _, _, _ in
                let request = String(decoding: data ?? Data(), as: UTF8.self)
                self?.lock.withLock { self?.asked.append(request) }
                let answer = answer(request)
                // A large playlist is still arriving when its size is read: its connection stays open.
                connection.send(content: Data(answer.text.utf8), completion: .contentProcessed { _ in
                    if case .declared = answer { return }
                    connection.cancel()
                })
            }
        }
        listener.start(queue: queue)
    }

    func ready() async throws {
        for _ in 0..<200 where listener.port?.rawValue ?? 0 == 0 { try await Task.sleep(for: .milliseconds(10)) }
    }

    func stop() { listener.cancel() }
    var address: String { "http://127.0.0.1:\(listener.port?.rawValue ?? 0)" }
    var requests: [String] { lock.withLock { asked } }
}
