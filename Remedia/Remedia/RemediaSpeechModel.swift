// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaSpeechModel.swift
//  Remedia
//
//  The speech model as the app fetches it itself, when Apple's asset pack is not there: one
//  fixed revision of its repository on Hugging Face, and no file of it is read before it is
//  checked.
//
//  Earlier builds asked FluidAudio for the repository's `main` branch and loaded what came.
//  Whoever can change that repository, or answer in its host's name, then chose
//  what Core ML parses on the device and what the content filter and generated subtitles hear. Here
//  the revision is a commit, the table names every file with its size and SHA-256, and the
//  store reads a copy only from a folder named for the revision, into which the files are moved
//  only when every one of them has matched.
//
//  The app asks for the files itself, each by the address the table's own path makes.
//  FluidAudio's downloader asks the host for a list of the revision's files first, and writes
//  each where the list names it: a name with `..` in it leads out of the folder it downloads to
//  and into the one the store reads from. So no list is asked for, and nothing a host says is
//  taken for a path. And because every build before this one fetched with that downloader, the
//  copy is checked once more where it lies before the store reads it, each time the app runs.
//
//  A new model is a new revision and a new table, and the test that fetches the real thing
//  (`test_theRealModel_fetchedAtTheFixedRevision_passesTheCheck_andLoads`) says whether the two
//  agree. The asset pack is made from the same folder (`Scripts/speech-model-pack.json`).
//

import CryptoKit
import FluidAudio
import Foundation
import Synchronization

