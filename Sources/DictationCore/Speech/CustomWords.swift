import AppKit

/// Names and terms the user wants spelled their way.
enum CustomWords {
    static func load(_ defaults: UserDefaults = .standard) -> [String] {
        defaults.stringArray(forKey: SettingsKeys.customWords) ?? []
    }

    /// Adds one word or a list separated by commas or new lines. Trimmed, without blanks or repeats that
    /// differ only in case.
    static func adding(_ entry: String, to words: [String]) -> [String] {
        entry.split(whereSeparator: { $0 == "," || $0.isNewline }).reduce(into: words) { words, part in
            let word = part.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            guard !word.isEmpty, !words.contains(where: { $0.caseInsensitiveCompare(word) == .orderedSame }) else { return }
            words.append(word)
        }
    }
}

/// Replaces near-misses in a transcript with the custom spelling. Only words made of A-Z and numbers are matched.
struct WordCorrector {
    private struct Target {
        let spelling: String
        let key: [Character]
    }

    private let targets: [Target]
    /// Real words are never "corrected" into something that only looks similar.
    private let isRealWord: (String) -> Bool

    init(words: [String], isRealWord: @escaping (String) -> Bool) {
        targets = words.compactMap { word in
            let letters = word.filter { $0 != " " }
            guard !letters.isEmpty, letters.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }) else { return nil }
            return Target(spelling: word, key: Array(letters.lowercased()))
        }
        self.isRealWord = isRealWord
    }

    func correct(_ text: String) -> String {
        guard !targets.isEmpty else { return text }
        let tokens = text.matches(of: /[A-Za-z0-9]+/).map(\.range)
        var result = ""
        var copied = text.startIndex
        var index = 0
        while index < tokens.count {
            // The closest match wins, then the shorter one, so a neighbouring word is not swallowed.
            var best: (spelling: String, distance: Int, length: Int)?
            for length in 1...min(3, tokens.count - index) {
                let group = tokens[index..<index + length]
                // Words are only joined across single spaces, never across punctuation.
                let joined = zip(group, group.dropFirst()).allSatisfy { text[$0.upperBound..<$1.lowerBound] == " " }
                guard joined, let found = match(group.map { String(text[$0]) }) else { continue }
                if found.distance < best?.distance ?? .max { best = (found.spelling, found.distance, length) }
            }
            if let best {
                result += text[copied..<tokens[index].lowerBound] + best.spelling
                copied = tokens[index + best.length - 1].upperBound
                index += best.length
            } else {
                index += 1
            }
        }
        return result + text[copied...]
    }

    private func match(_ parts: [String]) -> (spelling: String, distance: Int)? {
        let key = Array(parts.joined().lowercased())
        if let exact = targets.first(where: { $0.key == key }) { return (exact.spelling, 0) }
        // Only guess when at least one part is not a word of its own.
        guard !parts.allSatisfy(isRealWord) else { return nil }
        let close = targets.compactMap { target -> (spelling: String, distance: Int)? in
            let allowed = target.key.count >= 8 ? 2 : target.key.count >= 4 ? 1 : 0
            // A matching first letter keeps a neighbouring word from being swallowed.
            guard allowed > 0, key.first == target.key.first else { return nil }
            let distance = Self.distance(key, target.key)
            return distance <= allowed ? (target.spelling, distance) : nil
        }
        return close.min { $0.distance < $1.distance }
    }

    /// Levenshtein distance.
    private static func distance(_ a: [Character], _ b: [Character]) -> Int {
        var row = Array(0...b.count)
        for (i, left) in a.enumerated() {
            var diagonal = row[0]
            row[0] = i + 1
            for (j, right) in b.enumerated() {
                let next = min(row[j + 1] + 1, row[j] + 1, diagonal + (left == right ? 0 : 1))
                diagonal = row[j + 1]
                row[j + 1] = next
            }
        }
        return row[b.count]
    }

    /// Asks the system spelling dictionary.
    @MainActor
    static func systemWordCheck(_ word: String) -> Bool {
        NSSpellChecker.shared.checkSpelling(of: word.lowercased(), startingAt: 0).location == NSNotFound
    }
}
