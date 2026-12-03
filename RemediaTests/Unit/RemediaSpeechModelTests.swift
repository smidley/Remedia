// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaSpeechModelTests.swift
//  RemediaTests
//
//  The speech model's own download, for when Apple's asset pack is not there: one
//  fixed revision, each file asked for by its own address, and no file of it read before it is
//  checked. No test here asks Hugging Face unless its start says so: the host is a stand-in on
//  this Mac's loopback address, and the files are made up.
//

import CryptoKit
import FluidAudio
import Network
import os
import Synchronization
import XCTest
@testable import Remedia

/// A host on this Mac's loopback address, standing in for Hugging Face: it answers a request
/// with what it was given for that path, or "not found", and keeps the paths it was asked for.
private final class StandInHost: @unchecked Sendable {
    private let listener: NWListener
    private let queue = DispatchQueue(label: "remedia.tests.stand-in-host")
    private let lock = NSLock()
    private var asked: [String] = []
    private var answers: [String: Data] = [:]
    private var otherwise: Data?
    private var long: String?
    private var sent = 0
    private var breaking: [String: Int] = [:]
    private var ranges: [String: [String]] = [:]
    private var garbled: Set<String> = []

    /// A body far longer than any file a test names: this many pieces of this size.
    static let piece = 1 << 16, pieces = 1024

    init() throws {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: .any)
        listener = try NWListener(using: parameters)
        listener.newConnectionHandler = { [weak self] connection in
            guard let self else { return connection.cancel() }
            connection.start(queue: queue)
            connection.receive(minimumIncompleteLength: 1, maximumLength: 16_384) { [weak self] data, _, _, _ in
                // "GET /path HTTP/1.1", then its headers, a line each.
                let request = String(decoding: data ?? Data(), as: UTF8.self)
                let path = request.split(separator: " ").dropFirst().first.map(String.init) ?? ""
                let range = request.components(separatedBy: "\r\n").first { $0.lowercased().hasPrefix("range:") }
                    .map { $0.dropFirst(6).trimmingCharacters(in: .whitespaces) } ?? ""
                guard let self else { return connection.cancel() }
                let (body, isLong, breakAt, isGarbled) = self.lock.withLock { () -> (Data?, Bool, Int?, Bool) in
                    self.asked.append(path)
                    self.ranges[path, default: []].append(range)
                    return (self.answers[path] ?? self.otherwise, path == self.long, self.breaking[path], self.garbled.contains(path))
                }
                if let body, let breakAt {
                    // A file that can be gone on with, as a real host's can: it says so, and answers a range with the rest.
                    let says = "Content-Type: application/octet-stream\r\nAccept-Ranges: bytes\r\nETag: \"stand-in\"\r\nConnection: close\r\n"
                    if range.hasPrefix("bytes="), let from = Int(range.dropFirst(6).prefix { $0.isNumber }), from < body.count {
                        let head = "HTTP/1.1 206 Partial Content\r\nContent-Range: bytes \(from)-\(body.count - 1)/\(body.count)\r\nContent-Length: \(body.count - from)\r\n"
                        let rest = isGarbled ? Data(repeating: UInt8(ascii: "#"), count: body.count - from) : body.dropFirst(from)
                        return connection.send(content: Data((head + says + "\r\n").utf8) + rest,
                                               completion: .contentProcessed { _ in connection.cancel() })
                    }
                    // All of it is promised, part of it is sent, and the line drops.
                    return connection.send(content: Data(("HTTP/1.1 200 OK\r\nContent-Length: \(body.count)\r\n" + says + "\r\n").utf8) + body.prefix(breakAt),
                                           completion: .contentProcessed { _ in connection.cancel() })
                }
                if isLong {
                    let head = "HTTP/1.1 200 OK\r\nContent-Type: application/octet-stream\r\nConnection: close\r\n\r\n"
                    return connection.send(content: Data(head.utf8), completion: .contentProcessed { [weak self] _ in
                        self?.pour(into: connection, pieces: Self.pieces)
                    })
                }
                let head = body.map { "HTTP/1.1 200 OK\r\nContent-Type: application/octet-stream\r\nContent-Length: \($0.count)\r\n" }
                    ?? "HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\n"
                connection.send(content: Data((head + "Connection: close\r\n\r\n").utf8) + (body ?? Data()),
                                completion: .contentProcessed { _ in connection.cancel() })
            }
        }
        listener.start(queue: queue)
    }

    func stop() { listener.cancel() }

    /// A piece at a time, until all of it is sent or the other side has hung up.
    private func pour(into connection: NWConnection, pieces left: Int) {
        guard left > 0 else { return connection.cancel() }
        connection.send(content: Data(repeating: 7, count: Self.piece), completion: .contentProcessed { [weak self] error in
            guard error == nil, let self else { return connection.cancel() }
            self.lock.withLock { self.sent += Self.piece }
            self.pour(into: connection, pieces: left - 1)
        })
    }

    /// How much of the long body went out.
    var poured: Int { lock.withLock { sent } }

    /// Answers a path nothing is held for with `body`, where it said "not found".
    func answerEverythingElse(with body: Data) { lock.withLock { otherwise = body } }

    /// Answers `path` with the long body.
    func pourOut(for path: String) { lock.withLock { long = path } }

    /// Sends only the first `bytes` of what is held for `path` and drops the line, unless the
    /// request asks for the rest by a range. With no `bytes`, all of it again.
    func breakOff(_ path: String, after bytes: Int?) { lock.withLock { breaking[path] = bytes } }

    /// Answers a request for the rest of `path` with as many bytes that are not the file's.
    func garbleTheRest(of path: String) { lock.withLock { _ = garbled.insert(path) } }

    /// The range each request for `path` asked for, in order: nothing for all of it.
    func ranges(askedOf path: String) -> [String] { lock.withLock { ranges[path] ?? [] } }

    /// The host's address, once it listens.
    var address: String? { listener.port.flatMap { $0.rawValue == 0 ? nil : "http://127.0.0.1:\($0.rawValue)" } }
    var paths: [String] { lock.withLock { asked } }

    /// Holds `files` as the model's repository holds its own at `revision`: a list of them, and each by its path.
    func hold(_ files: [String: Data], asRevision revision: String, of repository: String) {
        let list = files.map { ["type": "file", "path": $0.key, "size": $0.value.count] as [String: Any] }
        lock.withLock {
            answers["/api/models/\(repository)/tree/\(revision)"] = try? JSONSerialization.data(withJSONObject: list)
            for (path, data) in files { answers["/\(repository)/resolve/\(revision)/\(path)"] = data }
        }
    }
}

