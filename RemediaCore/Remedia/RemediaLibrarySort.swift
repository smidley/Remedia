// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaLibrarySort.swift
//  Remedia
//
//  A library opens from A to Z, and a sort chosen for it is remembered each time. Before, it
//  opened on Recently Added. This says which sort a library opens in.
//

import Foundation

nonisolated enum RemediaLibrarySort {
    /// The sort a library opens in: the one `chosen` for it, or A to Z when none was. A chosen
    /// Recently Added stays, a choice like any other.
    static func opening(chosen: LibrarySortOption?) -> LibrarySortOption {
        chosen ?? .titleAsc
    }
}
