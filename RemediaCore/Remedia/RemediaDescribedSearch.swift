// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import Foundation

/// A search said as a sentence ("the one where they escape in tiny cars"): which titles' words it holds.
/// Worked out in the app from descriptions it already has; no server is asked to understand anything.
// ponytail: word matching with English endings, no synonyms ("comes back" does not find "returns").
// A model on the user's server is the next step if this falls short.
nonisolated enum RemediaDescribedSearch {
    /// Symbols a title may stand in for a letter: a server matches the name as it is spelled.
    private static let lookAlikes: [Character: Character] = ["¢": "c", "$": "s", "@": "a", "€": "e"]

    /// Whether a title spelled with such a symbol reads as the typed words ("Ri¢h" for "rich").
    static func spelled(_ title: String, matches query: String) -> Bool {
        guard title.contains(where: { lookAlikes[$0] != nil }) else { return false }
        return SearchRank.of(String(title.map { lookAlikes[$0] ?? $0 }), query: query) >= .wordPrefix
    }

    struct Entry: Sendable {
        let title: String
        let body: String
    }

    /// Words a sentence is padded with, which say nothing about the title.
    private static let filler: Set<String> = [
        "a", "about", "after", "an", "and", "are", "as", "at", "be", "been", "before", "but", "by", "can", "did",
        "do", "does", "episode", "episodes", "film", "for", "from", "get", "gets", "go", "goes", "guy", "has",
        "have", "he", "her", "his", "how", "i", "in", "is", "it", "its", "keep", "keeps", "man", "me", "movie",
        "movies", "my", "no", "not", "of", "on", "one", "or", "out", "people", "s", "scene", "series", "she",
        "show", "shows", "some", "someone", "that", "the", "their", "them", "there", "these", "they", "this",
        "those", "to", "was", "were", "what", "whats", "when", "where", "which", "who", "whose", "why", "with",
        "woman", "you", "your",
    ]

    private static func tokens(_ text: String) -> [String] {
        SearchRank.normalized(text).split(separator: " ").map(String.init)
    }

    /// A word without its English ending, so "robberies" is "robbery" and "planning" is "plans".
    static func stem(_ word: String) -> String {
        var w = word
        if w.count > 5, w.hasSuffix("ing") {
            w = undoubled(String(w.dropLast(3)))
        } else if w.count > 4, w.hasSuffix("ed") {
            w = undoubled(String(w.dropLast(2)))
        } else if w.count > 3, w.hasSuffix("s"), !w.hasSuffix("ss") {
            w.removeLast()
        }
        if w.count > 3, w.hasSuffix("e") { w.removeLast() }
        if w.count > 3, w.hasSuffix("y") { w = w.dropLast() + "i" }
        return w
    }

    private static func undoubled(_ w: String) -> String {
        guard let last = w.last, !"aeiouls".contains(last), w.dropLast().last == last else { return w }
        return String(w.dropLast())
    }

    /// Three words or more read as a description; fewer are a name.
    static func isDescription(_ query: String) -> Bool { tokens(query).count >= 3 }

    /// The words that say something, stemmed, each once, less those of `name`.
    static func words(_ text: String, without name: String = "") -> [String] {
        var seen = Set(tokens(name).map(stem))
        return tokens(text).filter { !filler.contains($0) }.map(stem).filter { seen.insert($0).inserted }
    }

    /// The entries holding at least `minimum` of `words` (all of them, when fewer), best first. A rarer
    /// word counts more, and a word in the title twice.
    static func ranked(_ words: [String], in entries: [Entry], minimum: Int, limit: Int) -> [Int] {
        guard !words.isEmpty else { return [] }
        let titles = entries.map { Set(tokens($0.title).map(stem)) }
        let bodies = entries.map { Set(tokens($0.body).map(stem)) }
        var weights: [String: Double] = [:]
        for word in words {
            let holding = entries.indices.count { titles[$0].contains(word) || bodies[$0].contains(word) }
            weights[word] = log(Double(entries.count + 1) / Double(holding + 1)) + 0.1
        }
        let needed = min(minimum, words.count)
        let scored: [(index: Int, score: Double)] = entries.indices.compactMap { index in
            var held = 0, score = 0.0
            for word in words {
                let inTitle = titles[index].contains(word)
                guard inTitle || bodies[index].contains(word) else { continue }
                held += 1
                score += (weights[word] ?? 0) * (inTitle ? 2 : 1)
            }
            return held >= needed ? (index, score) : nil
        }
        return scored.sorted { $0.score == $1.score ? $0.index < $1.index : $0.score > $1.score }
            .prefix(limit).map(\.index)
    }

    /// The show the sentence names: the longest name standing in it whole, a leading article aside.
    // ponytail: a show named by one everyday word is found in sentences that do not mean it; its row
    // then shows only episodes that hold other words of the sentence.
    static func show(in query: String, among names: [String]) -> Int? {
        let padded = " " + tokens(query).joined(separator: " ") + " "
        var best: (index: Int, length: Int)?
        for (index, name) in names.enumerated() {
            var words = tokens(name)
            if let first = words.first, ["the", "a", "an"].contains(first), words.count > 1 { words.removeFirst() }
            let bare = words.joined(separator: " ")
            guard bare.count >= 3, words.contains(where: { !filler.contains($0) }),
                  padded.contains(" \(bare) "), bare.count > (best?.length ?? 0) else { continue }
            best = (index, bare.count)
        }
        return best?.index
    }
}