nonisolated enum RemediaSpeechModel {
    /// The repository `SpeechModelStore.version` is fetched from. FluidAudio keeps that link to
    /// itself, so it is named here, and a test holds the two together.
    static let repository = Repo.parakeetTdtCtc110m

    /// A commit, never a branch: the repository's newest when this was written (its last change
    /// is of 2026-03-16).
    static let revision = "9bc92ead6e8f17eca92a869fd578ae76842b82ba"

    /// Every file of the revision that the model loads from (`AsrModels.loadLocal`: three
    /// compiled bundles and the vocabulary), and `config.json`, which the asset pack is found by.
    /// 227 MB in all. Each SHA-256 is of the file as downloaded, and is the one the repository
    /// lists for it where it lists one.
    static let files: [String: (bytes: Int, sha256: String)] = [
        "config.json": (2_489, "16425286ac0c1dfc63459349237121b955e378f4f9e110a7ced69f4f8afe2525"),
        "parakeet_vocab.json": (18_136, "1d6e786d0c1842f45fd3a89044b099d4e3abf889ec986101166619d56bdb821e"),
        "Preprocessor.mlmodelc/analytics/coremldata.bin": (243, "d813d089b82b1edfdc558d902d91421c527c2db4ba85e36c4a611ea99eba8248"),
        "Preprocessor.mlmodelc/coremldata.bin": (499, "69e29c6cf43349318661a4aaade4bc0cc124a5780582d283614056cc76eb2907"),
        "Preprocessor.mlmodelc/metadata.json": (3_133, "c126b295f723abb241ee9b0e855670fb2b4c68a041caaf5149fcf991b3daf307"),
        "Preprocessor.mlmodelc/model.mil": (794_623, "2dbf6796267859d0677ffe1bc1c41e72320ef5aa23b256cd96a73c21ecf1cc44"),
        "Preprocessor.mlmodelc/weights/weight.bin": (215_951_360, "a1c90b88b52667ee4f349b39994003cc2a9fb1b12c310752399d90c880286a7b"),
        "Decoder.mlmodelc/analytics/coremldata.bin": (243, "dc7174d25586869ffb33e6c519cfcc882bf04b2f0e527b8b84a38fe4d469f618"),
        "Decoder.mlmodelc/coremldata.bin": (562, "407846e00c895ee447ee5795eb61c0437b4d5ed8ae33e603173fb3f79d871151"),
        "Decoder.mlmodelc/metadata.json": (3_418, "31e061914a0e0106020800ac6b19a66e1d11e9194597dc238babfdfad9bd1163"),
        "Decoder.mlmodelc/model.mil": (8_765, "5d8fe2126ead2e4467931f563f0ca4d7747a1feee27c75672b66204f0e95feba"),
        "Decoder.mlmodelc/weights/weight.bin": (7_871_040, "dd90b58597ee2c172c672dffe13b1110898ba07394c1a15efc96cc8c6b18411b"),
        "JointDecision.mlmodelc/analytics/coremldata.bin": (243, "42f7757cc6603cf025dd490169edef879c355b62a178243e1ca4d538e762af2f"),
        "JointDecision.mlmodelc/coremldata.bin": (583, "9ef957d12add316f594b2e8766202ce2b06341e3e5ebaea35b9ff2c3d7a0f4f7"),
        "JointDecision.mlmodelc/metadata.json": (3_565, "d41758303b3430b38132b3d76b39bc88c16889be0dc0e8a88803226b891fa9b2"),
        "JointDecision.mlmodelc/model.mil": (11_768, "b8beac2b60a8b2b33854352784b2d37b3783b10eb262cf761095c8df5bf97d14"),
        "JointDecision.mlmodelc/weights/weight.bin": (2_798_028, "b3f771cb65b190f1873e39629676ed79b65a8361522f451b37bdba8b1106e6ff"),
    ]

    enum Failure: Error, Equatable {
        /// A fetched file, by its path, is not the one the table names: another size, other
        /// bytes, or not there.
        case differs(String)
    }

    private static var models: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("SpeechModels", isDirectory: true)
    }

    /// Where a checked copy is kept, and the only place the store reads its own copy from. The
    /// folder is named for the revision, so a copy of another revision, or one nobody checked,
    /// is never read. Its last name is the one FluidAudio's loader goes by.
    // ponytail: a checked copy of an older revision stays in Caches until tvOS clears it. Remove
    // the other `checked-` folders here when the revision first changes.
    static var directory: URL {
        models.appendingPathComponent("checked-\(revision.prefix(12))", isDirectory: true)
            .appendingPathComponent(repository.folderName, isDirectory: true)
    }

    /// Whether a fetch has been given up on while the app ran. `SpeechModelStore` tries again every
    /// half minute for as long as the model is wanted: a host whose file differs would be asked
    /// each time for a file that will differ again, and a copy that a full disk keeps from its
    /// place would be fetched again. Not private, so a test can begin afresh.
    static let hasFailed = Mutex(false)

    /// Keeps a checked copy of the revision's files, fetching the ones that are not there into
    /// the folder earlier builds used.
    @concurrent
    static func fetch(files: [String: (bytes: Int, sha256: String)] = files,
                      progress: @escaping @Sendable (Double) -> Void) async throws {
        let fetched = models.appendingPathComponent(repository.folderName, isDirectory: true)
        // What is there already is kept when it matches, and the host is asked nothing: the copy
        // an older build fetched, or one that matched and could not be put in its place.
        if (try? keep(from: fetched, in: directory, files: files)) != nil { return }
        guard !hasFailed.withLock({ $0 }) else { throw Failure.differs("") }
        func givenUp(_ error: any Error) -> any Error {
            hasFailed.withLock { $0 = true }
            if case let Failure.differs(path) = error {
                // Thrown away, so nothing of it is there to be found later.
                try? FileManager.default.removeItem(at: fetched)
                DiagLog.error(.playback, "Speech model: \(path) is not the fixed revision's file, so nothing fetched is kept")
            } else {
                DiagLog.error(.playback, "Speech model: the fetched copy matched and could not be put in its place: \(DiagLog.describe(error))")
            }
            return error
        }
        // A host that was not reached, or that had no file to give, is asked again half a minute
        // on, for the files that are not there yet. One whose file differs is given up on.
        do { try await download(files, to: fetched, progress: progress) } catch let error as Failure { throw givenUp(error) }
        do { try keep(from: fetched, in: directory, files: files) } catch { throw givenUp(error) }
    }

    /// What URLSession keeps of a download that broke, by the file's address, for as long as the
    /// app runs: the next try goes on from where it was, when the host can give the rest. Of the
    /// 227 MB, 216 are one file.
    private static let partWay = Mutex<[URL: Data]>([:])

    /// Fetches each file that is not in `folder` and matching already, one after the other, each
    /// from the address its own path makes at the revision. A file is checked as it arrives, and
    /// the first that differs ends the fetch. One that broke on its way is gone on with, and
    /// judged whole all the same: when it is then not the file, it is begun again the next time.
    private static func download(_ files: [String: (bytes: Int, sha256: String)], to folder: URL,
                                 progress: @escaping @Sendable (Double) -> Void) async throws {
        let total = max(files.values.reduce(0) { $0 + $1.bytes }, 1), told = Mutex(-1)
        // By whole percents: the store draws each report, and a large file arrives in thousands of pieces.
        let tell: @Sendable (Int) -> Void = { bytes in
            let percent = bytes * 100 / total
            let isNew = told.withLock { last in
                guard percent > last else { return false }
                last = percent
                return true
            }
            if isNew { progress(Double(percent) / 100) }
        }
        var before = 0
        for (path, named) in files.sorted(by: { $0.key < $1.key }) {
            let place = folder.appendingPathComponent(path)
            if !matches(place, named) {
                try FileManager.default.createDirectory(at: place.deletingLastPathComponent(), withIntermediateDirectories: true)
                let arrival = Arrival(of: path, bytes: named.bytes, at: place) { [before] in tell(before + $0) }
                let session = URLSession(configuration: .ephemeral, delegate: arrival, delegateQueue: nil)
                defer { session.finishTasksAndInvalidate() }
                let address = try ModelRegistry.resolveModel(repository.remotePath, path, revision: revision)
                let part = partWay.withLock { $0.removeValue(forKey: address) }
                do {
                    try await arrival.ended(part.map(session.downloadTask(withResumeData:)) ?? session.downloadTask(with: address))
                    guard matches(place, named) else { throw Failure.differs(path) }
                } catch {
                    if let rest = (error as? URLError)?.downloadTaskResumeData { partWay.withLock { $0[address] = rest } }
                    // What went on from where it broke and is not the file says nothing of what the
                    // host holds. It is thrown away and begun again the next time, and nothing is given up on.
                    guard part != nil, error is Failure else { throw error }
                    try? FileManager.default.removeItem(at: place)
                    DiagLog.notice(.playback, "Speech model: \(path) went on from where it broke and is not the file, so it is begun again")
                    throw URLError(.cannotDecodeRawData)
                }
            }
            before += named.bytes
            tell(before)
        }
    }

    /// One file on its way. URLSession writes it to a file of its own and says how far it is,
    /// and when it is all there that file is moved to its place, before URLSession takes it away.
    nonisolated private final class Arrival: NSObject, URLSessionDownloadDelegate, Sendable {
        private let name: String
        private let bytes: Int
        private let place: URL
        private let arrived: @Sendable (Int) -> Void
        private let state = Mutex<(refused: (any Error)?, ended: CheckedContinuation<Void, any Error>?)>((nil, nil))

        init(of name: String, bytes: Int, at place: URL, arrived: @escaping @Sendable (Int) -> Void) {
            self.name = name
            self.bytes = bytes
            self.place = place
            self.arrived = arrived
        }

        /// Starts `task`, and comes back when it has ended.
        func ended(_ task: URLSessionDownloadTask) async throws {
            try await withCheckedThrowingContinuation { continuation in
                state.withLock { $0.ended = continuation }
                task.resume()
            }
        }

        func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData _: Int64,
                        totalBytesWritten: Int64, totalBytesExpectedToWrite _: Int64) {
            // More than the file's size is no file of the revision's: stopped here, and not
            // when the host is done or the disk is full.
            guard totalBytesWritten <= Int64(bytes) else {
                state.withLock { $0.refused = Failure.differs(name) }
                return downloadTask.cancel()
            }
            arrived(Int(totalBytesWritten))
        }

        func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
            do {
                // The file, or the rest of one that had broken on its way. Anything else is no file to judge.
                guard let status = (downloadTask.response as? HTTPURLResponse)?.statusCode, status == 200 || status == 206 else {
                    throw URLError(.badServerResponse)
                }
                try? FileManager.default.removeItem(at: place)
                try FileManager.default.moveItem(at: location, to: place)
            } catch {
                state.withLock { $0.refused = $0.refused ?? error }
            }
        }

        func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
            let (refused, ended) = state.withLock { ($0.refused, $0.ended.take()) }
            if let error = refused ?? error { ended?.resume(throwing: error) } else { ended?.resume() }
        }
    }

    /// Moves what `files` names from `fetched` to `checked`, once every one of them has matched,
    /// and throws the rest of `fetched` away: an older build's copy can hold more, and
    /// FluidAudio's loader reads a fourth bundle when one is there. The copy is put together
    /// beside its place and moved there whole, so a half of one is never found in it. Until
    /// every file has matched nothing is touched: a copy that differs is its fetcher's to throw
    /// away, and one that cannot be moved is still there to be kept the next time.
    /// ponytail: a move that fails half way leaves the files it had moved beside the place, where
    /// the next try throws them away and fetches them again. Move them back if a full disk shows.
    static func keep(from fetched: URL, in checked: URL, files: [String: (bytes: Int, sha256: String)] = files) throws {
        if let differs = files.sorted(by: { $0.key < $1.key }).first(where: { !matches(fetched.appendingPathComponent($0.key), $0.value) }) {
            throw Failure.differs(differs.key)
        }
        let manager = FileManager.default
        let unfinished = checked.appendingPathExtension("unfinished")
        try? manager.removeItem(at: unfinished)
        for path in files.keys {
            let place = unfinished.appendingPathComponent(path)
            try manager.createDirectory(at: place.deletingLastPathComponent(), withIntermediateDirectories: true)
            try manager.moveItem(at: fetched.appendingPathComponent(path), to: place)
        }
        try? manager.removeItem(at: checked)
        try manager.moveItem(at: unfinished, to: checked)
        try? manager.removeItem(at: fetched)
    }

    /// Whether `file` is a plain file of the size and the SHA-256 the table names. Read through
    /// a mapping, so the 216 MB of the largest are never in memory at once. The file system is
    /// asked each time: a `URL` keeps what it was told of a file, and a file that differed is
    /// asked about again once it has been fetched anew.
    private static func matches(_ file: URL, _ named: (bytes: Int, sha256: String)) -> Bool {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: file.path),
              attributes[.type] as? FileAttributeType == .typeRegular, attributes[.size] as? Int == named.bytes,
              let bytes = try? Data(contentsOf: file, options: .mappedIfSafe) else { return false }
        return SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined() == named.sha256
    }

    /// Whether the copy in `directory` has been made whole while the app ran. Not private, so a
    /// test can begin afresh.
    static let seenWhole = Mutex(false)

    /// Whether the store may read the app's own copy. It finds the copy by where it is kept, and
    /// a place says who wrote there only while nothing else can: every build before this one
    /// fetched with FluidAudio's downloader, which writes where its host's list says. So once
    /// while the app runs the copy is made whole where it lies, and one that cannot be is
    /// thrown away, for the next fetch to replace.
    // ponytail: every file is read once each time the app runs, before the model first loads:
    // about a second on an Apple TV, off the main thread. Keep a mark that outlasts the app, in
    // the Keychain, if that second shows.
    static func mayBeRead() -> Bool {
        if seenWhole.withLock({ $0 }) { return true }
        guard FileManager.default.fileExists(atPath: directory.path) else { return false }
        guard madeWhole(directory) else {
            try? FileManager.default.removeItem(at: directory)
            DiagLog.error(.playback, "Speech model: the copy on this device is not the fixed revision's, so it is thrown away")
            return false
        }
        seenWhole.withLock { $0 = true }
        return true
    }

    /// Makes `folder` the files `files` names and nothing else, and says whether it is. First it
    /// is seen to be a copy: a folder, with every file there and matching, each in a folder that
    /// is a folder. Only then is whatever else is in it taken out: FluidAudio's loader reads a
    /// fourth bundle when one is there, and would go through a link to one. Nothing is taken out
    /// of what is no copy, since a link in the place of one, or of one of its folders, would have
    /// that done wherever it leads. And a copy something could not be taken out of is not whole.
    static func madeWhole(_ folder: URL, files: [String: (bytes: Int, sha256: String)] = files) -> Bool {
        let manager = FileManager.default
        // Of the thing itself: a link is not followed.
        let isFolder: (URL) -> Bool = { (try? manager.attributesOfItem(atPath: $0.path))?[.type] as? FileAttributeType == .typeDirectory }
        let folders = Set(files.keys.flatMap { path -> [String] in
            let parts = path.split(separator: "/").dropLast()
            return parts.indices.map { parts[...$0].joined(separator: "/") }
        })
        guard isFolder(folder), folders.allSatisfy({ isFolder(folder.appendingPathComponent($0)) }),
              files.allSatisfy({ matches(folder.appendingPathComponent($0.key), $0.value) }),
              let inside = try? manager.subpathsOfDirectory(atPath: folder.path) else { return false }
        for item in inside where files[item] == nil && !folders.contains(item) {
            try? manager.removeItem(at: folder.appendingPathComponent(item))
        }
        // What could not be taken out is still there to be read: such a copy is not whole.
        return (try? manager.subpathsOfDirectory(atPath: folder.path))?.allSatisfy { files[$0] != nil || folders.contains($0) } == true
    }
}
