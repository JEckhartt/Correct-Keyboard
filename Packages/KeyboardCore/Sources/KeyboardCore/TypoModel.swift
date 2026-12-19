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

public enum TypoModel {
    /// Weighted Damerau-Levenshtein distance between what was typed and a candidate.
    public static func distance(_ typed: String, _ candidate: String, proximity: KeyProximity) -> Double {
        let a = Array(typed.lowercased()), b = Array(candidate.lowercased())
        if a.isEmpty { return Double(b.count) }
        if b.isEmpty { return Double(a.count) }

        func deletionCost(_ i: Int) -> Double {
            // An accidental double tap ("helllo") is cheap to undo.
            if i > 0 && a[i] == a[i - 1] { return 0.5 }
            return 1
        }
        func insertionCost(_ j: Int) -> Double {
            // Missing apostrophes ("dont") and hyphens are the most common omissions.
            if b[j] == "'" || b[j] == "’" || b[j] == "-" { return 0.15 }
            return 1
        }

        var d = Array(repeating: Array(repeating: 0.0, count: b.count + 1), count: a.count + 1)
        for i in 1...a.count { d[i][0] = d[i - 1][0] + deletionCost(i - 1) }
        for j in 1...b.count { d[0][j] = d[0][j - 1] + insertionCost(j - 1) }

        for i in 1...a.count {
            for j in 1...b.count {
                var best = min(
                    d[i - 1][j] + deletionCost(i - 1),
                    d[i][j - 1] + insertionCost(j - 1),
                    d[i - 1][j - 1] + proximity.substitutionCost(a[i - 1], b[j - 1])
                )
                if i > 1, j > 1, a[i - 1] == b[j - 2], a[i - 2] == b[j - 1] {
                    best = min(best, d[i - 2][j - 2] + 0.6)
                }
                d[i][j] = best
            }
        }
        return d[a.count][b.count]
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
