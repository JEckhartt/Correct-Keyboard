import XCTest
@testable import KeyboardCore

/// 4,000 everyday sentences by Tatoeba contributors (https://tatoeba.org, CC BY 2.0 FR), 3,000 of them with
/// a verb whose d/t can go wrong. Whatever the keyboard changes here, it would have changed for the user.
final class DutchCorpusTests: XCTestCase {
    private static let sentences: [String] = {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("dutch-sentences.txt")
        return (try? String(contentsOf: url, encoding: .utf8))?.split(separator: "\n").map(String.init) ?? []
    }()

    func testVerbEndingsLeaveGoodSentencesAlone() {
        XCTAssertEqual(Self.sentences.count, 4000)
        let changed = Self.sentences.map { DutchVerbEndingsTests.typed($0) }.enumerated().filter { $0.element != Self.sentences[$0.offset] }.map(\.element)
        // These writers really did make a mistake.
        XCTAssertEqual(Set(changed), [
            "Doe wat kleren aan, anders word je nog verkouden.",
            "Ik denk niet dat Tom het erg vindt.",
            "Je vindt dat niet leuk om te doen, of wel?",
            "Wat is er met je dochter gebeurd?",
            "Het wordt van me verwacht dit volgende week te doen.",
            "Dat betekent heel wat voor me."
        ])
    }

    func testSpellingLeavesGoodWordsAlone() {
        let engine = Shipped.engine()
        var changed: [String] = [], total = 0
        for sentence in Self.sentences.prefix(800) {
            for (i, part) in sentence.split(separator: " ").enumerated() {
                let word = part.trimmingCharacters(in: CharacterSet(charactersIn: ".,!?;:\"()…“”"))
                total += 1
                if let c = engine.autocorrection(for: word, language: .dutch, startsSentence: i == 0) { changed.append("\(word)→\(c)") }
            }
        }
        XCTAssertLessThan(Double(changed.count) / Double(total), 0.003, changed.joined(separator: " "))
    }
}
