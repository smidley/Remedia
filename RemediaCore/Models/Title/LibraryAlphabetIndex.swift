// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2025-2026 Bain Gurley

//
//  LibraryAlphabetIndex.swift
//  Remedia
//
//  Per-letter item counts for a library section, and the letter → grid
//  offset table the alphabet bar jumps by.
//

import Foundation

/// How many items in a library have a sort title starting with `title`
/// ("#" for digits and symbols, then the letters the library contains).
nonisolated struct LibraryFirstCharacter: Sendable, Equatable {
    let title: String
    let size: Int
}

/// Letter → grid offset table for the library alphabet bar. The server lists the
/// characters in title-sort order with a count each, so a letter's offset in
/// a `titleSort:asc` grid is the sum of the counts before it; a descending
/// grid walks the same list backwards. Empty characters are dropped so every
/// letter shown has something under it.
nonisolated struct LibraryAlphabetIndex: Equatable, Sendable {
    struct Entry: Equatable, Sendable {
        let title: String
        let offset: Int
    }

    let entries: [Entry]

    init(characters: [LibraryFirstCharacter], descending: Bool) {
        let ordered = descending ? Array(characters.reversed()) : characters
        var offset = 0
        var entries: [Entry] = []
        for character in ordered where character.size > 0 {
            entries.append(Entry(title: character.title, offset: offset))
            offset += character.size
        }
        self.entries = entries
    }

    /// The entry whose run of titles contains grid slot `slot`: the last
    /// entry whose offset is at or before it.
    func entryIndex(containing slot: Int) -> Int? {
        entries.lastIndex(where: { $0.offset <= slot })
    }
}