/// Words the viewer remembers, looked for in one title's subtitle lines. A line often runs over two
/// cues, so each cue is also read with the one after it.
nonisolated enum RemediaLineSearch {
    struct Line: Sendable, Equatable {
        let time: TimeInterval
        let text: String
    }

    private static func tokens(_ text: String) -> [String] {
        SearchRank.normalized(text.replacingOccurrences(of: "\n", with: " "))
            .split(separator: " ").map { RemediaDescribedSearch.stem(String($0)) }
    }

    static func lines(matching query: String, in cues: [SubtitleCue], limit: Int = 10) -> [Line] {
        let asked = tokens(query)
        let words = Set(asked)
        guard !words.isEmpty else { return [] }
        let phrase = " " + asked.joined(separator: " ") + " "
        let needed = words.count <= 2 ? 1.0 : 0.6
        let read = cues.map { tokens($0.text) }
        // The share of the words held, and one more for the words as they were said.
        func score(_ held: [String]) -> Double {
            let share = Double(words.intersection(held).count) / Double(words.count)
            return share + ((" " + held.joined(separator: " ") + " ").contains(phrase) ? 1 : 0)
        }
        let alone = read.map(score)
        var found: [(first: Int, last: Int, score: Double)] = []
        for i in cues.indices {
            var best = (first: i, last: i, score: alone[i])
            if i + 1 < cues.count, cues[i + 1].startTime - cues[i].endTime < 5 {
                let both = score(read[i] + read[i + 1])
                if both > max(alone[i], alone[i + 1]) { best = (i, i + 1, both) }
            }
            if best.score >= needed { found.append(best) }
        }
        var taken = Set<Int>()
        var lines: [(line: Line, score: Double)] = []
        for hit in found.sorted(by: { $0.score == $1.score ? $0.first < $1.first : $0.score > $1.score }) {
            guard lines.count < limit, taken.isDisjoint(with: (hit.first - 1)...(hit.last + 1)) else { continue }
            taken.formUnion(hit.first...hit.last)
            let text = cues[hit.first...hit.last].map(\.text).joined(separator: " ")
                .replacingOccurrences(of: "\n", with: " ")
            lines.append((Line(time: cues[hit.first].startTime, text: text), hit.score))
        }
        return lines.map(\.line)
    }
}
