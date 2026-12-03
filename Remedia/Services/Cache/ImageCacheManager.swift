// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2025-2026 Bain Gurley

//
//  ImageCacheManager.swift
//  Remedia
//
//  Persistent image cache with weeks-long TTL
//

import UIKit
import Foundation
import ImageIO

/// Decode size for a cached image; the disk keeps the bytes as downloaded. tvOS renders at 1080p
/// and upscales to 4K, so 3840 px (2x the screen width) is the ceiling; `thumb` is 2x a ~444 pt poster.
/// `thumb` also asks the server for a copy at that size (`ArtworkSizing`), so a tile never downloads
/// the original file, and `full` for a copy fitted to the screen's width in pixels.
nonisolated enum ImageQuality: CaseIterable, Sendable {  // Remedia: nonisolated and CaseIterable, for RemediaDecodedImages.
    /// Small UI: poster rows, continue-watching, cast, episode stills, logos, blurred backdrops.
    case thumb
    /// Large surfaces that fill much of the screen: home hero, carousel, detail backdrops.
    case full
    /// Channel logos drawn at under 128 pt. A 900 px decode of each was about 1 MB per logo.
    case logo

    nonisolated var maxPixelSize: CGFloat {
        switch self {
        case .thumb: return 900
        case .full:  return 3840
        case .logo:  return 256
        }
    }

    /// Remedia: the screen's width in pixels, at most 3840, which `full` asks the server for. Set once at
    /// launch, on the main thread, before any picture is asked for (`RemediaApp.init`).
    nonisolated(unsafe) static var screenPixels = 3840

    /// The URL this tier downloads: the server's sized copy for `thumb` and `full`, the file itself for `logo`.
    // Remedia: `full` asks for a copy fitted to the screen, where it downloaded the file itself (a stored
    // backdrop can be 6000 px and a PNG of tens of megabytes). Not private, for the tests.
    nonisolated func requestURL(for url: URL) -> URL {
        switch self {
        case .thumb: return ArtworkSizing.fitted(url, maxPixel: Int(maxPixelSize))
        case .full:  return ArtworkSizing.fitted(url, maxPixel: Self.screenPixels)
        case .logo:  return url
        }
    }
}

/// Cache entry metadata for tracking access times and TTL
struct ImageCacheEntry: Codable {
    /// Older builds wrote the request URL here. Nothing reads it, and it was half the file.
    var url: String?
    let cachedAt: Date
    var lastAccessedAt: Date
    let fileSize: Int64
}

