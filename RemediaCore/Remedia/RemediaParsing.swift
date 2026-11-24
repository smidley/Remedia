// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaParsing.swift
//  Remedia
//
//  Live TV's guides and playlists are read here, one at a time and off Swift's pool.
//
//  The parsers are actors and read a whole document inside an actor call, which on Swift's pool
//  holds one of its threads for as long as the document takes. Measured: a guide of 300
//  channels (15 MB) at 0.9 s and one of 1,000 (51 MB) at 3.0 s, in a simulator on a Mac. The pool
//  has as many threads as the device has cores, three on a 2nd-generation Apple TV 4K, and the
//  background preload reads every source at once two seconds after a start, while Home loads. As
//  the Continue Watching card's analysis does (`offPool`), a read now waits on a queue of its own,
//  and its task holds no thread of the pool meanwhile.
//
//  ponytail: one queue for every source, so two sources' guides are read one after the other and
//  not side by side. A queue for each source if a start with several large guides is ever too slow.
//

import Foundation

nonisolated enum RemediaParsing {
    /// Utility, as the card cache's queue, and the least a read runs at. What a read leaves to be freed is freed as it
    /// ends, not once the queue has read every guide queued with it.
    static let queue = DispatchQueue(label: "remedia.live-tv-parsing", qos: .utility, autoreleaseFrequency: .workItem)

    /// `work`, run on the queue at the priority of the task that asked, and waited for without a thread of Swift's pool.
    /// A read queued behind others raises them to its own priority while it waits (Dispatch's own).
    /// ponytail: a visit that joins a load the background preload started raises that task, and not its read already
    /// on the queue, which goes on at utility; `withTaskPriorityEscalationHandler` could raise it if that ever shows.
    static func run<T: Sendable>(_ work: @escaping @Sendable () throws -> T) async throws -> T {
        let qos: DispatchQoS = switch Task.currentPriority {
        case .userInitiated...: .userInitiated
        case .medium...: .default
        default: .utility
        }
        return try await withCheckedThrowingContinuation { continuation in
            queue.async(qos: qos, flags: .enforceQoS) { continuation.resume(with: Result(catching: work)) }
        }
    }
}

/// A guide's download, handed to the reading queue, which takes it out once it has inflated it.
/// A gzipped guide of tens of megabytes was held for the whole read beside the XML it inflated to: by the caller that
/// fetched it, by `parse(data:)`'s parameter and by the read's closure. Handed in this box, nothing else holds it, and
/// what the read takes out goes with the inflation's scope. A guide that is no gzip is read as it came, so there is
/// nothing to let go of.
nonisolated final class RemediaGuideDownload: @unchecked Sendable {
    // Unchecked: made by the caller, handed once to the reading queue (Dispatch orders the two) and touched only there.
    private var data: Data?

    init(_ data: Data) { self.data = data }

    /// Whether the read has taken the download, for the tests.
    var isTaken: Bool { data == nil }

    /// The download, and nothing from then on.
    func take() -> Data {
        defer { data = nil }
        return data ?? Data()
    }

    /// For the tests: told on the reading queue as the XML is about to be read.
    nonisolated(unsafe) static var whenReading: ((RemediaGuideDownload) -> Void)?
}