@MainActor
final class RemediaSpeechModelTests: XCTestCase {

    private typealias Files = [String: (bytes: Int, sha256: String)]

    private let repository = "FluidInference/parakeet-tdt-ctc-110m-coreml", revision = RemediaSpeechModel.revision

    /// A fetch that was given up on is not tried again while the app runs, and the tests share one run.
    override func setUp() async throws {
        RemediaSpeechModel.hasFailed.withLock { $0 = false }
        RemediaSpeechModel.seenWhole.withLock { $0 = false }
    }

    /// The folder the app keeps the model in, emptied for this test and after it, and inside it
    /// where a download is put until it is checked.
    private func emptiedModels() throws -> (models: URL, fetched: URL) {
        let folder = RemediaSpeechModel.directory.deletingLastPathComponent().deletingLastPathComponent()
        let models = try XCTUnwrap(folder.lastPathComponent == "SpeechModels" ? folder : nil, "not the models' folder, so not emptied: \(folder.path)")
        try? FileManager.default.removeItem(at: models)
        addTeardownBlock { try? FileManager.default.removeItem(at: models) }
        return (models, models.appendingPathComponent(RemediaSpeechModel.directory.lastPathComponent))
    }

    /// A stand-in for the model's host, and the app pointed at it.
    private func standIn() async throws -> StandInHost {
        let host = try StandInHost()
        addTeardownBlock { host.stop() }
        let address = await wait(5) { host.address }
        // Left at this address when the test is over: nothing in a test run is to ask the real host.
        ModelRegistry.baseURL = try XCTUnwrap(address, "the stand-in host did not start")
        return host
    }

    /// The address a file of the fixed revision is asked for by.
    private func address(of path: String) -> String { "/\(repository)/resolve/\(revision)/\(path)" }

    /// The table that names `contents`: each by its size and its SHA-256.
    private func table(of contents: [String: String]) -> Files {
        contents.mapValues { ($0.utf8.count, SHA256.hash(data: Data($0.utf8)).map { String(format: "%02x", $0) }.joined()) }
    }

    /// A folder of this test's own, gone when the test is over.
    private func scratch() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("remedia-speech-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        return folder
    }

    /// Writes `contents` under `folder`, by path, and returns the table that names them.
    @discardableResult
    private func write(_ contents: [String: String], under folder: URL) throws -> Files {
        for (path, text) in contents {
            let file = folder.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(text.utf8).write(to: file)
        }
        return table(of: contents)
    }

