// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import Foundation

/// Which letters of a title the typed query matches, read as the Search page reads a name
/// (`SearchRank.normalized`: capitals, accents and punctuation do not count). The ranges are the
/// title's own letters, so what is drawn keeps its capitals, accents and punctuation.
nonisolated enum RemediaSearchEmphasis {
    static func ranges(in title: String, query: String) -> [NSRange] {
        let wanted = Array(SearchRank.normalized(query))
        guard !wanted.isEmpty else { return [] }
        // The title as `normalized` makes it, each letter beside the stretch of the title it came from.
        var letters: [Character] = []
        var from: [Range<String.Index>] = []
        var separatorStart: String.Index?
        var index = title.startIndex
        while index < title.endIndex {
            let next = title.index(after: index)
            let folded = String(title[index]).folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            for ch in folded {
                if ch.isLetter || ch.isNumber {
                    if let start = separatorStart, !letters.isEmpty {
                        letters.append(" ")
                        from.append(start..<index)
                    }
                    separatorStart = nil
                    letters.append(ch)
                    from.append(index..<next)
                } else if ch.isWhitespace || ch == "-" || ch == "_" || ch == "." || ch == "," || ch == ":" {
                    if separatorStart == nil { separatorStart = index }
                }
            }
            index = next
        }
        // Every place the query stands, left to right, each from its first letter to its last.
        var found: [NSRange] = []
        var at = 0
        while at + wanted.count <= letters.count {
            if Array(letters[at..<at + wanted.count]) == wanted {
                found.append(NSRange(from[at].lowerBound..<from[at + wanted.count - 1].upperBound, in: title))
                at += wanted.count
            } else {
                at += 1
            }
        }
        return found
    }
}
