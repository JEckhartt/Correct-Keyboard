import Foundation

/// Source of dictionary knowledge. On iOS this wraps `UITextChecker`;
/// tests use an in-memory word list.
public protocol SpellProvider: AnyObject {
    func isKnown(_ word: String, language: KeyboardLanguage) -> Bool
    /// Spelling guesses for a misspelled word, best first.
    func guesses(for word: String, language: KeyboardLanguage) -> [String]
    /// Words that start with `prefix`, most likely first.
    func completions(for prefix: String, language: KeyboardLanguage) -> [String]
}

public struct Suggestion: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        /// Exactly what the user typed (shown in quotes when it would otherwise be corrected).
        case literal
        /// What the space bar will turn the word into.
        case autocorrection
        case completion
        case prediction
        case emoji
        case grammar(GrammarFix)
    }

    public let text: String
    public let kind: Kind
    /// The middle, highlighted slot: what pressing space commits.
    public let isPrimary: Bool

    public init(text: String, kind: Kind, isPrimary: Bool = false) {
        self.text = text
        self.kind = kind
        self.isPrimary = isPrimary
    }
}

public struct SuggestionResult: Equatable, Sendable {
    /// Exactly three slots: left, middle (primary), right. Empty slots are nil.
    public var slots: [Suggestion?]
    /// The replacement space would apply, if any.
    public var autocorrection: String?

    public static let empty = SuggestionResult(slots: [nil, nil, nil], autocorrection: nil)
}

public final class SuggestionEngine {
    public let spell: SpellProvider
    public let lexicon: UserLexicon
    private var proximityCache: [LayoutStyle: KeyProximity] = [:]

    public init(spell: SpellProvider, lexicon: UserLexicon) {
        self.spell = spell
        self.lexicon = lexicon
    }

    private func proximity(for language: KeyboardLanguage) -> KeyProximity {
        if let cached = proximityCache[language.layoutStyle] { return cached }
        let p = KeyProximity(style: language.layoutStyle)
        proximityCache[language.layoutStyle] = p
        return p
    }

    public func isKnown(_ word: String, language: KeyboardLanguage) -> Bool {
        lexicon.isLearned(word) || spell.isKnown(word, language: language)
    }

    /// The word that should replace `word` when the user ends it, or nil to keep it.
    public func autocorrection(for word: String, language: KeyboardLanguage) -> String? {
        guard !word.isEmpty else { return nil }
        // Kept once by undoing a correction: hands off, also for the fixed list.
        guard !lexicon.isTaught(word) else { return nil }
        if let fix = QuickFixes.fix(for: word, language: language), fix != word {
            return fix
        }
        guard shouldConsiderCorrecting(word) else { return nil }
        guard !isKnown(word, language: language) else { return nil }

        let ranked = rankedGuesses(for: word, language: language)
        guard let best = ranked.first else { return nil }
        guard best.cost <= TypoModel.maxAutocorrectCost(forLength: word.count) else { return nil }
        // Two equally good options: don't guess, let the user pick from the bar.
        if ranked.count > 1, ranked[1].cost - best.cost < 0.05 { return nil }

        let corrected = casedCandidate(typed: word, candidate: best.word)
        return corrected == word ? nil : corrected
    }

    public func suggestions(for context: TextContext,
                            language: KeyboardLanguage,
                            autocorrect: Bool) -> SuggestionResult {
        let word = context.currentWord
        // "im|possible": half a word says nothing, and replacing it would mangle the rest.
        guard !context.isInsideWord else { return .empty }
        guard !word.isEmpty else {
            return predictions(for: context, language: language)
        }

        let correction = autocorrect ? autocorrection(for: word, language: language) : nil
        let known = isKnown(word, language: language)
        let lowerWord = word.lowercased()

        var alternatives = completions(for: word, language: language)
        if !known {
            let guesses = rankedGuesses(for: word, language: language).prefix(3).map {
                casedCandidate(typed: word, candidate: $0.word)
            }
            alternatives = guesses + alternatives
        }
        alternatives = unique(alternatives.filter {
            $0.lowercased() != lowerWord && $0 != correction
        })

        var slots: [Suggestion?] = [nil, nil, nil]
        if let correction {
            slots[0] = Suggestion(text: word, kind: .literal)
            slots[1] = Suggestion(text: correction, kind: .autocorrection, isPrimary: true)
            slots[2] = alternatives.first.map { Suggestion(text: $0, kind: .completion) }
        } else {
            slots[0] = alternatives.first.map { Suggestion(text: $0, kind: .completion) }
            slots[1] = Suggestion(text: word, kind: .literal, isPrimary: true)
            slots[2] = alternatives.dropFirst().first.map { Suggestion(text: $0, kind: .completion) }
        }

        if let emoji = EmojiSuggestions.emoji(for: correction ?? word, language: language) {
            slots[2] = Suggestion(text: emoji, kind: .emoji)
        }
        return SuggestionResult(slots: slots, autocorrection: correction)
    }

    // MARK: - Helpers

    private func predictions(for context: TextContext, language: KeyboardLanguage) -> SuggestionResult {
        var words = lexicon.predictions(after: context.isSentenceStart ? nil : context.previousWord)
        if words.isEmpty && context.isSentenceStart {
            words = StarterWords.words(for: language)
        }
        if context.isSentenceStart {
            words = words.map(Casing.capitalizedFirst)
        }
        var slots: [Suggestion?] = [nil, nil, nil]
        // Most likely word goes in the middle, like every other state of the bar.
        let order = [1, 0, 2]
        for (i, w) in words.prefix(3).enumerated() {
            slots[order[i]] = Suggestion(text: w, kind: .prediction)
        }
        return SuggestionResult(slots: slots, autocorrection: nil)
    }

    private func completions(for word: String, language: KeyboardLanguage) -> [String] {
        let learned = lexicon.completions(prefix: word, limit: 3)
        let dictionary = spell.completions(for: word, language: language).prefix(12)
        // Prefer dictionary words the user actually uses.
        let ranked = dictionary.enumerated().sorted { lhs, rhs in
            let l = Double(lhs.offset) - 2 * log2(1 + Double(lexicon.frequency(lhs.element)))
            let r = Double(rhs.offset) - 2 * log2(1 + Double(lexicon.frequency(rhs.element)))
            return l < r
        }.map(\.element)
        return unique(learned + ranked).map { casedCandidate(typed: word, candidate: $0) }
    }

    private func rankedGuesses(for word: String, language: KeyboardLanguage) -> [TypoModel.Candidate] {
        let guesses = spell.guesses(for: word, language: language).filter { !$0.contains(" ") || $0.count <= word.count + 2 }
        return TypoModel.rank(typed: word,
                              candidates: guesses,
                              proximity: proximity(for: language),
                              frequency: lexicon.frequency)
    }

    /// Keeps capitals the dictionary insists on (names, German nouns) and adds the user's.
    private func casedCandidate(typed: String, candidate: String) -> String {
        Casing.apply(from: typed, to: candidate)
    }

    private func shouldConsiderCorrecting(_ word: String) -> Bool {
        guard word.count >= 2 else { return false }
        if word.contains(where: \.isNumber) { return false }
        let letters = word.filter(\.isLetter)
        // ACRONYMS and camelCase are deliberate.
        if letters.count >= 2 && letters == letters.uppercased() { return false }
        if word.dropFirst().contains(where: \.isUppercase) { return false }
        return true
    }

    private func unique(_ words: [String]) -> [String] {
        var seen = Set<String>()
        return words.filter { seen.insert($0.lowercased()).inserted }
    }
}
