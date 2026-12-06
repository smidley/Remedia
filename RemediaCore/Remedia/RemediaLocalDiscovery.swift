// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
import Darwin
import Foundation

/// Finds Jellyfin servers on the home network. A Jellyfin server answers the question
/// "Who is JellyfinServer?" on UDP port 7359 with its address, and a search puts the question to
/// the whole network at once.
///
/// tvOS has no local network privacy and wants no entitlement for a broadcast (Apple's TN3179).
/// iOS, iPadOS and visionOS want a usage string and the multicast entitlement, which Apple grants
/// on request. The Apple TV app and the Vision Pro app search with it; where the system refuses
/// the broadcast, a search throws `networkUnavailable` and the screen offers the address form.
@MainActor
enum RemediaLocalDiscovery {
    struct Server: Equatable {
        let id: String
        let name: String
        let url: URL
    }
    /// Where a search sends its question. With none, it is everyone on the home network.
    struct Target {
        let host: String
        let port: UInt16
    }
    nonisolated private struct Reply: Decodable {
        let Address: String
        let Id: String
    }
    enum Failure: Error { case networkUnavailable }

    /// The port a Jellyfin server listens on for the question.
    nonisolated static let port: UInt16 = 7359

    /// A test run never asks the home network: the tests run on a Mac that shares it with real
    /// servers. A test that wants the socket names a target of its own, on the loopback address.
    nonisolated static var isTestRun: Bool {
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
    }

    /// Only LAN addresses can enter the HTTP discovery path. UDP data is a hint,
    /// never proof: each candidate must answer Jellyfin's public info endpoint.
    static func candidate(_ data: Data) -> (id: String, url: URL)? {
        guard data.count <= 4096, let reply = try? JSONDecoder().decode(Reply.self, from: data),
              !reply.Id.isEmpty, reply.Id.count <= 128,
              let parts = URLComponents(string: reply.Address),
              ["http", "https"].contains(parts.scheme?.lowercased() ?? ""),
              parts.user == nil, parts.password == nil, parts.query == nil, parts.fragment == nil,
              let host = parts.host, !host.isEmpty,
              ServerLocation.classify(reply.Address) == .local,
              let url = parts.url else { return nil }
        return (reply.Id, JellyfinSession.normalizedServerURL(url))
    }

    /// Asks for `seconds`, again every two seconds, and hands over each address once it has itself
    /// said it is the Jellyfin server it was named as. `transport` is how that address is asked.
    ///
    /// Anything on the home network can answer the question, name any address under any id, and
    /// pass a real server's own word about itself along. So an address is asked once for each id
    /// it is named under, and every address that then says it is that server is handed over, also
    /// a second one under an id that was handed over already. An answer that names a server's own
    /// address under another id does not use that address up, and one that names another address
    /// under the server's id is listed beside the server, not in its place. A server that answers
    /// under two addresses of its own is handed over twice.
    // ponytail: no proof against somebody hostile on the home network. Sixteen answers are asked
    // about and no more, one after the other, each for up to three seconds: sixteen answers ahead
    // of a server's own, or four that name addresses where nothing answers, keep it off the list,
    // and an address that passes its word along can then be the only one listed under its name.
    // The first address found takes the screen's focus, and nothing on screen says that two
    // addresses claim one server. The sign-in form shows the address that was chosen. Ask the
    // addresses side by side, and say so on screen, if a home network ever shows it.
    static func scan(asking target: Target? = nil, for seconds: Double = 10,
                     transport: JellyfinClient.Transport? = nil, found: (Server) -> Void) async throws {
        guard target != nil || !isTestRun else { throw Failure.networkUnavailable }
        let descriptor = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
        guard descriptor >= 0 else { throw Failure.networkUnavailable }
        defer { Darwin.close(descriptor) }
        var yes: Int32 = 1
        guard setsockopt(descriptor, SOL_SOCKET, SO_BROADCAST, &yes, socklen_t(MemoryLayout.size(ofValue: yes))) == 0,
              fcntl(descriptor, F_SETFL, O_NONBLOCK) == 0 else { throw Failure.networkUnavailable }
        var local = sockaddr_in()
        local.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        local.sin_family = sa_family_t(AF_INET)
        let bound = withUnsafePointer(to: &local) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.bind(descriptor, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
        }
        guard bound == 0 else { throw Failure.networkUnavailable }
        let end = ContinuousClock.now.advanced(by: .seconds(seconds))
        var nextBroadcast = ContinuousClock.now
        // Each answer asked about, as its id and its address: an address has no space in it.
        var seen = Set<String>()
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 2
        config.timeoutIntervalForResource = 3
        let network = URLSession(configuration: config)
        defer { network.invalidateAndCancel() }
        let ask = transport ?? { try await network.data(for: $0) }
        while ContinuousClock.now < end {
            try Task.checkCancellation()
            if ContinuousClock.now >= nextBroadcast {
                try broadcast(descriptor, to: target)
                nextBroadcast = ContinuousClock.now.advanced(by: .seconds(2))
            }
            var bytes = [UInt8](repeating: 0, count: 4097)
            let count = recv(descriptor, &bytes, bytes.count, 0)
            if count > 0, count <= 4096, let candidate = candidate(Data(bytes.prefix(count))),
               seen.count < 16, seen.insert("\(candidate.id) \(candidate.url.absoluteString)").inserted {
                let client = JellyfinClient(baseURL: candidate.url, token: nil, transport: ask)
                if let info: JFPublicSystemInfo = try? await client.get("System/Info/Public"),
                   info.productName == "Jellyfin Server", info.id == candidate.id,
                   JellyfinSession.isSupported(version: info.version) {
                    try Task.checkCancellation()
                    found(Server(id: candidate.id, name: String((info.serverName ?? "Jellyfin").prefix(100)), url: candidate.url))
                }
            } else if count < 0 && errno != EAGAIN && errno != EWOULDBLOCK {
                throw Failure.networkUnavailable
            }
            try await Task.sleep(for: .milliseconds(100))
        }
    }

    private static func broadcast(_ descriptor: Int32, to target: Target?) throws {
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = (target?.port ?? port).bigEndian
        address.sin_addr.s_addr = target.map { inet_addr($0.host) } ?? INADDR_BROADCAST
        let message = Array("Who is JellyfinServer?".utf8)
        let sent = message.withUnsafeBytes { buffer in
            withUnsafePointer(to: &address) { pointer in
                pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    sendto(descriptor, buffer.baseAddress, buffer.count, 0, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
                }
            }
        }
        guard sent == message.count else { throw Failure.networkUnavailable }
    }
}
