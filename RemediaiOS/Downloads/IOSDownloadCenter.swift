// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2025-2026 Bain Gurley

import Combine
import Foundation
import Network
import UIKit

/// Downloads for offline playback: the records, transfers and files. A download is the server's
/// original file. Records are the source of truth; URLSession tasks are matched to them by id.
@MainActor
final class IOSDownloadCenter: ObservableObject {
    static let shared = IOSDownloadCenter()

    /// Every account's downloads; views use `visibleRecords`.
    @Published private(set) var records: [DownloadRecord] = []

    private let transfer = IOSDownloadTransfer.shared
    private let registry = MediaProviderRegistry.shared
    private let probe = URLSession(configuration: .ephemeral)
    private static let directory = IOSDownloadTransfer.directory
    private static let manifestURL = directory.appending(path: "manifest.json")

    /// A probe's answer that is no file.
    private struct Refused: Error {
        let status: Int
    }

    /// Record id to the task carrying it; events from any other task are stale.
    private var activeTasks: [String: Int] = [:]
    /// Tasks the app cancelled; events they already posted are stale.
    private var retiredTasks = Set<Int>()
    private let pathMonitor = NWPathMonitor()
    private var busy = Set<String>()
    private var authRetried = Set<String>()
    private var ticker: Task<Void, Never>?
    private var reconciled = false
    private var cancellables = Set<AnyCancellable>()

