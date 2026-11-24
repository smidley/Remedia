// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaDispatcharrAwayTests.swift
//  Remedia
//
//  A Dispatcharr away from home is reached as Xtream Codes, which the Dispatcharr form tries by
//  itself. A proxy in front of it lets only the Xtream paths through, so the Dispatcharr form's
//  playlist is a 404 there, and the form tries its username and password as an XC login.
//
//  Nothing here is saved: each case ends in a refusal, so the shared store is not touched.
//

import XCTest
@testable import Remedia

@MainActor
final class RemediaDispatcharrAwayTests: XCTestCase {

    private let playlist = URL(string: "https://iptv.example.test/output/m3u")!
    private let panel = URL(string: "https://iptv.example.test/player_api.php?username=den&password=xc-pass")!

    override func setUp() { super.setUp(); MockURLProtocol.reset() }
    override func tearDown() { MockURLProtocol.reset(); super.tearDown() }

    private var connector: LiveTVSourceConnector {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockURLProtocol.self]
        return LiveTVSourceConnector(session: URLSession(configuration: config))
    }

    private func failure(_ connector: LiveTVSourceConnector, _ request: LiveTVSourceConnector.ServerRequest) async -> String {
        do {
            try await connector.connect(request, name: "")
            XCTFail("a 404 connected")
            return ""
        } catch {
            return (error as? LiveTVConnectError)?.message ?? "\(error)"
        }
    }

    /// With a login typed, the 404 is followed by the panel. A refusal there names both causes: at home it is as
    /// likely a wrong address or port as a wrong login, and the panel answers 401 or 404 alike for either.
    func test_aDispatcharr404_withALogin_triesItAsAnXCLogin_andARefusalNamesBothCauses() async throws {
        for status in [401, 404] {
            MockURLProtocol.reset()
            MockURLProtocol.mockHTTPError(url: playlist, statusCode: 404)
            MockURLProtocol.mockString(url: panel, content: "{\"error\":\"Unauthorized\"}", statusCode: status)
            let connector = connector
            let request = try connector.serverRequest(address: "https://iptv.example.test", username: "den",
                                                      password: "xc-pass", channelProfile: "")
            let words = await failure(connector, request)
            XCTAssertTrue(words.contains("address") && words.contains("login"), "\(status): \(words)")
            XCTAssertTrue(MockURLProtocol.requestHistory.contains { $0.url == panel }, "\(status): the panel was asked")
        }
    }

    /// A typed channel profile is a Dispatcharr's alone: an XC login cannot keep it, so the form does not
    /// fall back and drop it, and says the profile may be what is wrong.
    func test_aDispatcharr404_withAProfileTyped_isNotTriedAsXtream() async throws {
        let kids = URL(string: "https://iptv.example.test/output/m3u/Kids")!
        MockURLProtocol.mockHTTPError(url: kids, statusCode: 404)
        let connector = connector
        let request = try connector.serverRequest(address: "https://iptv.example.test", username: "den",
                                                  password: "xc-pass", channelProfile: "Kids")
        let words = await failure(connector, request)
        XCTAssertTrue(words.contains("channel profile"), words)
        XCTAssertFalse(MockURLProtocol.requestHistory.contains { $0.url?.path == "/player_api.php" }, "no panel asked")
    }

    /// With no login, the form says what to type.
    func test_aDispatcharr404_withNoLogin_asksForTheXCLogin() async throws {
        MockURLProtocol.mockHTTPError(url: playlist, statusCode: 404)
        let connector = connector
        let request = try connector.serverRequest(address: "https://iptv.example.test", username: "", password: "",
                                                  channelProfile: "")
        let words = await failure(connector, request)
        XCTAssertTrue(words.contains("XC username and password"), words)
    }

    /// An edit of a saved Dispatcharr source does not turn it into another kind of source.
    func test_anEdit_isNotTriedAsXtream_andSaysToAddItAsXtream() async throws {
        MockURLProtocol.mockHTTPError(url: playlist, statusCode: 404)
        let connector = connector
        var request = try connector.serverRequest(address: "https://iptv.example.test", username: "den",
                                                  password: "xc-pass", channelProfile: "")
        request.remediaTriesXtream = false
        let words = await failure(connector, request)
        XCTAssertTrue(words.contains("add it as Xtream Codes"), words)
        XCTAssertFalse(MockURLProtocol.requestHistory.contains { $0.url?.path == "/player_api.php" }, "no panel asked")
    }

    func test_otherFailures_sayWhatTheyAlwaysSaid() throws {
        let request = try connector.serverRequest(address: "https://iptv.example.test", username: "", password: "",
                                                  channelProfile: "")
        for error: Error in [DispatcharrError.unauthorized, DispatcharrError.httpError(500),
                             URLError(.cannotConnectToHost)] {
            XCTAssertEqual(RemediaDispatcharrAway.failureCopy(for: error, of: request),
                           LiveTVSourceConnector.failureCopy(for: error))
        }
    }
}
