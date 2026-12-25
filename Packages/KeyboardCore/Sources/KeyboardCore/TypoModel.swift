import Foundation

/// Knows where letters sit on the keyboard, so a typo on a neighbouring key
/// is considered far more likely than one on the other side of the board.
public struct KeyProximity: Sendable {
    private var positions: [Character: (x: Double, y: Double)] = [:]

    public init(style: LayoutStyle) {
        // Horizontal stagger of each letter row, in key widths.
        let offsets: [Double] = style == .azerty ? [0, 0.25, 1.5] : [0, 0.5, 1.5]
        for (row, letters) in LayoutBuilder.letterRows(style).enumerated() {
            for (col, ch) in letters.enumerated() {
                positions[ch] = (Double(col) + offsets[row], Double(row))
            }
        }
    }

    static func fold(_ c: Character) -> Character {
        let folded = String(c).folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
        return folded.first ?? c
    }

    public func substitutionCost(_ a: Character, _ b: Character) -> Double {
        if a == b { return 0 }
        let fa = KeyProximity.fold(a), fb = KeyProximity.fold(b)
        if fa == fb { return 0.1 } // é vs e: nearly free
        guard let pa = positions[fa], let pb = positions[fb] else { return 1 }
        let d = ((pa.x - pb.x) * (pa.x - pb.x) + (pa.y - pb.y) * (pa.y - pb.y)).squareRoot()
        if d <= 1.15 { return 0.45 }  // direct neighbour
        if d <= 2.1 { return 0.8 }
        return 1
    }
}

/// What each kind of slip costs. Built once per layout and language.
public struct TypoCosts: Sendable {
    /// Substitutions between a…z, looked up instead of computed.
    private let letters: [Double]
    /// Per last letter typed, so most comparisons skip them.
    private let sounds: [[(from: [UInt16], to: [UInt16], cost: Double)]]

    /// Spellings that sound the same, so people swap them without a slip of the finger.
    private static func soundAlikes(_ language: KeyboardLanguage?) -> [(String, String, Double)] {
        let shared: [(String, String, Double)] = [("k", "c", 0.5), ("s", "c", 0.6), ("z", "s", 0.5), ("f", "v", 0.6), ("i", "ie", 0.6), ("kw", "qu", 0.4), ("x", "ks", 0.5)]
        switch language {
        case .dutch: return shared + [("d", "t", 0.4), ("dt", "t", 0.3), ("dt", "d", 0.4), ("ei", "ij", 0.4), ("ou", "au", 0.4), ("g", "ch", 0.4), ("sg", "sch", 0.4), ("sj", "ch", 0.6), ("k", "ck", 0.5), ("lik", "lijk", 0.4)]
        case .german: return shared + [("d", "t", 0.5), ("ss", "ß", 0.2), ("ae", "ä", 0.2), ("oe", "ö", 0.2), ("ue", "ü", 0.2)]
        case .french: return shared + [("ph", "f", 0.5), ("ai", "é", 0.7)]
        default: return shared + [("ei", "ie", 0.4), ("ph", "f", 0.5), ("ance", "ence", 0.4), ("ant", "ent", 0.4)]
        }
    }

    public init(proximity: KeyProximity, language: KeyboardLanguage? = nil) {
        let az = (97...122).map { Character(UnicodeScalar($0)) }
        letters = az.flatMap { a in az.map { proximity.substitutionCost(a, $0) } }
        var byLetter = Array(repeating: [(from: [UInt16], to: [UInt16], cost: Double)](), count: 256)
        for (a, b, cost) in TypoCosts.soundAlikes(language) {
            for (x, y) in [(TypoCosts.units(a), TypoCosts.units(b)), (TypoCosts.units(b), TypoCosts.units(a))] {
                byLetter[Int(x[x.count - 1])].append((x, y, cost))
            }
        }
        sounds = byLetter
    }

    public static func units(_ word: String) -> [UInt16] { Array(word.lowercased().utf16) }

    /// Reused between calls, so comparing thousands of words doesn't allocate.
    public struct Scratch {
        fileprivate var d = [Double](repeating: 0, count: 40 * 48)
        public init() {}
    }

    private static func base(_ c: UInt16) -> UInt16 {
        switch c {
        case 0xE0...0xE5: return 97
        case 0xE7: return 99
        case 0xE8...0xEB: return 101
        case 0xEC...0xEF: return 105
        case 0xF1: return 110
        case 0xF2...0xF6: return 111
        case 0xF9...0xFC: return 117
        case 0x2019: return 39
        default: return c
        }
    }

