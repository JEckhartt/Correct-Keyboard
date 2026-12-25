import Foundation

/// Which words exist in a language and how common they are, from `Keyboard/Resources/words-*.txt`.
///
/// The file is memory-mapped and only its line starts are kept, so 400,000 words cost the keyboard
/// a few MB at most. See `scripts/make-word-lists.py` for the format.
public final class WordList: @unchecked Sendable {
    public struct Entry: Equatable, Sendable {
        /// 0 = never seen in the frequency source; two steps up is twice as often.
        public let level: Int
        /// A dictionary vouches for it. Otherwise it is only known from use: slang, names, sometimes typos.
        public let verified: Bool
        /// The right spelling, when this is a well-known mistake.
        public var correction: String?
    }

    public struct Match: Equatable, Sendable {
        public let word: String
        public let cost: Double
        public let entry: Entry
    }

    private let data: Data
    private let lines: [UInt32]
    /// The words common enough to propose, with the letters they contain for a quick first sieve.
    private let common: [UInt32]
    private let commonLetters: [UInt32]
    /// Whether the list is a dictionary, so a word that is missing from it is probably wrong.
    public let isDictionary: Bool
    /// Seen at least about 20 times: rarer words exist, but nobody meant them.
    static let commonLevel = 10

    public init?(url: URL) {
        guard let data = try? Data(contentsOf: url, options: .alwaysMapped), !data.isEmpty else { return nil }
        self.data = data
        var lines: [UInt32] = [], common: [UInt32] = [], letters: [UInt32] = [], verified = 0
        lines.reserveCapacity(data.count / 13)
        data.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) in
            var start = 0, tab = 0, mask: UInt32 = 0
            for i in 0..<bytes.count {
                let b = bytes[i]
                if b == 10 {
                    if tab > start {
                        lines.append(UInt32(start))
                        if i == tab + 2 { verified += 1 }
                        if Int(bytes[tab + 1]) - 33 >= WordList.commonLevel, bytes[tab + 2] != 62 {
                            common.append(UInt32(start))
                            letters.append(mask)
                        }
                    }
                    start = i + 1; tab = 0; mask = 0
                } else if b == 9 {
                    tab = i
                } else if tab == 0 {
                    mask |= WordList.bit(b)
                }
            }
        }
        self.lines = lines
        self.common = common
        self.commonLetters = letters
        self.isDictionary = verified * 2 > lines.count
    }

    @inline(__always) private static func bit(_ b: UInt8) -> UInt32 {
        let l = b | 0x20
        return l >= 97 && l <= 122 ? 1 << UInt32(l - 97) : 0
    }

    public var count: Int { lines.count }

    // MARK: - Exact lookup

    public func entry(_ word: String) -> Entry? {
        // The list writes "zo'n" with a straight apostrophe.
        let key = Array(word.replacingOccurrences(of: "’", with: "'").utf8)
        guard !key.isEmpty else { return nil }
        return data.withUnsafeBytes { bytes in
            let i = lowerBound(key, bytes)
            guard i < lines.count, compare(Int(lines[i]), key, bytes, prefix: false) == 0 else { return nil }
            return info(at: Int(lines[i]) + key.count, bytes)
        }
    }

    /// The word as typed, or without a capital that may only be there because a sentence starts.
    public func entry(ignoringCapital word: String) -> Entry? {
        let exact = entry(word)
        let lower = word.lowercased()
        guard lower != word, let other = entry(lower) else { return exact }
        guard let exact else { return other }
        return Entry(level: max(exact.level, other.level), verified: exact.verified || other.verified, correction: exact.correction ?? other.correction)
    }

    private func info(at tab: Int, _ bytes: UnsafeRawBufferPointer) -> Entry {
        let flag = tab + 2 < bytes.count ? bytes[tab + 2] : 10
        var correction: String?
        if flag == 62 {
            var end = tab + 3
            while end < bytes.count, bytes[end] != 10 { end += 1 }
            correction = String(decoding: bytes[(tab + 3)..<end], as: UTF8.self)
        }
        return Entry(level: Int(bytes[tab + 1]) - 33, verified: flag == 10, correction: correction)
    }

    /// Compares the word starting at `start` with `key`, byte by byte like the file is sorted.
    private func compare(_ start: Int, _ key: [UInt8], _ bytes: UnsafeRawBufferPointer, prefix: Bool) -> Int {
        for (i, k) in key.enumerated() {
            let b = bytes[start + i]
            if b == 9 { return -1 }
            if b != k { return b < k ? -1 : 1 }
        }
        return prefix || bytes[start + key.count] == 9 ? 0 : 1
    }

    /// First line that does not sort before `key`.
    private func lowerBound(_ key: [UInt8], _ bytes: UnsafeRawBufferPointer) -> Int {
        var low = 0, high = lines.count
        while low < high {
            let mid = (low + high) / 2
            if compare(Int(lines[mid]), key, bytes, prefix: false) < 0 { low = mid + 1 } else { high = mid }
        }
        return low
    }

    // MARK: - Completions

    /// The most common words that start with `prefix`, most common first.
    public func completions(of prefix: String, limit: Int = 3) -> [(word: String, entry: Entry)] {
        let key = Array(prefix.utf8)
        guard !key.isEmpty else { return [] }
        return data.withUnsafeBytes { bytes in
            var best: [(start: Int, end: Int, entry: Entry)] = []
            var i = lowerBound(key, bytes)
            while i < lines.count, compare(Int(lines[i]), key, bytes, prefix: true) == 0 {
                let start = Int(lines[i])
                var tab = start + key.count
                while bytes[tab] != 9 { tab += 1 }
                let entry = info(at: tab, bytes)
                if tab > start + key.count, entry.level >= WordList.commonLevel, best.count < limit || entry.level > best[best.count - 1].entry.level {
                    let at = best.firstIndex { $0.entry.level < entry.level } ?? best.count
                    best.insert((start, tab, entry), at: at)
                    if best.count > limit { best.removeLast() }
                }
                i += 1
            }
            return best.map { (String(decoding: bytes[$0.start..<$0.end], as: UTF8.self), $0.entry) }
        }
    }

    // MARK: - Near matches

    /// Common words within `maxCost` of what was typed, in no particular order.
    public func matches(for typed: String, model: TypoCosts, maxCost: Double) -> [Match] {
        let a = TypoCosts.units(typed)
        guard !a.isEmpty, a.count <= 32 else { return [] }
        let length = typed.utf8.count
        let mask = typed.lowercased().utf8.reduce(UInt32(0)) { $0 | WordList.bit($1) }
        var scratch = TypoCosts.Scratch()
        var units: [UInt16] = []
        units.reserveCapacity(40)
        var result: [Match] = []
        data.withUnsafeBytes { bytes in
            for (n, start32) in common.enumerated() {
                // Two edits change at most four letters of the set.
                let letters = commonLetters[n]
                // More than three letters that only one of the two has: not a typo of this word.
                let missing = (letters & ~mask).nonzeroBitCount, added = (mask & ~letters).nonzeroBitCount
                guard missing <= 2, added <= 2, missing + added <= 3 else { continue }
                let start = Int(start32)
                // Decodes and lowercases in one go; only accented letters need the slow road.
                units.removeAll(keepingCapacity: true)
                var tab = start, plain = true
                while bytes[tab] != 9, tab - start <= length + 4 {
                    let b = bytes[tab]
                    if b >= 128 { plain = false }
                    units.append(b >= 65 && b <= 90 ? UInt16(b) + 32 : UInt16(b))
                    tab += 1
                }
                guard bytes[tab] == 9, tab - start >= length - 3 else { continue }
                if !plain { units = TypoCosts.units(String(decoding: bytes[start..<tab], as: UTF8.self)) }
                guard abs(units.count - a.count) <= 2 else { continue }
                let cost = model.distance(a, units, limit: maxCost, scratch: &scratch)
                if cost <= maxCost {
                    result.append(Match(word: String(decoding: bytes[start..<tab], as: UTF8.self), cost: cost, entry: info(at: tab, bytes)))
                }
            }
        }
        return result
    }
}