    /// Every file under `folder`, by its path from there.
    private func files(under folder: URL) -> Set<String> {
        let folder = folder.resolvingSymlinksInPath()
        guard let all = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.isRegularFileKey]) else { return [] }
        return Set(all.compactMap { $0 as? URL }
            .filter { (try? $0.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true }
            .map { String($0.resolvingSymlinksInPath().path.dropFirst(folder.path.count + 1)) })
    }

    private func wait<Value>(_ seconds: TimeInterval, for value: () -> Value?) async -> Value? {
        let deadline = Date().addingTimeInterval(seconds)
        while Date() < deadline {
            if let value = value() { return value }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return value()
    }

    // MARK: - What is fetched

    /// The revision is a commit, which nobody can change, and never a branch. The table names
    /// every file the model loads from (`AsrModels.loadLocal`: three compiled bundles and the
    /// vocabulary) and the one the asset pack is found by, each with its size and its SHA-256.
    func test_theModel_isOneFixedRevision_andATableOfEveryFileItLoadsFrom() {
        XCTAssertEqual(RemediaSpeechModel.revision.count, 40, "a commit's full name")
        XCTAssertTrue(RemediaSpeechModel.revision.allSatisfy { $0.isHexDigit }, RemediaSpeechModel.revision)

        let bundles = [ModelNames.ASR.preprocessorFile, ModelNames.ASR.decoderFile, ModelNames.ASR.jointFile]
        let inABundle = ["analytics/coremldata.bin", "coremldata.bin", "metadata.json", "model.mil", "weights/weight.bin"]
        let named = bundles.flatMap { bundle in inABundle.map { "\(bundle)/\($0)" } } + [ModelNames.ASR.vocabularyFile, "config.json"]
        XCTAssertEqual(Set(RemediaSpeechModel.files.keys), Set(named))
        for (path, file) in RemediaSpeechModel.files {
            XCTAssertTrue(file.bytes > 0 && file.sha256.count == 64 && file.sha256.allSatisfy { $0.isHexDigit && !$0.isUppercase }, path)
        }
        XCTAssertEqual(RemediaSpeechModel.files.values.reduce(0) { $0 + $1.bytes }, 227_468_698)
    }

    // MARK: - What is kept

    /// A copy whose files all match is moved to where a checked copy is kept, and nothing else of
    /// what was fetched goes with it: the loader also reads a fourth bundle when one is there.
    func test_aFetchedCopyWhoseFilesMatch_isKept_andNothingElseOfIt() throws {
        let root = try scratch()
        let fetched = root.appendingPathComponent("fetched/model"), checked = root.appendingPathComponent("checked-abc/model")
        let table = try write(["vocab.json": "{\"0\":\"a\"}", "A.mlmodelc/model.mil": "program", "A.mlmodelc/weights/weight.bin": "weights"], under: fetched)
        try write(["CtcHead.mlmodelc/model.mil": "a bundle nobody named", ".fluidaudio-revision": "abc", "A.mlmodelc/extra.bin": "x"], under: fetched)
        try write(["A.mlmodelc/stale.bin": "of a copy kept earlier"], under: checked)

        try RemediaSpeechModel.keep(from: fetched, in: checked, files: table)

        XCTAssertEqual(files(under: checked), Set(table.keys))
        XCTAssertEqual(try String(contentsOf: checked.appendingPathComponent("A.mlmodelc/weights/weight.bin"), encoding: .utf8), "weights")
        XCTAssertFalse(FileManager.default.fileExists(atPath: fetched.path), "what was fetched is done with")
    }

    /// One file that differs, by as little as a letter, and nothing is kept: not that file, and
    /// not the others. The file that differs is the last one looked at: the others had matched by
    /// then, and none of them has been moved. Throwing the copy away is `fetch`'s, once a host
    /// has sent it: the store's test below sees that.
    func test_aFetchedCopyWithAFileThatDiffers_isNotKept() throws {
        for change in ["a letter", "its size", "missing"] {
            let root = try scratch()
            let fetched = root.appendingPathComponent("fetched/model"), checked = root.appendingPathComponent("checked-abc/model")
            let table = try write(["A.mlmodelc/weights/weight.bin": "weights", "vocab.json": "{\"0\":\"a\"}"], under: fetched)
            let file = fetched.appendingPathComponent("vocab.json")
            switch change {
            case "a letter": try Data("{\"0\":\"b\"}".utf8).write(to: file)
            case "its size": try Data("{\"0\":\"a\", \"1\":\"b\"}".utf8).write(to: file)
            default: try FileManager.default.removeItem(at: file)
            }

            XCTAssertThrowsError(try RemediaSpeechModel.keep(from: fetched, in: checked, files: table), change) { error in
                XCTAssertEqual(error as? RemediaSpeechModel.Failure, .differs("vocab.json"), change)
            }

            XCTAssertEqual(files(under: root.appendingPathComponent("checked-abc")), [], change)
            XCTAssertTrue(FileManager.default.fileExists(atPath: fetched.appendingPathComponent("A.mlmodelc/weights/weight.bin").path), change)
        }
    }

    /// A copy that matches and cannot be put in its place, as on a full disk, is not a copy some
    /// host sent wrong. It is left where it was fetched, so it need not be fetched again.
    func test_aCopyThatMatches_andCannotBePutInItsPlace_isLeftWhereItWasFetched() throws {
        let root = try scratch()
        let fetched = root.appendingPathComponent("fetched/model")
        let table = try write(["vocab.json": "{}", "A.mlmodelc/model.mil": "program"], under: fetched)
        // A file stands where the folder of the checked copy would have to be made.
        try Data("in the way".utf8).write(to: root.appendingPathComponent("blocked"))

        XCTAssertThrowsError(try RemediaSpeechModel.keep(from: fetched, in: root.appendingPathComponent("blocked/model"), files: table)) { error in
            XCTAssertNil(error as? RemediaSpeechModel.Failure, "no file differed: \(error)")
        }

        XCTAssertEqual(files(under: fetched), Set(table.keys))
    }

    /// A copy an older build fetched is checked where it lies before the host is asked for
    /// anything. With the host out of reach it serves as it did, and nothing is fetched again.
    func test_aCopyThatIsThereAlready_isCheckedAndKept_andTheHostIsAskedNothing() async throws {
        let there = try emptiedModels().fetched
        let table = try write(["config.json": "{}", "A.mlmodelc/model.mil": "program"], under: there)
        try write(["A.mlmodelc/extra.bin": "a file nobody named"], under: there)
        let host = try await standIn()

        try await RemediaSpeechModel.fetch(files: table) { _ in }

        XCTAssertEqual(files(under: RemediaSpeechModel.directory), Set(table.keys))
        XCTAssertEqual(host.paths, [], "the host was asked, though the copy was there")
        XCTAssertFalse(FileManager.default.fileExists(atPath: there.path), "what was there is done with")
    }

    // MARK: - What is read

    /// The store finds its own copy by where it is kept, and a place says who wrote there only
    /// while nothing else can. So before the copy is read it is made the table's files and
    /// nothing else: FluidAudio's loader reads a fourth bundle when one is there, and would go
    /// through a link to one.
    func test_aCopyWithMoreInItThanTheTableNames_isLeftWithTheTablesFilesAlone() throws {
        let root = try scratch()
        let copy = root.appendingPathComponent("checked-abc/model")
        let table = try write(["vocab.json": "{\"0\":\"a\"}", "A.mlmodelc/model.mil": "program", "A.mlmodelc/weights/weight.bin": "weights"], under: copy)
        try write(["CtcHead.mlmodelc/model.mil": "a bundle nobody named", "A.mlmodelc/extra.bin": "x", "A.mlmodelc/weights/more/deep.bin": "y"], under: copy)
        try write(["Planted.mlmodelc/model.mil": "elsewhere"], under: root)
        try FileManager.default.createSymbolicLink(at: copy.appendingPathComponent("Linked.mlmodelc"), withDestinationURL: root.appendingPathComponent("Planted.mlmodelc"))

        XCTAssertTrue(RemediaSpeechModel.madeWhole(copy, files: table))

        XCTAssertEqual(Set(try FileManager.default.subpathsOfDirectory(atPath: copy.path)),
                       Set(table.keys).union(["A.mlmodelc", "A.mlmodelc/weights"]), "what is left, files, folders and links")
        XCTAssertTrue(FileManager.default.fileExists(atPath: root.appendingPathComponent("Planted.mlmodelc/model.mil").path), "a link is taken out, and what it led to is let be")
    }

    /// What cannot be taken out of a copy is still in it, where the loader would read it: such
    /// a copy is not whole, whatever its own files are.
    func test_aCopyWithSomethingInItThatCannotBeTakenOut_isNotWhole() throws {
        let copy = try scratch().appendingPathComponent("checked-abc/model")
        let table = try write(["vocab.json": "{}", "A.mlmodelc/model.mil": "program"], under: copy)
        try write(["A.mlmodelc/extra.bin": "a file nobody named"], under: copy)
        // Nothing can be taken out of a folder that may not be written to.
        let folder = copy.appendingPathComponent("A.mlmodelc").path
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: folder)
        addTeardownBlock { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder) }

        XCTAssertFalse(RemediaSpeechModel.madeWhole(copy, files: table))
    }

    /// A copy whose own files are not the table's is not made whole: a file that differs, one
    /// that is not there, a link where a file should be, a link where a folder should be, a
    /// link where the copy itself should be, or no copy at all. And nothing is taken out of
    /// such a copy: a link would have that done wherever it leads.
    func test_aCopyWhoseOwnFilesAreNotTheTables_isNotMadeWhole_andNothingIsTakenOutOfIt() throws {
        for change in ["a letter", "missing", "a link for a file", "a link for a folder", "a link for the copy", "no copy"] {
            let root = try scratch()
            let copy = root.appendingPathComponent("checked-abc/model"), elsewhere = root.appendingPathComponent("elsewhere")
            let table = try write(["vocab.json": "{}", "A.mlmodelc/model.mil": "program"], under: copy)
            try write(["A.mlmodelc/kept.bin": "not the table's, and not this copy's to take out"], under: copy)
            let file = copy.appendingPathComponent("A.mlmodelc/model.mil"), manager = FileManager.default
            var kept = copy.appendingPathComponent("A.mlmodelc/kept.bin")
            switch change {
            case "a letter": try Data("progran".utf8).write(to: file)
            case "missing": try manager.removeItem(at: file)
            case "a link for a file":
                try manager.moveItem(at: file, to: root.appendingPathComponent("model.mil"))
                try manager.createSymbolicLink(at: file, withDestinationURL: root.appendingPathComponent("model.mil"))
            case "a link for a folder":
                try manager.moveItem(at: copy.appendingPathComponent("A.mlmodelc"), to: elsewhere)
                try manager.createSymbolicLink(at: copy.appendingPathComponent("A.mlmodelc"), withDestinationURL: elsewhere)
                kept = elsewhere.appendingPathComponent("kept.bin")
            case "a link for the copy":
                try manager.moveItem(at: copy, to: elsewhere)
                try manager.createSymbolicLink(at: copy, withDestinationURL: elsewhere)
                kept = elsewhere.appendingPathComponent("A.mlmodelc/kept.bin")
            default:
                try manager.moveItem(at: copy, to: elsewhere)
                kept = elsewhere.appendingPathComponent("A.mlmodelc/kept.bin")
            }

            XCTAssertFalse(RemediaSpeechModel.madeWhole(copy, files: table), change)
            XCTAssertTrue(manager.fileExists(atPath: kept.path), "\(change): something was taken out of a copy that is none")
        }
    }

    /// The store loads nothing from a copy that is not the fixed revision's, though it lies
    /// where a checked one is kept: it is thrown away, so the next fetch replaces it, and the
    /// log says so.
    func test_theStore_loadsNothingFromACopyThatIsNotTheRevisions_andThrowsItAway() async throws {
        _ = try emptiedModels()
        try write(["Decoder.mlmodelc/model.mil": "put there by something else", "config.json": "{}"], under: RemediaSpeechModel.directory)

        let model = await SpeechModelStore.load()

        XCTAssertNil(model)
        XCTAssertFalse(FileManager.default.fileExists(atPath: RemediaSpeechModel.directory.path), "the copy is still there to be read")
        PersistentLog.shared.flush()
        XCTAssertTrue(PersistentLog.shared.tail().current.contains {
            $0.hasSuffix("Speech model: the copy on this device is not the fixed revision's, so it is thrown away")
        }, "the log says why")
    }

    // MARK: - How it is fetched

    /// The app asks for each file itself, by the address the table's own path makes at the fixed
    /// revision, and never for the host's list of them: a downloader that reads such a list puts
    /// each file where the list names it. What arrives is told by whole percents, each past the
    /// one before, and the last is all of it.
    func test_theFilesAreAskedFor_eachByItsOwnAddressAtTheFixedRevision_andTheHostsListIsNot() async throws {
        let models = try emptiedModels().models
        let host = try await standIn()
        let contents = ["config.json": "{}", "A.mlmodelc/model.mil": "program", "A.mlmodelc/weights/weight.bin": String(repeating: "w", count: 300_000)]
        host.hold(contents.mapValues { Data($0.utf8) }, asRevision: revision, of: repository)
        let reports = OSAllocatedUnfairLock(initialState: [Double]())

        try await RemediaSpeechModel.fetch(files: table(of: contents)) { fraction in reports.withLock { $0.append(fraction) } }

        XCTAssertEqual(host.paths, contents.keys.sorted().map(address(of:)))
        XCTAssertEqual(files(under: RemediaSpeechModel.directory), Set(contents.keys))
        XCTAssertEqual(files(under: models).count, contents.count, "nothing else is left of it")
        let said = reports.withLock { $0 }
        XCTAssertEqual(said.last, 1)
        XCTAssertEqual(said, Set(said).sorted(), "each report is past the one before")
        XCTAssertTrue(said.allSatisfy { abs($0 * 100 - ($0 * 100).rounded()) < 1e-9 }, "\(said)")
    }

    /// A fetch that ended half way, with the host out of reach, goes on where it was: a file that
    /// is there and matches is not asked for again. One that is there and differs, as a file an
    /// older build took from the branch may, is.
    func test_aFileThatIsThereAndMatches_isNotAskedForAgain_andOneThatDiffersIs() async throws {
        let fetched = try emptiedModels().fetched
        let host = try await standIn()
        let contents = ["config.json": "{}", "A.mlmodelc/model.mil": "program"]
        host.hold(contents.mapValues { Data($0.utf8) }, asRevision: revision, of: repository)
        try write(["config.json": "{}", "A.mlmodelc/model.mil": "of the branch, another day"], under: fetched)

        try await RemediaSpeechModel.fetch(files: table(of: contents)) { _ in }

        XCTAssertEqual(host.paths, [address(of: "A.mlmodelc/model.mil")])
        XCTAssertEqual(files(under: RemediaSpeechModel.directory), Set(contents.keys))
        XCTAssertEqual(try String(contentsOf: RemediaSpeechModel.directory.appendingPathComponent("A.mlmodelc/model.mil"), encoding: .utf8), "program")
    }

    /// A host that has no file to give ("not found", or any answer but the file) is no host
    /// whose file differs: nothing is given up on, and the next try asks again.
    func test_aHostThatHasNoFileToGive_isAskedAgain_andNothingIsGivenUpOn() async throws {
        _ = try emptiedModels()
        let host = try await standIn()
        let contents = ["config.json": "{}", "A.mlmodelc/model.mil": "program"]
        host.hold(["config.json": Data("{}".utf8)], asRevision: revision, of: repository)

        do {
            try await RemediaSpeechModel.fetch(files: table(of: contents)) { _ in }
            XCTFail("a file the host does not have was kept")
        } catch {
            XCTAssertNil(error as? RemediaSpeechModel.Failure, "not found is no file that differs: \(error)")
        }
        host.hold(contents.mapValues { Data($0.utf8) }, asRevision: revision, of: repository)
        try await RemediaSpeechModel.fetch(files: table(of: contents)) { _ in }

        XCTAssertEqual(files(under: RemediaSpeechModel.directory), Set(contents.keys))
    }

    /// A download that broke on its way goes on from where it was the next time, as the
    /// downloader before did: of the model's 227 MB, 216 are one file. The host is asked for
    /// the rest by a range, and what is put together is judged whole all the same.
    func test_aFileThatBrokeOnItsWay_goesOnFromWhereItWas_theNextTime() async throws {
        _ = try emptiedModels()
        let host = try await standIn()
        let contents = ["A.mlmodelc/model.mil": (0..<4_000).map { String($0 % 10) }.joined(), "config.json": "{}"]
        host.hold(contents.mapValues { Data($0.utf8) }, asRevision: revision, of: repository)
        host.breakOff(address(of: "A.mlmodelc/model.mil"), after: 1_500)

        do {
            try await RemediaSpeechModel.fetch(files: table(of: contents)) { _ in }
            XCTFail("a file that broke on its way was kept")
        } catch {
            XCTAssertNil(error as? RemediaSpeechModel.Failure, "a line that dropped is no file that differs: \(error)")
        }
        try await RemediaSpeechModel.fetch(files: table(of: contents)) { _ in }

        XCTAssertEqual(host.ranges(askedOf: address(of: "A.mlmodelc/model.mil")), ["", "bytes=1500-"])
        XCTAssertEqual(try String(contentsOf: RemediaSpeechModel.directory.appendingPathComponent("A.mlmodelc/model.mil"), encoding: .utf8),
                       contents["A.mlmodelc/model.mil"])
        XCTAssertEqual(files(under: RemediaSpeechModel.directory), Set(contents.keys))
    }

    /// What is put together of two parts and is not the file says nothing of what the host
    /// holds: it is thrown away and begun again the next time, and nothing is given up on. Only
    /// a file that came whole and differs is the host's own.
    func test_aFileThatWentOnFromWhereItBroke_andIsNotTheFile_isBegunAgain_andNothingIsGivenUpOn() async throws {
        let fetched = try emptiedModels().fetched
        let host = try await standIn()
        let contents = ["A.mlmodelc/model.mil": (0..<4_000).map { String($0 % 10) }.joined(), "config.json": "{}"]
        host.hold(contents.mapValues { Data($0.utf8) }, asRevision: revision, of: repository)
        host.breakOff(address(of: "A.mlmodelc/model.mil"), after: 1_500)
        host.garbleTheRest(of: address(of: "A.mlmodelc/model.mil"))

        // The line drops. Then the rest arrives, and is not the file's.
        for attempt in ["the line dropped", "the rest was not the file's"] {
            do {
                try await RemediaSpeechModel.fetch(files: table(of: contents)) { _ in }
                XCTFail("kept, though \(attempt)")
            } catch {
                XCTAssertNil(error as? RemediaSpeechModel.Failure, "\(attempt), which is no file of the host's that differs: \(error)")
            }
        }
        XCTAssertFalse(files(under: fetched).contains("A.mlmodelc/model.mil"), "what was put together is still there")
        host.breakOff(address(of: "A.mlmodelc/model.mil"), after: nil)
        try await RemediaSpeechModel.fetch(files: table(of: contents)) { _ in }

        XCTAssertEqual(host.ranges(askedOf: address(of: "A.mlmodelc/model.mil")), ["", "bytes=1500-", ""])
        XCTAssertEqual(try String(contentsOf: RemediaSpeechModel.directory.appendingPathComponent("A.mlmodelc/model.mil"), encoding: .utf8),
                       contents["A.mlmodelc/model.mil"])
    }

    /// A host can send more than the file. The table says how long each file is, so a download
    /// is stopped where it passes that, and not when the host is done or the disk is full.
    func test_aFileLongerThanTheTableNames_isStoppedThere_andNothingOfItIsKept() async throws {
        let models = try emptiedModels().models
        let host = try await standIn()
        host.pourOut(for: address(of: "A.mlmodelc/model.mil"))

        do {
            try await RemediaSpeechModel.fetch(files: ["A.mlmodelc/model.mil": (7, String(repeating: "0", count: 64))]) { _ in }
            XCTFail("a file that is not the table's was kept")
        } catch {
            XCTAssertEqual(error as? RemediaSpeechModel.Failure, .differs("A.mlmodelc/model.mil"))
        }

        XCTAssertLessThan(host.poured, StandInHost.piece * StandInHost.pieces, "all of it was taken")
        XCTAssertEqual(files(under: models), [])
    }

    /// A copy that was fetched whole and matches, and cannot be put in its place, is a line of the
    /// log that says so. It is left where it was fetched, and the host is not asked for it again
    /// while the app runs.
    func test_aCopyFetchedWhole_thatCannotBePutInItsPlace_isALineOfTheLog_andIsNotFetchedAgain() async throws {
        let (models, fetched) = try emptiedModels()
        let host = try await standIn()
        let contents = ["config.json": "{}", "A.mlmodelc/model.mil": "program"]
        host.hold(contents.mapValues { Data($0.utf8) }, asRevision: revision, of: repository)
        // A file stands where the folder of the checked copies would be made.
        try FileManager.default.createDirectory(at: models, withIntermediateDirectories: true)
        try Data("in the way".utf8).write(to: RemediaSpeechModel.directory.deletingLastPathComponent())

        do {
            try await RemediaSpeechModel.fetch(files: table(of: contents)) { _ in }
            XCTFail("the copy was kept, with a file in the way")
        } catch {
            XCTAssertNil(error as? RemediaSpeechModel.Failure, "no file differed: \(error)")
        }

        XCTAssertEqual(files(under: fetched), Set(contents.keys), "what was fetched and matched is still there")
        PersistentLog.shared.flush()
        XCTAssertTrue(PersistentLog.shared.tail().current.contains {
            $0.contains("Speech model: the fetched copy matched and could not be put in its place")
        }, "the log says why")
        let asked = host.paths
        do {
            try await RemediaSpeechModel.fetch(files: table(of: contents)) { _ in }
            XCTFail("a second fetch in the same run went through")
        } catch {
            XCTAssertEqual(error as? RemediaSpeechModel.Failure, .differs(""))
        }
        XCTAssertEqual(host.paths, asked, "the host is not asked again")
    }

    // MARK: - The store

    /// The store reads the copy the app fetched itself from one place, and that place is where a
    /// checked copy is kept: a folder named for the revision. A copy an older build fetched from
    /// the branch, or one of another revision, is in another folder and is never read. The
    /// folder's last name is the one FluidAudio's loader goes by.
    func test_theStore_readsItsOwnCopy_onlyFromWhereACheckedOneIsKept() {
        XCTAssertEqual(SpeechModelStore.cacheDirectory, RemediaSpeechModel.directory)

        let parts = RemediaSpeechModel.directory.pathComponents.suffix(3)
        XCTAssertEqual(Array(parts), ["SpeechModels", "checked-\(RemediaSpeechModel.revision.prefix(12))",
                                      AsrModels.defaultCacheDirectory(for: SpeechModelStore.version).lastPathComponent])
    }

    /// The fallback used to ask for the repository's `main` branch, which whoever holds the
    /// repository can change, and load what came. Here the model's host is a stand-in that
    /// answers every request with bytes that are not the fixed revision's, the right size for
    /// the first file. Its list of the revision's files, for whoever asks for one, names a path
    /// that leads out of the folder a download is put in and into the one the store reads a
    /// checked copy from. With no asset pack and no checked copy, the store's fallback asks
    /// that host for the first file of the fixed revision, by the address the app's own table
    /// makes, and for nothing else: not its list. It keeps nothing of what the host sent, and
    /// does not ask it again while the app runs. All in one test: after a fetch that failed
    /// the store waits half a minute, so this test runs once in a run of the app.
    func test_theStoresFallback_asksForTheFixedRevisionAlone_andKeepsNothingOfAHostWhoseFilesDiffer() async throws {
        let (models, fetched) = try emptiedModels()
        let host = try await standIn()
        let checked = RemediaSpeechModel.directory
        let intoTheCheckedFolder = "Decoder.mlmodelc/../../\(checked.deletingLastPathComponent().lastPathComponent)/\(checked.lastPathComponent)/Decoder.mlmodelc/model.mil"
        host.hold([intoTheCheckedFolder: Data(repeating: 7, count: 243)], asRevision: revision, of: repository)
        host.answerEverythingElse(with: Data(repeating: 7, count: 243))

        let began = Date()
        SpeechModelStore.shared.prepare()
        _ = await wait(60) { SpeechModelStore.shared.state == .failed ? true : nil }
        let asked = host.paths

        XCTAssertEqual(SpeechModelStore.shared.state, .failed, "after \(Date().timeIntervalSince(began)) s, having asked \(asked)")
        XCTAssertEqual(asked, [address(of: "Decoder.mlmodelc/analytics/coremldata.bin")], "the first file, by its own address, and no list")
        XCTAssertEqual(files(under: models), [], "nothing of it is kept, and nothing is left to be found later")
        XCTAssertFalse(FileManager.default.fileExists(atPath: fetched.path))
        PersistentLog.shared.flush()
        XCTAssertTrue(PersistentLog.shared.tail().current.contains {
            $0.hasSuffix("Speech model: Decoder.mlmodelc/analytics/coremldata.bin is not the fixed revision's file, so nothing fetched is kept")
        }, "the log says why")

        do {
            try await RemediaSpeechModel.fetch { _ in }
            XCTFail("a second fetch in the same run went through")
        } catch {
            XCTAssertEqual(error as? RemediaSpeechModel.Failure, .differs(""))
        }
        XCTAssertEqual(host.paths, asked, "the host is not asked again")
    }

    // MARK: - When it is fetched

    /// With Content Filtering or Generated Subtitles on and no model on the device, the fetch
    /// starts as the app reads its servers (launch, and a return after a while), not first at a
    /// title's start: the 227 MB are on their way before anything plays. Nothing starts with
    /// neither on, with the model there, or in a test run, where nothing is to ask the host.
    func test_theFetchStartsBeforeAnythingPlays_onlyWhileTheModelIsWantedAndNotThere() {
        XCTAssertTrue(SpeechModelStore.startsEarly(wanted: true, state: .absent, inTestRun: false))
        XCTAssertTrue(SpeechModelStore.startsEarly(wanted: true, state: .failed, inTestRun: false), "a fetch given up on in an earlier run")
        XCTAssertFalse(SpeechModelStore.startsEarly(wanted: false, state: .absent, inTestRun: false), "neither is on")
        XCTAssertFalse(SpeechModelStore.startsEarly(wanted: true, state: .ready, inTestRun: false), "the model is there")
        XCTAssertFalse(SpeechModelStore.startsEarly(wanted: true, state: .downloading(0.4), inTestRun: false), "it is on its way")
        XCTAssertFalse(SpeechModelStore.startsEarly(wanted: true, state: .absent, inTestRun: true), "a test run asks no host")
    }

    /// Whether either is on is read from the two settings themselves.
    func test_theModelIsWanted_whenContentFilteringOrGeneratedSubtitlesIsOn() {
        let keys = [ContentFilterManager.Keys.enabled, UniversalPlayerViewModel.generatedSubtitlesFallbackKey]
        let was = keys.map { UserDefaults.standard.object(forKey: $0) }
        addTeardownBlock { for (key, value) in zip(keys, was) { UserDefaults.standard.set(value, forKey: key) } }
        for key in keys { UserDefaults.standard.set(false, forKey: key) }
        XCTAssertFalse(SpeechModelStore.isWanted)
        for key in keys {
            UserDefaults.standard.set(true, forKey: key)
            XCTAssertTrue(SpeechModelStore.isWanted, key)
            UserDefaults.standard.set(false, forKey: key)
        }
    }

    /// The real thing, once, by hand: the fixed revision fetched from Hugging Face (227 MB),
    /// checked against the table, and loaded. It is what says the table is right, so run it when
    /// the revision, the table or FluidAudio changes:
    /// `TEST_RUNNER_REMEDIA_SPEECH_MODEL=fetch xcodebuild test ... -only-testing:RemediaTests/RemediaSpeechModelTests/test_theRealModel_fetchedAtTheFixedRevision_passesTheCheck_andLoads`
    func test_theRealModel_fetchedAtTheFixedRevision_passesTheCheck_andLoads() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["REMEDIA_SPEECH_MODEL"] == "fetch", "asks Hugging Face for 227 MB: only when its start says so")
        let kept = RemediaSpeechModel.directory.deletingLastPathComponent()
        guard kept.lastPathComponent.hasPrefix("checked-") else { return XCTFail("not a checked copy's folder, so not emptied: \(kept.path)") }
        try? FileManager.default.removeItem(at: kept)
        addTeardownBlock { try? FileManager.default.removeItem(at: kept) }   // the store's fallback is tested with no copy
        ModelRegistry.baseURL = "https://huggingface.co"

        let began = Date()
        try await RemediaSpeechModel.fetch { _ in }
        print("RemediaSpeechModel: fetched and checked in \(Date().timeIntervalSince(began)) s")

        XCTAssertEqual(files(under: RemediaSpeechModel.directory), Set(RemediaSpeechModel.files.keys))
        let model = await SpeechModelStore.load()
        XCTAssertNotNil(model, "the checked copy did not load")
        // Loading writes nothing into the copy: whatever it wrote there would be taken out the
        // next time the app runs.
        let folders = Set(RemediaSpeechModel.files.keys.flatMap { path -> [String] in
            let parts = path.split(separator: "/").dropLast()
            return parts.indices.map { parts[...$0].joined(separator: "/") }
        })
        XCTAssertEqual(Set(try FileManager.default.subpathsOfDirectory(atPath: RemediaSpeechModel.directory.path)),
                       Set(RemediaSpeechModel.files.keys).union(folders), "loading left something in the copy")

        // The same files as a build before this one left them: where the old fallback fetched them, with
        // nothing that says which revision they are. They are checked and kept with the host
        // asked nothing: its address is a dead one from here on, as on an Apple TV with no
        // internet, and nothing is reported of a copy that was there.
        let older = kept.deletingLastPathComponent().appendingPathComponent(RemediaSpeechModel.directory.lastPathComponent)
        try FileManager.default.moveItem(at: RemediaSpeechModel.directory, to: older)
        ModelRegistry.baseURL = "http://127.0.0.1:9"
        let reported = OSAllocatedUnfairLock(initialState: 0.0)
        let again = Date()
        try await RemediaSpeechModel.fetch { fraction in reported.withLock { $0 = max($0, fraction) } }
        print("RemediaSpeechModel: an older build's copy checked and kept in \(Date().timeIntervalSince(again)) s")

        XCTAssertEqual(files(under: RemediaSpeechModel.directory), Set(RemediaSpeechModel.files.keys))
        XCTAssertEqual(reported.withLock { $0 }, 0, "a file of the older copy was fetched again")

        // The next time the app runs, with a bundle nobody named put into the copy meanwhile: the
        // copy is read without it.
        try write(["CtcHead.mlmodelc/model.mil": "put there by something else"], under: RemediaSpeechModel.directory)
        RemediaSpeechModel.seenWhole.withLock { $0 = false }
        let checking = Date()
        let again2 = await SpeechModelStore.load()
        print("RemediaSpeechModel: the copy checked where it lies, and loaded, in \(Date().timeIntervalSince(checking)) s")
        XCTAssertNotNil(again2, "the copy did not load once it was made whole")
        XCTAssertEqual(files(under: RemediaSpeechModel.directory), Set(RemediaSpeechModel.files.keys))
    }
}