    private init() {
        try? FileManager.default.createDirectory(at: Self.directory, withIntermediateDirectories: true)
        IOSDownloadTransfer.excludeFromBackup(Self.directory)
        let present = Set((try? FileManager.default.contentsOfDirectory(atPath: Self.directory.path)) ?? [])
        let launch = DownloadManifest.loadForLaunch(from: Self.manifestURL)
        let loaded = launch.manifest
        let checked = loaded.reconciled(filesPresent: present)
        records = checked.records
        if checked != loaded { save() }
        // A delete that raced a finishing transfer leaves a file named for no record. Never behind a
        // manifest that would not decode: those files are the only copy.
        if launch.safeToSweep {
            for name in DownloadRules.orphanedFiles(present, records: records) { removeFile(name) }
        }

        NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification)
            .map { _ in UserDefaults.standard.bool(forKey: IOSDownloadTransfer.cellularKey) }
            .removeDuplicates()
            .dropFirst()
            .sink { [weak self] _ in Task { @MainActor in await self?.networkChanged(away: NetworkPathMonitor.shared.isAwayPath) } }
            .store(in: &cancellables)
        pathMonitor.pathUpdateHandler = { [weak self] path in
            let away = NetworkPathMonitor.isAway(path)
            Task { @MainActor in await self?.networkChanged(away: away) }
        }
        pathMonitor.start(queue: DispatchQueue(label: "remedia.downloads.path"))
    }

    /// Launch: re-attach live transfers, cancel orphans, then resume everything unfinished.
    func start() {
        Task {
            // Read on main after the await: a task whose completion already ran is no longer live.
            let tasks = await transfer.allTasks().filter { $0.state == .running || $0.state == .suspended }
            let plan = DownloadRules.reconcile(records, tasks: tasks.map { ($0.taskIdentifier, $0.taskDescription) })
            for task in tasks where plan.cancel.contains(task.taskIdentifier) { retire(task) }
            for (id, taskID) in plan.attach {
                activeTasks[id] = taskID
                update(id) { $0.state = .downloading }
            }
            reconciled = true
            ensureTicking()
            await networkChanged(away: NetworkPathMonitor.shared.isAwayPath)
        }
    }

    // MARK: - Queries

    /// The downloads the signed-in accounts may see.
    var visibleRecords: [DownloadRecord] {
        let accounts = Dictionary(uniqueKeysWithValues: registry.secondaryProviders
            .compactMap { provider in provider.accountID.map { (provider.id, $0) } })
        return DownloadRules.visible(records, signedInAccounts: accounts)
    }

    /// The download of `ref`'s item.
    func record(for ref: MediaItemRef) -> DownloadRecord? {
        record(providerID: ref.providerID, itemID: ref.itemID)
    }

    private func record(providerID: String, itemID: String) -> DownloadRecord? {
        visibleRecords.first { $0.itemID == itemID && $0.providerID == providerID }
    }

    /// Bytes on disk for every download, posters and subtitles included.
    var storageUsed: Int64 {
        let keys: [URLResourceKey] = [.totalFileAllocatedSizeKey]
        let files = (try? FileManager.default.contentsOfDirectory(at: Self.directory, includingPropertiesForKeys: keys)) ?? []
        return files.reduce(0) { $0 + Int64((try? $1.resourceValues(forKeys: Set(keys)).totalFileAllocatedSize) ?? 0) }
    }

    /// `item`'s download as a playback request.
    func localPlayback(for item: MediaItem) -> PlaybackRequest? {
        guard let record = record(for: item.ref) else { return nil }
        let offset = item.userState.viewOffset > 0 ? Int(item.userState.viewOffset * 1000) : nil
        return localPlayback(record: record, server: (offset, item.userState.lastViewedAt))
    }

    /// A finished download as a playback request: local file, no headers, stored markers.
    /// The server's resume point wins unless an unsent offline one is newer.
    func localPlayback(record: DownloadRecord, server: (offsetMs: Int?, lastViewedAt: Date?)? = nil) -> PlaybackRequest? {
        guard record.state == .completed, let name = record.fileName else { return nil }
        let url = Self.directory.appending(path: name)
        guard FileManager.default.fileExists(atPath: url.path) else {
            fail(record.id, String(localized: "File missing"))
            return nil
        }

        var meta = record.metadata
        if var media = meta.Media, let index = media.firstIndex(where: { String($0.id) == record.sourceID }) {
            media.insert(media.remove(at: index), at: 0)
            meta.Media = media
        }
        if let server {
            let pending = IOSOfflineProgress.log.entries.first {
                $0.providerID == record.providerID && $0.profileID == nil && $0.itemID == record.itemID
            }
            meta.viewOffset = OfflineProgressLog.resumeOffsetMs(
                serverOffsetMs: server.offsetMs, serverLastViewedAt: server.lastViewedAt, pending: pending)
        }
        let resume = meta.resumeSeconds
        let resumes = meta.durationSeconds > 0
            ? WatchProgressPolicy.hasResumePoint(offsetSeconds: resume, runtimeSeconds: meta.durationSeconds)
            : WatchProgressPolicy.hasResumePoint(offsetSeconds: resume)

        var request = PlaybackRequest(
            item: meta,
            url: url,
            headers: [:],
            markers: (meta.Marker ?? []).sorted { ($0.startTimeOffset ?? 0) < ($1.startTimeOffset ?? 0) },
            serverURL: "",
            token: "",
            quality: .original,
            plan: .original,
            sourceKbps: nil,
            mediaIndex: 0,
            transcodeSessionID: nil,
            measuredKbps: nil,
            measuredAt: nil,
            startTime: resumes ? resume : nil
        )
        request.localSidecars = record.subtitleFiles.map {
            AetherPlayer.SidecarSubtitle(
                url: Self.directory.appending(path: $0.fileName), name: $0.title, language: $0.language,
                isForced: $0.isForced, isHearingImpaired: false, isDefault: false, formatHint: $0.codec)
        }
        request.localArtworkURL = record.posterFileName.map { Self.directory.appending(path: $0) }
        request.downloadProviderID = record.providerID
        return request
    }

    /// Keeps a download's resume point current so an offline play resumes where the last one stopped.
    func noteProgress(for request: PlaybackRequest, offsetMs: Int, watched: Bool, persist: Bool) {
        guard let key = request.item.ratingKey, let providerID = request.downloadProviderID,
              let id = record(providerID: providerID, itemID: key)?.id,
              let index = records.firstIndex(where: { $0.id == id }) else { return }
        // Written directly: TitleMetadata's == sees only ratingKey, so `update` would skip it.
        if watched {
            records[index].metadata.viewOffset = nil
            records[index].metadata.viewCount = max(1, records[index].metadata.viewCount ?? 0)
        } else {
            records[index].metadata.viewOffset = offsetMs
        }
        if persist { save() }
    }

    // MARK: - Actions

    /// Starts a download, or retries a failed one.
    func download(_ item: MediaItem) {
        guard IOSDownloadGate.canDownload(item.ref), let provider = registry.provider(for: item.ref.providerID) else { return }
        if let existing = record(for: item.ref) {
            if case .failed = existing.state { retry(recordID: existing.id) }
            return
        }
        let key = item.ref.providerID
        records.append(DownloadRecord(
            providerID: key, accountID: provider.accountID, itemID: item.ref.itemID,
            quality: StreamingQuality.original.rawValue, state: .waitingForServer,
            item: item.storedForDownload(providerID: key), metadata: ProviderPlaybackMetadata.listing(item: item)))
        save()
        ensureTicking()
    }

    /// Every episode of a season, started together so the session queues them at once.
    func downloadSeason(_ season: MediaItem) async throws {
        guard let provider = registry.provider(for: season.ref.providerID) else { throw MediaProviderError.unreachable }
        let episodes = try await provider.children(of: season.ref).filter { $0.kind == .episode }
        for episode in episodes.sorted(by: { ($0.episodeNumber ?? 0) < ($1.episodeNumber ?? 0) }) {
            download(episode)
        }
    }

    func retry(recordID id: String) {
        guard let record = record(id), case .failed = record.state else { return }
        authRetried.remove(id)
        update(id) {
            $0.state = .waitingForServer
            $0.fileName = nil
            $0.completedAt = nil
        }
        ensureTicking()
    }

    /// Stops a download, keeping resume data, until `resume`.
    func pause(recordID id: String) {
        guard let record = record(id), !record.state.isSettled else { return }
        activeTasks[id] = nil
        set(id, .pausedByUser)
        Task {
            for task in await transfer.allTasks() where task.taskDescription == id {
                retiredTasks.insert(task.taskIdentifier)
                transfer.pause(task)
            }
        }
    }

    func resume(recordID id: String) {
        guard let index = records.firstIndex(where: { $0.id == id }), records[index].state == .pausedByUser else { return }
        // Written directly: `update` keeps a user pause against every other writer.
        records[index].state = .waitingForServer
        save()
        ensureTicking()
    }

    /// Cancels or removes a download: its task, files, resume data and record.
    func delete(recordID id: String) {
        guard record(id) != nil else { return }
        records.removeAll { $0.id == id }
        activeTasks[id] = nil
        save()
        removeFiles(id)
        Task {
            await transfer.cancel(recordID: id)
            removeFiles(id)
        }
    }

    func deleteAll() {
        for record in records { delete(recordID: record.id) }
    }

    // MARK: - Transfer events

    func handle(_ event: IOSDownloadTransfer.Event) {
        switch event {
        case let .progress(id, taskID, received):
            guard accepts(id, taskID, progress: true) else { return }
            activeTasks[id] = taskID
            update(id, save: false) {
                guard !$0.state.isSettled else { return }
                $0.receivedBytes = received
                $0.state = .downloading
            }

        case let .finished(id, taskID, fileName, bytes, etag):
            guard accepts(id, taskID), let record = record(id) else {
                // A deleted or superseded download's file has no owner.
                if record(id)?.fileName != fileName { removeFile(fileName) }
                return
            }
            activeTasks[id] = nil
            authRetried.remove(id)
            // A server may ignore If-Range, so a resume onto a changed file only shows here.
            if (record.expectedBytes.map { $0 != bytes } ?? false) || (record.etag != nil && etag != nil && record.etag != etag) {
                removeFile(fileName)
                return fail(id, DownloadRules.mismatchReason)
            }
            update(id) {
                $0.fileName = fileName
                $0.receivedBytes = bytes
                $0.expectedBytes = bytes
                $0.state = .completed
                $0.completedAt = Date()
            }

        case let .rejected(id, taskID, status):
            guard accepts(id, taskID) else { return }
            activeTasks[id] = nil
            try? FileManager.default.removeItem(at: IOSDownloadTransfer.resumeDataURL(id))
            if status == 401, authRetried.insert(id).inserted {
                // Resume data replays the old token; start over with the current one.
                set(id, .waitingForServer)
            } else {
                set(id, DownloadRules.state(afterRejectedStatus: status))
            }
            ensureTicking()

        case let .interrupted(id, taskID, state):
            guard accepts(id, taskID) else { return }
            activeTasks[id] = nil
            set(id, state)
            ensureTicking()
        }
    }

    /// Events from a retired task are stale, and so is progress from an unbound one once launch reconciled.
    private func accepts(_ id: String, _ taskID: Int, progress: Bool = false) -> Bool {
        guard record(id) != nil, !retiredTasks.contains(taskID) else { return false }
        if let bound = activeTasks[id] { return bound == taskID }
        return !(progress && reconciled)
    }

    // MARK: - Work loop

    /// Every 3 s while anything waits: waiting items retry, paused ones resume.
    private func ensureTicking() {
        guard reconciled, ticker == nil else { return }
        ticker = Task {
            while advanceWaiting() {
                try? await Task.sleep(for: .seconds(3))
            }
            ticker = nil
        }
    }

    /// Starts work on each record that has no transfer. False when none needs any.
    private func advanceWaiting() -> Bool {
        // A record hidden from this account waits for its owner and keeps nothing running.
        let pending = DownloadRules.pending(records, visibleIDs: Set(visibleRecords.map(\.id)), activeIDs: Set(activeTasks.keys))
        for record in pending where !busy.contains(record.id) {
            Task { await advance(record.id) }
        }
        return !pending.isEmpty
    }

    /// One step for one record: plan it, then fetch its original file.
    private func advance(_ id: String) async {
        guard busy.insert(id).inserted else { return }
        defer { busy.remove(id) }
        guard let record = record(id), !record.state.isSettled, activeTasks[id] == nil else { return }
        guard let provider = registry.provider(for: record.providerID) else { return set(id, .waitingForServer) }
        // Another account on the same server is not the one that started this.
        if let owner = record.accountID, let current = provider.accountID, owner != current {
            return set(id, .waitingForServer)
        }
        do {
            if record.sourceID == nil { try await plan(id, provider: provider) }
            guard let planned = self.record(id), !planned.state.isSettled else { return }
            let source = try await provider.downloadSource(
                for: MediaItemRef(providerID: provider.id, itemID: planned.itemID), sourceID: planned.sourceID)
            try await startTransfer(id, request: source.request, fallbackSize: planned.expectedBytes)
        } catch let refused as Refused {
            if let reason = DownloadRules.failureReason(httpStatus: refused.status) {
                fail(id, reason)
            } else {
                set(id, .waitingForServer)
            }
        } catch MediaProviderError.unauthorized {
            fail(id, DownloadRules.failureReason(httpStatus: 401) ?? "")
        } catch MediaProviderError.notFound {
            fail(id, DownloadRules.failureReason(httpStatus: 404) ?? "")
        } catch MediaProviderError.notPlayable {
            fail(id, DownloadRules.noFileReason)
        } catch {
            set(id, .waitingForServer)
        }
    }

    /// The version, the player's metadata, the poster and the external subtitles.
    private func plan(_ id: String, provider: any MediaProvider) async throws {
        guard let record = record(id) else { return }
        // An unread policy throws, and the record waits for the server; only an explicit no fails it.
        guard try await provider.canDownloadMedia() else { return fail(id, DownloadRules.notAllowedReason) }
        let ref = MediaItemRef(providerID: provider.id, itemID: record.itemID)
        let detail = try await provider.fullDetail(for: ref)
        // Skip markers are per version on some servers, so ask for the one that will be downloaded.
        let picked = VersionRanking.choose(.best, from: detail.mediaSources)?.id
        let extras = await provider.playbackExtras(for: ref, sourceID: picked)
        let plan = try ProviderDownloadPlanner.plan(detail: detail, extras: extras, choice: picked.map(VersionChoice.source) ?? .best)
        guard self.record(id) != nil else { return }
        update(id) {
            $0.sourceID = plan.sourceID
            $0.item = plan.item.storedForDownload(providerID: record.providerID)
            $0.metadata = plan.metadata
        }
        await saveExtras(id, plan: plan, provider: provider)
    }

    /// The poster and the external subtitles as files. Failures are skipped.
    private func saveExtras(_ id: String, plan: ProviderDownloadPlan, provider: any MediaProvider) async {
        guard let record = record(id) else { return }
        var poster: String?
        let art = record.item.kind == .episode
            ? record.item.grandparentArtwork?.poster ?? record.item.artwork.poster : record.item.artwork.poster
        if let art, let data = await fetch(provider.imageURL(art, width: 600, height: 900)) {
            poster = "\(id).poster.jpg"
            try? data.write(to: Self.directory.appending(path: "\(id).poster.jpg"), options: .atomic)
        }
        var subtitles: [DownloadRecord.SubtitleFile] = []
        for (n, sidecar) in plan.sidecars.enumerated() {
            guard let data = await fetch(sidecar.url) else { continue }
            let name = "\(id).sub\(n).\(sidecar.ext)"
            guard (try? data.write(to: Self.directory.appending(path: name), options: .atomic)) != nil else { continue }
            subtitles.append(.init(fileName: name, language: sidecar.language, title: sidecar.title,
                                   codec: sidecar.ext, isForced: sidecar.isForced))
        }
        // Deleted while these were fetched.
        guard self.record(id) != nil else { return removeFiles(id) }
        update(id) {
            $0.posterFileName = poster
            $0.subtitleFiles = subtitles
        }
    }

    /// A small GET; the URL carries any key it needs.
    private func fetch(_ url: URL) async -> Data? {
        guard let (data, response) = try? await probe.data(for: URLRequest(url: url, timeoutInterval: 30)),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return data
    }

    /// The status, size and ETag the file would come with. A one-byte range, since the server may
    /// not answer HEAD; the body is dropped as soon as the headers are in.
    private func probeFile(_ request: URLRequest) async throws -> (status: Int, length: Int64?, etag: String?) {
        var head = request
        head.timeoutInterval = 20
        head.setValue("bytes=0-0", forHTTPHeaderField: "Range")
        let (bytes, response) = try await probe.bytes(for: head)
        bytes.task.cancel()
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        return (http.statusCode,
                DownloadRules.totalLength(status: http.statusCode, contentRange: http.value(forHTTPHeaderField: "Content-Range"),
                                          contentLength: http.expectedContentLength),
                http.value(forHTTPHeaderField: "ETag"))
    }

    /// Checks the file, space and network, then starts or resumes the background transfer.
    private func startTransfer(_ id: String, request: URLRequest, fallbackSize: Int64?) async throws {
        let cellular = UserDefaults.standard.bool(forKey: IOSDownloadTransfer.cellularKey)
        let away = NetworkPathMonitor.shared.isAwayPath
        if !cellular, away { return set(id, .waitingForNetwork) }
        let found = try await probeFile(request)
        guard (200...299).contains(found.status) else { throw Refused(status: found.status) }
        let length = found.length ?? fallbackSize
        let etag = found.etag
        if let length, !hasRoom(for: length) { return fail(id, DownloadRules.noSpaceReason) }
        guard let record = record(id), !record.state.isSettled, activeTasks[id] == nil else { return }

        // A server may ignore If-Range, so resume only onto the same file: same size and ETag.
        // Resume data also keeps its request's cellular flag, which must still work on this path.
        let resumeURL = IOSDownloadTransfer.resumeDataURL(id)
        let flagFits = DownloadRules.pathAction(
            away: away, cellularAllowed: cellular, taskAllowsCellular: record.cellularAllowed ?? false) == .run
        let resumeData = flagFits && record.expectedBytes == length && record.etag == etag
            ? try? Data(contentsOf: resumeURL) : nil
        try? FileManager.default.removeItem(at: resumeURL)
        activeTasks[id] = if let resumeData {
            transfer.resume(data: resumeData, recordID: id, expectedBytes: length)
        } else {
            transfer.start(request: request, recordID: id, expectedBytes: length, cellular: cellular)
        }
        update(id) {
            $0.etag = etag
            $0.expectedBytes = length
            if resumeData == nil {
                $0.receivedBytes = 0
                $0.cellularAllowed = cellular
            }
            $0.state = .downloading
        }
    }

    /// The path or the cellular setting changed: show or lift Waiting for Wi-Fi, and move
    /// transfers whose request can't use this path.
    private func networkChanged(away: Bool) async {
        guard reconciled, !activeTasks.isEmpty else { return }
        let cellular = UserDefaults.standard.bool(forKey: IOSDownloadTransfer.cellularKey)
        let tasks = await transfer.allTasks()
        for (id, taskID) in activeTasks {
            guard let record = record(id), let task = tasks.first(where: { $0.taskIdentifier == taskID }) else { continue }
            switch DownloadRules.pathAction(away: away, cellularAllowed: cellular, taskAllowsCellular: record.cellularAllowed ?? false) {
            case .run:
                if record.state == .waitingForNetwork { set(id, .downloading) }
            case .wait:
                set(id, .waitingForNetwork)
            case .stop:
                retiredTasks.insert(taskID)
                transfer.pause(task)
                activeTasks[id] = nil
                set(id, .waitingForNetwork)
            case .restart:
                retire(task)
                activeTasks[id] = nil
                try? FileManager.default.removeItem(at: IOSDownloadTransfer.resumeDataURL(id))
            }
        }
        ensureTicking()
    }

    // MARK: - Helpers

    /// Cancels a task the app no longer wants; anything it already posted is ignored.
    private func retire(_ task: URLSessionTask) {
        retiredTasks.insert(task.taskIdentifier)
        transfer.cancel(task)
    }

    private func removeFile(_ name: String) {
        try? FileManager.default.removeItem(at: Self.directory.appending(path: name))
    }

    /// Room for the file plus 1 GB, so a download never fills the device.
    private func hasRoom(for bytes: Int64) -> Bool {
        let values = try? Self.directory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        guard let free = values?.volumeAvailableCapacityForImportantUsage else { return true }
        return free >= bytes + 1_000_000_000
    }

    /// Every file a record owns is named `<id>.<something>`: media, poster, subtitles, resume data.
    private func removeFiles(_ id: String) {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: Self.directory.path)) ?? []
        for name in names where name.hasPrefix("\(id).") {
            try? FileManager.default.removeItem(at: Self.directory.appending(path: name))
        }
    }

    private func record(_ id: String) -> DownloadRecord? {
        records.first { $0.id == id }
    }

    private func update(_ id: String, save shouldSave: Bool = true, _ change: (inout DownloadRecord) -> Void) {
        guard let index = records.firstIndex(where: { $0.id == id }) else { return }
        var record = records[index]
        change(&record)
        // Work still in flight when the user paused must not restart it.
        if records[index].state == .pausedByUser { record.state = .pausedByUser }
        guard record != records[index] else { return }
        records[index] = record
        if shouldSave { save() }
    }

    private func set(_ id: String, _ state: DownloadState) {
        update(id) { $0.state = state }
    }

    private func fail(_ id: String, _ reason: String) {
        set(id, .failed(reason: reason))
    }

    private func save() {
        try? DownloadManifest(records: records).save(to: Self.manifestURL)
    }
}
