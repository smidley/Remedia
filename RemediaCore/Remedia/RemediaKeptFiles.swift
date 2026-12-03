// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import Foundation

/// Where a store keeps a record it can make again (rows of cards, network logos): the three calls of
/// `UserDefaults` such a store makes. `UserDefaults` takes them as it is, so a test can still hand a
/// store a scratch suite and read what was kept there.
protocol RemediaKeptRecords: AnyObject {
    func data(forKey key: String) -> Data?
    func set(_ value: Any?, forKey key: String)
    func removeObject(forKey key: String)
}

extension UserDefaults: RemediaKeptRecords {}

/// The app's kept records, a file each under Caches, written off the main thread. In `UserDefaults`
/// each write of such a record rewrote the settings file and told every observer of the settings
/// (every page drawn, the iCloud mirror) that a setting had changed.
///
/// What is written is held in memory at once, so a read right after a write sees it. A record an
/// older build kept in the settings is read from there once, moved to its file and taken out of the
/// settings. tvOS may empty Caches: a store then makes its record again, as at a first start.
final class RemediaKeptFiles: RemediaKeptRecords, @unchecked Sendable {
    static let shared = RemediaKeptFiles(
        folder: FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("RemediaKept"),
        legacy: .standard)

    /// For a store handed `defaults`: the app's own files for the standard settings, else the suite itself.
    static func records(for defaults: UserDefaults) -> RemediaKeptRecords {
        defaults === UserDefaults.standard ? shared : defaults
    }

    let folder: URL
    private let legacy: UserDefaults?
    private let lock = NSLock()
    /// What this run knows of each key: the record, or nil for none. Never emptied: a handful of keys.
    private var memory: [String: Data?] = [:]
    private let queue = DispatchQueue(label: "remedia.kept-files", qos: .utility)

    init(folder: URL, legacy: UserDefaults?) {
        self.folder = folder
        self.legacy = legacy
    }

    func data(forKey key: String) -> Data? {
        lock.lock()
        defer { lock.unlock() }
        if let known = memory[key], let known { return known }
        if memory[key] == nil, let read = try? Data(contentsOf: file(key)) {
            memory[key] = read
            return read
        }
        // An older build's record, or one a test put in the settings: moved to its file once.
        if let old = legacy?.data(forKey: key) {
            memory[key] = old
            write(old, key)
            legacy?.removeObject(forKey: key)
            return old
        }
        memory[key] = .some(nil)
        return nil
    }

    func set(_ value: Any?, forKey key: String) {
        guard let data = value as? Data else { return removeObject(forKey: key) }
        lock.lock()
        memory[key] = data
        write(data, key)
        lock.unlock()
        if legacy?.object(forKey: key) != nil { legacy?.removeObject(forKey: key) }
    }

    func removeObject(forKey key: String) {
        lock.lock()
        memory[key] = .some(nil)
        write(nil, key)
        lock.unlock()
        if legacy?.object(forKey: key) != nil { legacy?.removeObject(forKey: key) }
    }

    /// Every record whose key ends in `suffix` (a user's own: `RemediaProfiles.scoped`).
    func removeAll(endingIn suffix: String) {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        let keys = Set(names.compactMap { $0.removingPercentEncoding })
            .union(lock.withLock { memory.keys })
        for key in keys where key.hasSuffix(suffix) { removeObject(forKey: key) }
    }

    /// Waits until every write asked for so far is on disk. For tests.
    func settle() { queue.sync {} }

    private func file(_ key: String) -> URL {
        folder.appendingPathComponent(key.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? key)
    }

    /// Called under the lock, so writes reach the queue in the order they were asked for.
    private func write(_ data: Data?, _ key: String) {
        let url = file(key), folder = folder
        queue.async {
            if let data {
                try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                try? data.write(to: url, options: .atomic)
            } else {
                try? FileManager.default.removeItem(at: url)
            }
        }
    }
}
