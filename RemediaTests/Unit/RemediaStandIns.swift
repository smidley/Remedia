// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaStandIns.swift
//  RemediaTests
//
//  What Remedia's tests add to the stand-ins they share with the other tests.
//

import Foundation
@testable import Remedia

/// The stand-in server says which collections hold a title, as a Jellyfin server does: whatever
/// it keeps under `collectionsKey(of:)` in `childrenByParent`. None, unless a test puts some there.
extension StubMediaProvider: RemediaCollectionLookup {
    static func collectionsKey(of itemID: String) -> String { "collections-holding:" + itemID }
    /// How long every stand-in takes to say which collections hold a title. A test that sets it
    /// puts nil back.
    nonisolated(unsafe) static var collectionLookupDelay: Duration?

    func remediaCollections(holding ref: MediaItemRef) async -> [MediaItem] {
        if let delay = Self.collectionLookupDelay {
            do { try await Task.sleep(for: delay) } catch { return [] }
        }
        Self.counts.withLock { Self.collectionLookupsAnswered += 1 }
        return childrenByParent[Self.collectionsKey(of: ref.itemID)] ?? []
    }

    private static let counts = NSLock()
    /// How many times a stand-in has said which collections hold a title. A test that reads it sets it to 0 first.
    nonisolated(unsafe) static var collectionLookupsAnswered = 0
    /// Set to a number, each ask for a collection's members waits until that many are waiting, two seconds at
    /// the most: `membersMet` then says whether they were asked together. A test that sets it puts nil back.
    nonisolated(unsafe) static var membersToMeet: Int? {
        didSet { counts.withLock { (membersWaiting, membersMet) = (0, false) } }
    }
    nonisolated(unsafe) static var membersMet = false
    nonisolated(unsafe) private static var membersWaiting = 0

    /// What the stand-in keeps under the collection's id, as its page is given it: the first `limit` of them, or all.
    func remediaMembers(of collection: MediaItemRef, limit: Int?) async -> [MediaItem]? {
        if let meet = Self.membersToMeet {
            Self.counts.withLock { Self.membersWaiting += 1 }
            for _ in 0..<200 {
                if Self.counts.withLock({ Self.membersWaiting >= meet }) {
                    Self.counts.withLock { Self.membersMet = true }
                    break
                }
                try? await Task.sleep(for: .milliseconds(10))
            }
        }
        guard let members = childrenByParent[collection.itemID] else { return nil }
        return limit.map { Array(members.prefix($0)) } ?? members
    }
}