    @inline(__always) private func substitution(_ x: UInt16, _ y: UInt16) -> Double {
        if x == y { return 0 }
        let a = TypoCosts.base(x), b = TypoCosts.base(y)
        if a == b { return 0.1 } // é vs e: nearly free
        guard a >= 97, a <= 122, b >= 97, b <= 122 else { return 1 }
        return letters[Int(a - 97) * 26 + Int(b - 97)]
    }

    /// Weighted Damerau-Levenshtein distance between what was typed (`a`) and a candidate (`b`).
    /// Gives up early once every path costs more than `limit`.
    public func distance(_ a: [UInt16], _ b: [UInt16], limit: Double = .infinity, scratch: inout Scratch) -> Double {
        let n = a.count, m = b.count
        if n == 0 { return Double(m) }
        if m == 0 { return Double(n) }
        let width = m + 1
        if scratch.d.count < (n + 1) * width { scratch.d = Array(repeating: 0, count: (n + 1) * width * 2) }

        // An accidental double tap ("helllo") is cheap to undo.
        func deletion(_ i: Int) -> Double { i > 0 && a[i] == a[i - 1] ? 0.5 : 1 }
        // Missing apostrophes, hyphens and double letters ("gezelig") are the most common omissions.
        func insertion(_ j: Int) -> Double {
            if b[j] == 39 || b[j] == 0x2019 || b[j] == 45 { return 0.15 }
            return j > 0 && b[j] == b[j - 1] ? 0.5 : 1
        }

        return scratch.d.withUnsafeMutableBufferPointer { d -> Double in
            d[0] = 0
            for j in 1...m { d[j] = d[j - 1] + insertion(j - 1) }
            var previousRow = 0.0
            for i in 1...n {
                let alike = a[i - 1] < 256 ? sounds[Int(a[i - 1])] : []
                d[i * width] = d[(i - 1) * width] + deletion(i - 1)
                var row = d[i * width]
                for j in 1...m {
                    var best = min(d[(i - 1) * width + j] + deletion(i - 1),
                                   d[i * width + j - 1] + insertion(j - 1),
                                   d[(i - 1) * width + j - 1] + substitution(a[i - 1], b[j - 1]))
                    if i > 1, j > 1, a[i - 1] == b[j - 2], a[i - 2] == b[j - 1], a[i - 1] != a[i - 2] {
                        best = min(best, d[(i - 2) * width + j - 2] + 0.5)
                    }
                    for s in alike where s.from.count <= i && s.to.count <= j && s.to[s.to.count - 1] == b[j - 1] {
                        let x = s.from.count, y = s.to.count
                        guard (0..<x).allSatisfy({ a[i - x + $0] == s.from[$0] }), (0..<y).allSatisfy({ b[j - y + $0] == s.to[$0] }) else { continue }
                        best = min(best, d[(i - x) * width + j - y] + s.cost)
                    }
                    d[i * width + j] = best
                    row = min(row, best)
                }
                // Swaps look back two rows, so one expensive row isn't the end yet.
                if row > limit, previousRow > limit { return row }
                previousRow = row
            }
            return d[n * width + m]
        }
    }
}

public enum TypoModel {
    /// Weighted Damerau-Levenshtein distance between what was typed and a candidate.
    public static func distance(_ typed: String, _ candidate: String, proximity: KeyProximity) -> Double {
        var scratch = TypoCosts.Scratch()
        return TypoCosts(proximity: proximity).distance(TypoCosts.units(typed), TypoCosts.units(candidate), scratch: &scratch)
    }

    public struct Candidate: Equatable, Sendable {
        public let word: String
        public let cost: Double
    }

    /// Ranks candidates (in the order the spell checker returned them) by typo cost,
    /// nudged by how often the user has typed each word.
    public static func rank(typed: String,
                            candidates: [String],
                            proximity: KeyProximity,
                            frequency: (String) -> Int) -> [Candidate] {
        var seen = Set<String>()
        var result: [Candidate] = []
        for (index, word) in candidates.enumerated() where seen.insert(word.lowercased()).inserted {
            let freq = Double(frequency(word))
            let boost = min(0.3, 0.1 * log2(1 + freq))
            let cost = distance(typed, word, proximity: proximity) + 0.04 * Double(index) - boost
            result.append(Candidate(word: word, cost: cost))
        }
        return result.sorted { $0.cost < $1.cost }
    }

    /// Highest cost we accept for an automatic replacement: short words get less room.
    public static func maxAutocorrectCost(forLength length: Int) -> Double {
        switch length {
        case ..<3: return 0.5
        case 3: return 0.75
        case 4...5: return 1.1
        case 6...8: return 1.6
        default: return 2.2
        }
    }
}