/// Actor-based image cache with disk persistence, LRU eviction, and SSL support
actor ImageCacheManager: NSObject {
    static let shared = ImageCacheManager()

    // MARK: - Configuration

    /// The folder in Caches. Builds before the rename used the first of `OldNames.cacheFolders`,
    /// which are removed at launch: the artwork is fetched again.
    static let directoryName = "ImageCache"
    /// Remedia: a picture's download stops here. A channel logo's address is the provider's own, so its body is not
    /// trusted to end; the largest real artwork (a 4K PNG backdrop downloaded as it is for `.full`) is well under.
    /// ponytail: one limit for every tier; an 8K PNG original could pass it and is then not tried again this run.
    static let downloadLimit = 32 << 20
    private let metadataFileName = "image_cache_metadata.json"
    private let maxKeyCacheCount = 2048
    private let maxDiskCacheSize: Int64 = 5 * 1024 * 1024 * 1024  // 5GB
    private let defaultTTL: TimeInterval = 14 * 24 * 60 * 60  // 2 weeks

    // MARK: - Caches

    // Remedia: decoded pictures are kept by tier in RemediaDecodedImages, where there used to be one NSCache of
    // 100 for every tier, so a few 4K backdrops pushed the posters out.
    private let memoryCache = RemediaDecodedImages()
    // NSCache is thread-safe, which is what lets `cachedImage` be nonisolated.
    nonisolated(unsafe) private let keyCache = NSCache<NSString, NSString>()
    private var cacheMetadata: [String: ImageCacheEntry] = [:]
    /// Bytes on disk, measured once and then kept up to date, so a download never lists the
    /// directory. Rewriting the metadata and listing the cache per download was O(cache size)
    /// on every image, which stalled every image load during a logo flood.
    private var diskBytes: Int64?
    private var metadataSaveScheduled = false
    // Remedia: whether the index on disk has been read at launch, or the cache cleared since. Until then nothing writes the
    // index: one written first would hold only this run's pictures, and the launch would read it and delete every other
    // file as one the index does not hold.
    private var indexRead = false

    // Remedia: the index is encoded and written here, one write after another, off the actor.
    private static let indexQueue = DispatchQueue(label: "remedia.image-cache.index", qos: .utility)
    /// Told, on the thread that does it, of each piece of file work the cache does off its actor:
    /// the cache, "readIndex", "measure", "file" or "index", and the file or folder. For the tests.
    nonisolated(unsafe) static var remediaDiskWork: (@Sendable (ObjectIdentifier, String, URL) -> Void)?

    // MARK: - URL Session

    private var _session: URLSession?
    private var session: URLSession {
        if let existing = _session {
            return existing
        }
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 60
        let newSession = URLSession(configuration: config)
        _session = newSession
        return newSession
    }

    // MARK: - Active Downloads (prevent duplicate byte fetches)

    /// A shared fetch, cancelled once every caller waiting on it is cancelled,
    /// so tiles scrolled past do not queue ahead of the ones on screen.
    private struct Download {
        let id: UUID
        let task: Task<Data?, Never>
        var waiters: Int
    }
    private var activeDownloads: [URL: Download] = [:]
    /// URLs the server answered 4xx for this session; a dead channel logo otherwise
    /// re-requests every time its cell is configured.
    private var missingURLs: Set<URL> = []

    // MARK: - Cache Directory

    nonisolated private var cacheDirectory: URL? {  // Remedia: nonisolated, for the file work off the actor.
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)
            .first?.appendingPathComponent(Self.directoryName)
    }

    // MARK: - Initialization

    override init() {  // Remedia: not private, so a test can make a cache that has not read its index yet.
        super.init()
        keyCache.countLimit = maxKeyCacheCount
        // Remedia: a memory warning empties the decoded pictures; their files stay on disk.
        NotificationCenter.default.addObserver(self, selector: #selector(clearDecodedImages),
                                               name: UIApplication.didReceiveMemoryWarningNotification, object: nil)
        Task(priority: .utility) { await self.remediaLaunch() }  // Remedia: read and measured off the actor.
        if let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first {
            let old = OldNames.cacheFolders.map { caches.appendingPathComponent($0) }
                .filter { FileManager.default.fileExists(atPath: $0.path) }
            if !old.isEmpty {
                Task.detached(priority: .utility) { for url in old { try? FileManager.default.removeItem(at: url) } }
            }
        }
    }

    // MARK: - Public API

    /// Check memory cache only (for instant display without loading state).
    /// Synchronous from any thread.
    nonisolated func cachedImage(for url: URL, quality: ImageQuality = .thumb) -> UIImage? {
        memoryCache[quality].object(forKey: cacheKey(for: quality.requestURL(for: url)) as NSString)  // Remedia: by tier.
    }

    /// Disk cache key (per URL). The on-disk file is the original downloaded bytes,
    /// independent of decode size, so the key does not include quality.
    nonisolated private func cacheKey(for url: URL) -> String {
        let urlKey = url.absoluteString as NSString
        if let cachedKey = keyCache.object(forKey: urlKey) {
            return cachedKey as String
        }
        let hashed = url.absoluteString.sha256Hash()
        keyCache.setObject(hashed as NSString, forKey: urlKey)
        return hashed
    }

    // Remedia: the players say when they are on screen, so backdrops are trimmed while a video plays, and a
    // memory warning lands in clearDecodedImages. The old memoryKey(diskKey:quality:) and keySuffix are gone:
    // each tier has its own cache, under the disk key.
    @MainActor
    func setVideoPlayer(_ player: UIViewController, visible: Bool) {
        memoryCache.setPlayer(player, visible: visible)
    }

    @objc nonisolated private func clearDecodedImages() {
        memoryCache.removeAll()
    }

    nonisolated private static func byteCost(_ image: UIImage) -> Int {
        image.cgImage.map { $0.bytesPerRow * $0.height } ?? 0
    }

    /// Get an image at the requested `quality`, decoded off the main thread.
    /// Stale-while-revalidate: returns cached immediately, refreshes in background if stale.
    func image(for url: URL, quality: ImageQuality = .thumb, forceRefresh: Bool = false) async -> UIImage? {
        let sized = quality.requestURL(for: url)
        if let image = await loadImage(for: sized, quality: quality, forceRefresh: forceRefresh) { return image }
        // The server would not size it: use the file itself, and stop asking for this one.
        guard sized != url, !Task.isCancelled,
              let image = await loadImage(for: url, quality: quality, forceRefresh: forceRefresh) else { return nil }
        markMissing(sized)
        // Remedia: by tier.
        memoryCache[quality].setObject(image, forKey: cacheKey(for: sized) as NSString,
                                       cost: Self.byteCost(image))
        return image
    }

    private func loadImage(for url: URL, quality: ImageQuality, forceRefresh: Bool) async -> UIImage? {
        let diskKey = cacheKey(for: url)
        // Remedia: the decoded picture is kept in its tier's cache, under the disk key.
        let memKey = diskKey as NSString
        let decodedCache = memoryCache[quality]

        // 1. Memory cache (already decoded at this quality)
        if !forceRefresh, let cached = decodedCache.object(forKey: memKey) {
            updateAccessTime(for: diskKey)
            scheduleStaleRefresh(url: url, key: diskKey)
            return cached
        }

        // 2. Disk cache — decode the stored original bytes to the requested size
        if !forceRefresh, let cacheDir = cacheDirectory {
            let maxPx = quality.maxPixelSize
            // Remedia: the decode is a part of the caller's own task. Before, it had a detached task,
            // which nothing a caller did could stop: a cell handed on while its decode waited for a
            // thread had its picture decoded all the same, for nobody. Each caller still has a decode
            // of its own, so one caller's cancel takes nothing from another.
            let decoded = await loadFromDisk(cacheDir: cacheDir, key: diskKey, maxPixelSize: maxPx)

            if let decoded {
                decodedCache.setObject(decoded, forKey: memKey, cost: Self.byteCost(decoded))
                updateAccessTime(for: diskKey)
                scheduleStaleRefresh(url: url, key: diskKey)
                return decoded
            }
        }

        // Remedia: a cancelled caller's decode above was not begun, so "no picture" here does not mean
        // that none is on disk: nothing is downloaded for a caller who no longer waits. It is handed
        // what another load has put in memory meanwhile, as step 1 would hand it: the cell that
        // cancelled it may have painted that very picture, and "no picture" would take it off.
        if Task.isCancelled { return decodedCache.object(forKey: memKey) }  // Remedia: its tier.

        // 3. Download original bytes (coalesced), then decode to the requested size
        guard let data = await fetchOriginalData(url: url, key: diskKey) else { return nil }
        guard let decoded = await decodeDownsampled(data: data, maxPixelSize: quality.maxPixelSize) else {
            // These bytes won't decode on a later try, so don't fetch them again for every cell.
            markMissing(url)
            return nil
        }
        decodedCache.setObject(decoded, forKey: memKey, cost: Self.byteCost(decoded))
        return decoded
    }

    /// Get an image at full resolution for hero/backdrop surfaces.
    /// Thin wrapper over `image(for:quality:)` — kept for call-site clarity.
    func imageFullSize(for url: URL, forceRefresh: Bool = false) async -> UIImage? {
        await image(for: url, quality: .full, forceRefresh: forceRefresh)
    }

    /// Prefetch images (30 at most, 8 at a time), decoded at `quality`.
    /// For a later `.full` read of the same artwork use `warmFullSize`: `.thumb` downloads a smaller copy.
    // Remedia: part of the caller's own task, where it was a detached task nobody could stop: cancel the task and
    // what is still downloading for it is let go (a download another caller waits on goes on). Give the task the
    // priority it should run at; a prefetch was `.utility`.
    func prefetch(urls: [URL], quality: ImageQuality = .thumb) async {
        await withTaskGroup(of: Void.self) { group in
            var count = 0
            for url in urls.prefix(30) {
                if Task.isCancelled { break }
                if count >= 8 {
                    await group.next()
                    count -= 1
                }
                group.addTask { _ = await self.image(for: url, quality: quality) }
                count += 1
            }
        }
    }

    /// Downloads to disk, without decoding, the bytes a `.full` read of `url` will ask for.
    // Remedia: the copy `.full` asks for, where it was the file itself, with the file itself when the server will
    // not size it, as `image(for:quality:)` does.
    func warmFullSize(_ url: URL) async {
        let sized = ImageQuality.full.requestURL(for: url)
        if await warm(sized) || sized == url || Task.isCancelled { return }
        if await warm(url) { markMissing(sized) }
    }

    /// Whether `url`'s bytes are on disk, after downloading them if they were not.
    private func warm(_ url: URL) async -> Bool {
        let key = cacheKey(for: url)
        if let dir = cacheDirectory, FileManager.default.fileExists(atPath: dir.appendingPathComponent(key).path) { return true }
        return await fetchOriginalData(url: url, key: key) != nil
    }

    /// Clear all cached images
    func clearAll() async {
        clearDecodedImages()  // Remedia: every tier.
        cacheMetadata.removeAll()
        indexRead = true  // Remedia: a launch that reads the old index after this takes none of it.
        diskBytes = 0
        missingURLs.removeAll()

        guard let dir = cacheDirectory else { return }
        try? FileManager.default.removeItem(at: dir)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        saveMetadata()
    }

    /// Get total disk cache size in bytes
    func getCacheSize() -> Int64 {
        guard let dir = cacheDirectory else { return 0 }
        var size: Int64 = 0

        if let files = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.fileSizeKey]) {
            for file in files {
                if let fileSize = try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize {
                    size += Int64(fileSize)
                }
            }
        }
        return size
    }

    /// Get formatted cache size string
    func getFormattedCacheSize() -> String {
        let bytes = getCacheSize()
        let formatter = ByteCountFormatter()
        formatter.allowedUnits = [.useKB, .useMB, .useGB]
        formatter.countStyle = .file
        return formatter.string(fromByteCount: bytes)
    }

    /// Get raw image data for a URL (for Vision processing)
    /// Returns cached data or downloads if needed
    func imageData(for url: URL) async -> Data? {
        let key = cacheKey(for: url)

        // Check disk cache first
        if let cacheDir = cacheDirectory,
           let data = await readFile(cacheDir.appendingPathComponent(key)) {  // Remedia: off the actor.
            return data
        }

        // Download (coalesced) and persist if needed
        return await fetchOriginalData(url: url, key: key)
    }

    /// The image's width in pixels, read from its header without decoding. Fetches and caches the original.
    func pixelWidth(for url: URL) async -> Int? {
        guard let data = await imageData(for: url),
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        else { return nil }
        return properties[kCGImagePropertyPixelWidth] as? Int
    }

    // MARK: - Private Implementation

    private func scheduleStaleRefresh(url: URL, key: String) {
        // Remedia: asked here, on the actor the caller is on, where every hit started a task that came back to
        // the actor to ask it.
        guard let entry = cacheMetadata[key], Date().timeIntervalSince(entry.cachedAt) > defaultTTL else { return }
        Task.detached(priority: .low) { [weak self] in
            await self?.refreshIfStale(url: url, key: key)
        }
    }

    private func updateAccessTime(for key: String) {
        if var entry = cacheMetadata[key] {
            entry.lastAccessedAt = Date()
            cacheMetadata[key] = entry
            // Don't save immediately to avoid excessive I/O, will be saved on next write
        }
    }

    private func refreshIfStale(url: URL, key: String) async {
        guard let entry = cacheMetadata[key] else { return }
        let age = Date().timeIntervalSince(entry.cachedAt)

        // Refresh if older than TTL
        if age > defaultTTL {
            if await fetchOriginalData(url: url, key: key) != nil {
                // Drop decoded tiers so the next read re-decodes the fresh bytes.
                memoryCache.remove(key: key as NSString)  // Remedia: every tier.
            }
        }
    }

    /// Download the original image bytes, validate, persist to disk, and return them.
    /// Coalesced per-URL so concurrent requests share a single network fetch.
    private func fetchOriginalData(url: URL, key: String) async -> Data? {
        guard !missingURLs.contains(url) else { return nil }
        guard ["http", "https"].contains(url.scheme?.lowercased()) else { return nil }  // Remedia: web addresses only.
        if var existing = activeDownloads[url] {
            existing.waiters += 1
            activeDownloads[url] = existing
            return await wait(for: existing, url: url)
        }

        let id = UUID()
        let task = Task<Data?, Never> { [weak self] in
            guard let self = self else { return nil }

            defer {
                Task { await self.removeActiveDownload(for: url, id: id) }
            }

            // Bounded retry: a server's image endpoints can transiently 5xx, time
            // out, or return incomplete bytes under load. Retry those a couple of times
            // with backoff so a single blip doesn't strand a poster on the failure icon
            // forever. A 4xx (the art genuinely isn't there) is terminal — no retry.
            let maxAttempts = 3
            let backoff: [UInt64] = [500_000_000, 1_500_000_000] // ns before retries 2 and 3

            for attempt in 0..<maxAttempts {
                let isLastAttempt = attempt == maxAttempts - 1
                do {
                    // Remedia: the body stops at `downloadLimit`; past it, it is no picture and is not tried again.
                    let (data, response) = try await BoundedDownload.data(
                        for: URLRequest(url: url), limit: Self.downloadLimit, session: self.session)

                    guard let httpResponse = response as? HTTPURLResponse else {
                        return nil
                    }

                    let status = httpResponse.statusCode
                    if status == 200 {
                        // Validate image data is complete before caching. Incomplete or
                        // corrupt bytes are treated as a transient failure (retryable).
                        guard self.isUsableImage(data) else {
                            print("💾 ImageCacheManager: incomplete/corrupt image data from \(url.lastPathComponent) (attempt \(attempt + 1)/\(maxAttempts))")
                            if isLastAttempt { return nil }
                            try? await Task.sleep(nanoseconds: backoff[attempt])
                            continue
                        }

                        // Remedia: the file is written off the actor, and only its bookkeeping is done there.
                        if await self.writeFile(data, key: key) { await self.recordSaved(key: key, size: Int64(data.count)) }
                        return data
                    }

                    // 5xx is transient (retry); 4xx and other statuses are terminal.
                    if (500...599).contains(status), !isLastAttempt {
                        print("💾 ImageCacheManager: HTTP \(status) for \(url.lastPathComponent), retrying (attempt \(attempt + 1)/\(maxAttempts))")
                        try? await Task.sleep(nanoseconds: backoff[attempt])
                        continue
                    }
                    if (400...499).contains(status), status != 408, status != 429 { await self.markMissing(url) }
                    return nil
                } catch {
                    if Task.isCancelled { return nil }
                    if error is BoundedDownload.TooLarge { await self.markMissing(url); return nil }  // Remedia
                    // Network error / timeout — retryable.
                    print("💾 ImageCacheManager: Download failed for \(url.lastPathComponent) (attempt \(attempt + 1)/\(maxAttempts)): \(error.localizedDescription)")
                    if isLastAttempt { return nil }
                    try? await Task.sleep(nanoseconds: backoff[attempt])
                    continue
                }
            }
            return nil
        }

        let download = Download(id: id, task: task, waiters: 1)
        activeDownloads[url] = download
        return await wait(for: download, url: url)
    }

    private func wait(for download: Download, url: URL) async -> Data? {
        await withTaskCancellationHandler {
            await download.task.value
        } onCancel: {
            Task { await self.dropWaiter(for: url, id: download.id) }
        }
    }

    private func dropWaiter(for url: URL, id: UUID) {
        guard var download = activeDownloads[url], download.id == id else { return }
        download.waiters -= 1
        if download.waiters > 0 {
            activeDownloads[url] = download
        } else {
            activeDownloads[url] = nil
            download.task.cancel()
        }
    }

    private func markMissing(_ url: URL) {
        missingURLs.insert(url)
    }

    private func removeActiveDownload(for url: URL, id: UUID) {
        if activeDownloads[url]?.id == id { activeDownloads[url] = nil }
    }

    // MARK: - Disk Operations

    // Remedia: the write was here, on the actor.
    @concurrent
    nonisolated private func writeFile(_ data: Data, key: String) async -> Bool {
        guard let cacheDir = cacheDirectory else { return false }
        let fileURL = cacheDir.appendingPathComponent(key)
        Self.remediaDiskWork?(ObjectIdentifier(self), "file", fileURL)
        do {
            if (try? data.write(to: fileURL, options: .atomic)) != nil { return true }
            // The launch makes the folder at utility priority: on a new install, or after tvOS has emptied Caches, a
            // download can come first. Make it here, and try once more.
            try? FileManager.default.createDirectory(at: cacheDir, withIntermediateDirectories: true)
            try data.write(to: fileURL, options: .atomic)
            return true
        } catch {
            print("💾 ImageCacheManager: Failed to save image to disk: \(error.localizedDescription)")
            return false
        }
    }

    @concurrent
    nonisolated private func readFile(_ fileURL: URL) async -> Data? {  // Remedia: a file read off the actor.
        try? Data(contentsOf: fileURL)
    }

    private func recordSaved(key: String, size: Int64) {  // Remedia: saveToDisk's bookkeeping.
        diskBytes? += size - (cacheMetadata[key]?.fileSize ?? 0)
        cacheMetadata[key] = ImageCacheEntry(url: nil, cachedAt: Date(), lastAccessedAt: Date(), fileSize: size)
        scheduleMetadataSave()
        evictIfNeeded()
    }

    // MARK: - LRU Eviction

    private func evictIfNeeded() {
        // Remedia: nothing is evicted until remediaLaunch has measured the folder, off the actor.
        guard let currentSize = diskBytes, currentSize > maxDiskCacheSize else { return }

        // Sort by last accessed time (oldest first)
        let sortedEntries = cacheMetadata.sorted { $0.value.lastAccessedAt < $1.value.lastAccessedAt }

        var freedSpace: Int64 = 0
        let targetFreeSpace = currentSize - (maxDiskCacheSize * 8 / 10)  // Free up to 80% of max

        guard let cacheDir = cacheDirectory else { return }

        for (key, entry) in sortedEntries {
            if freedSpace >= targetFreeSpace { break }

            let fileURL = cacheDir.appendingPathComponent(key)
            do {
                try FileManager.default.removeItem(at: fileURL)
                freedSpace += entry.fileSize
                diskBytes? -= entry.fileSize
                cacheMetadata.removeValue(forKey: key)
                // Drop any decoded tiers for this key
                memoryCache.remove(key: key as NSString)  // Remedia: every tier.
            } catch {
                // File might already be gone
            }
        }

        scheduleMetadataSave()
    }

    // MARK: - Metadata Persistence

    // Remedia: at launch the index is read and decoded, and the folder listed and measured, off the actor,
    // where both were done on it, at the first picture and the first download. A download
    // before this ends is recorded as before: the index read merges under it, and eviction waits.
    func remediaLaunch() async {
        guard let dir = cacheDirectory else { return }
        let decoded = await readIndex(in: dir)
        if !indexRead {
            indexRead = true
            // Entries saved before this load ran are newer than the file's, and were not written: write them now.
            let recorded = !cacheMetadata.isEmpty
            cacheMetadata = (decoded ?? [:]).merging(cacheMetadata) { _, new in new }
            // One-time drop of the URLs older builds wrote into the metadata file.
            let hadURLs = decoded?.contains(where: { $0.value.url != nil }) ?? false
            if hadURLs { for key in cacheMetadata.keys { cacheMetadata[key]?.url = nil } }
            if recorded || hadURLs { saveMetadata() }
        }
        let size = await measure(dir, tracked: cacheMetadata)
        if diskBytes == nil { diskBytes = size }
        evictIfNeeded()
    }

    @concurrent
    nonisolated private func readIndex(in dir: URL) async -> [String: ImageCacheEntry]? {
        let fileURL = dir.appendingPathComponent(metadataFileName)
        Self.remediaDiskWork?(ObjectIdentifier(self), "readIndex", fileURL)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        guard let data = try? Data(contentsOf: fileURL) else { return nil }
        return try? JSONDecoder().decode([String: ImageCacheEntry].self, from: data)
    }

    /// Lists the cache once: sums its size and deletes files the metadata doesn't track (a file
    /// written within the save debounce of the app being killed), which LRU eviction can't reach.
    /// Remedia: off the actor, so only a file last written ten minutes ago or more counts as one the
    /// metadata doesn't track: a file written while the folder is listed has not been recorded yet.
    @concurrent
    nonisolated private func measure(_ dir: URL, tracked: [String: ImageCacheEntry]) async -> Int64 {
        Self.remediaDiskWork?(ObjectIdentifier(self), "measure", dir)
        let keys: Set<URLResourceKey> = [.fileSizeKey, .contentModificationDateKey]
        guard let files = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: Array(keys))
        else { return 0 }
        let settled = Date().addingTimeInterval(-600)
        var size: Int64 = 0
        for file in files where file.lastPathComponent != metadataFileName {
            let values = try? file.resourceValues(forKeys: keys)
            if tracked[file.lastPathComponent] == nil, (values?.contentModificationDate ?? .distantPast) < settled {
                try? FileManager.default.removeItem(at: file)
                continue
            }
            size += Int64(values?.fileSize ?? 0)
        }
        return size
    }

    /// Writes the metadata at most every 5 s instead of once per download.
    private func scheduleMetadataSave() {
        guard !metadataSaveScheduled else { return }
        metadataSaveScheduled = true
        Task {
            try? await Task.sleep(for: .seconds(5))
            metadataSaveScheduled = false
            saveMetadata()
        }
    }

    // Remedia: not private, so a test can ask for it; and the index is encoded and written on a queue of its own,
    // from a copy taken here, where it was done on the actor every 5 s while downloads ran.
    func saveMetadata() {
        guard indexRead, let cacheDir = cacheDirectory else { return }
        let fileURL = cacheDir.appendingPathComponent(metadataFileName)
        let index = cacheMetadata, cache = ObjectIdentifier(self)
        Self.indexQueue.async {
            Self.remediaDiskWork?(cache, "index", fileURL)
            guard let data = try? JSONEncoder().encode(index) else { return }
            try? data.write(to: fileURL, options: .atomic)
        }
    }

    // MARK: - Image Decoding

    nonisolated private func decodedImage(_ image: UIImage) -> UIImage {
        if #available(tvOS 15.0, iOS 15.0, *) {
            return image.preparingForDisplay() ?? image
        }
        return image
    }

    /// Complete bytes ImageIO can read, or an SVG, which it can't.
    nonisolated private func isUsableImage(_ data: Data) -> Bool {
        if let source = CGImageSourceCreateWithData(data as CFData, nil),
           CGImageSourceGetStatus(source) == .statusComplete,
           CGImageSourceGetCount(source) > 0 {
            return true
        }
        return SVGRasterizer.isSVG(data)
    }

    /// Decode original bytes to a display-sized bitmap, off the actor (and off the main thread).
    private func decodeDownsampled(data: Data, maxPixelSize: CGFloat) async -> UIImage? {
        await Task.detached(priority: .userInitiated) { [self] in
            // Remedia: the ImageFileDecode interval, a download's decode.
            let perf = PerfTrace.begin(.imageFileDecode, "download \(Int(maxPixelSize)) px")
            defer { PerfTrace.end(perf) }
            return await self.downsampledImage(from: data, maxPixelSize: maxPixelSize)
        }.value
    }

    /// Load the stored original bytes from disk and decode at `maxPixelSize`.
    /// Runs outside actor isolation for parallel decode.
    // Remedia: `@concurrent` keeps that true now that `loadImage` calls this itself, with no detached
    // task around it: without it this would run on the cache's own actor, one decode at a time. And it
    // asks first whether its caller still waits: one cancelled before its decode began decodes nothing.
    @concurrent
    nonisolated private func loadFromDisk(cacheDir: URL, key: String, maxPixelSize: CGFloat) async -> UIImage? {
        guard !Task.isCancelled else { return nil }
        // Remedia: the ImageFileDecode interval, a read from disk and its decode.
        let perf = PerfTrace.begin(.imageFileDecode, "disk \(Int(maxPixelSize)) px")
        defer { PerfTrace.end(perf) }
        let fileURL = cacheDir.appendingPathComponent(key)
        guard let data = try? Data(contentsOf: fileURL) else {
            return nil
        }

        guard isUsableImage(data) else {
            // Data is corrupt or incomplete - delete the cached file
            try? FileManager.default.removeItem(at: fileURL)
            print("💾 ImageCacheManager: Deleted corrupt cached image: \(key)")
            return nil
        }

        // Decode directly at the target size without allocating a full-resolution buffer.
        if let downsampled = await downsampledImage(from: data, maxPixelSize: maxPixelSize) {
            return downsampled
        }

        // Fallback to standard decoding if downsampling fails
        guard let image = UIImage(data: data) else {
            try? FileManager.default.removeItem(at: fileURL)
            return nil
        }
        return decodedImage(image)
    }

    // MARK: - GPU-Efficient Downsampling

    /// Downsample image data to `maxPixelSize` (longest edge, in pixels) using CGImageSource.
    /// Decodes directly at the target size without allocating a full-resolution buffer, and
    /// will not upscale beyond the source's native resolution.
    nonisolated private func downsampledImage(from data: Data, maxPixelSize: CGFloat) async -> UIImage? {
        let options: [CFString: Any] = [
            kCGImageSourceShouldCache: false
        ]

        guard let imageSource = CGImageSourceCreateWithData(data as CFData, options as CFDictionary) else {
            return nil
        }

        let downsampleOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,  // Decode now (in background)
            kCGImageSourceCreateThumbnailWithTransform: true,  // Apply EXIF orientation
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
        ]

        guard let downsampledImage = CGImageSourceCreateThumbnailAtIndex(imageSource, 0, downsampleOptions as CFDictionary) else {
            let svg = await SVGRasterizer.decode(data, maxPixelSize: maxPixelSize)
            return svg.map { UIImage(cgImage: $0) }
        }

        return UIImage(cgImage: downsampledImage)
    }
}
