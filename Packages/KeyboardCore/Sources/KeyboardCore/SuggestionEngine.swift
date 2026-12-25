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
    /// How common words are. Loaded in the background, so it may still be empty for a moment.
    public var lists: [KeyboardLanguage: WordList] = [:]
    /// Every language the user types in. A word that exists in one of the others is probably meant.
    public var languages: [KeyboardLanguage] = []
    private var proximityCache: [LayoutStyle: KeyProximity] = [:]
    private var costsCache: [KeyboardLanguage: TypoCosts] = [:]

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

    private func costs(for language: KeyboardLanguage) -> TypoCosts {
        if let cached = costsCache[language] { return cached }
        let costs = TypoCosts(proximity: proximity(for: language), language: language)
        costsCache[language] = costs
        return costs
    }

    public func isKnown(_ word: String, language: KeyboardLanguage) -> Bool {
        lexicon.isLearned(word) || isVouchedFor(word, language: language)
    }

    /// Our own dictionary decides where we have one: iOS accepts any two words glued together,
    /// so "weekent" (week + ent) and "burgermeester" pass there.
    private func isVouchedFor(_ word: String, language: KeyboardLanguage) -> Bool {
        if let list = lists[language], list.isDictionary, list.entry(ignoringCapital: word)?.verified == true { return true }
        return spell.isKnown(word, language: language)
    }

    /// The word that should replace `word` when the user ends it, or nil to keep it.
    /// `startsSentence`: whether a capital may just be the start of a sentence instead of a name.
    public func autocorrection(for word: String, language: KeyboardLanguage, startsSentence: Bool = true) -> String? {
        guard !word.isEmpty else { return nil }
        // Kept once by undoing a correction: hands off, also for the fixed list.
        guard !lexicon.isTaught(word) else { return nil }
        if let fix = QuickFixes.fix(for: word, language: language), fix != word {
            return fix
        }
        guard shouldConsiderCorrecting(word) else { return nil }
        if let list = lists[language] {
            guard !lexicon.isLearned(word) else { return nil }
            return correction(of: word, language: language, list: list, startsSentence: startsSentence)
        }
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

        let correction = autocorrect ? autocorrection(for: word, language: language, startsSentence: context.isSentenceStart) : nil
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

    // MARK: - Weighing typos against how common words are

    struct Weighed {
        let word: String
        let cost: Double
        let level: Int
        /// Lower is better: a slip has to be likely, but a common word is meant more often than a rare one.
        var total: Double { cost - SuggestionEngine.commonness * Double(level) }
    }

    /// Ten times as common makes up for a quarter of a typo.
    static let commonness = 0.038
    /// How much better a correction must be than leaving slang or a foreign word alone.
    static let benefitOfTheDoubt = 0.35

    /// Words the user may have meant, best first.
    func weighed(_ word: String, language: KeyboardLanguage, list: WordList) -> [Weighed] {
        let limit = TypoModel.maxAutocorrectCost(forLength: word.count) + 0.4
        var result = list.matches(for: word, model: costs(for: language), maxCost: limit).filter { $0.cost > 0 || $0.word.lowercased() != $0.word }.compactMap { match -> Weighed? in
            // Outside our own dictionary the list also holds common typos: let iOS vouch.
            guard match.entry.verified || spell.isKnown(match.word, language: language) else { return nil }
            let own = min(8, 2 * log2(1 + Double(lexicon.frequency(match.word))))
            return Weighed(word: match.word, cost: match.cost, level: match.entry.level + Int(own))
        }
        result.sort { $0.total < $1.total }
        return result
    }

    private func correction(of word: String, language: KeyboardLanguage, list: WordList, startsSentence: Bool) -> String? {
        let entry = list.entry(ignoringCapital: word)
        guard entry?.verified != true else { return nil }
        if let right = entry?.correction { return casedCandidate(typed: word, candidate: right) }
        // "Tom's", "da's": an apostrophe is typed on purpose.
        if list.isDictionary, word.contains(where: { $0 == "'" || $0 == "’" }) { return nil }
        let iosKnows = spell.isKnown(word, language: language)
        guard list.isDictionary || !iosKnows else { return nil }

        // Reasons to think it was meant after all.
        var meant: Int?
        if let entry { meant = entry.level }
        if iosKnows { meant = max(meant ?? 0, 6) }
        for other in languages where other != language {
            guard let list = lists[other], let foreign = list.entry(ignoringCapital: word), foreign.correction == nil,
                  list.isDictionary || spell.isKnown(word, language: other) else { continue }
            meant = max(meant ?? 0, foreign.level - 4)
        }

        let isName = !startsSentence && language != .german && word.first?.isUppercase == true
        let ranked = weighed(word, language: language, list: list)
            .filter { !isName || $0.word.first?.isUppercase == true }
        guard let best = ranked.first else { return nil }
        // Two equally good options: don't guess, let the user pick from the bar. Except for d/t/dt:
        // there the rest of the sentence decides.
        let ending = CharacterSet(charactersIn: "dt")
        let rival = ranked.dropFirst().first {
            $0.word.lowercased().trimmingCharacters(in: ending) != best.word.lowercased().trimmingCharacters(in: ending)
        }
        let lead = rival.map { $0.total - best.total } ?? 1
        guard lead >= 0.08 else { return nil }

        var limit = TypoModel.maxAutocorrectCost(forLength: word.count)
        // "nit", "wrm": one letter short of a very common word, with nothing else close.
        if word.count == 3, best.level >= 34, lead >= 0.2 { limit = 1 }
        // A capital at the start of a sentence can hide a name: be stricter.
        if startsSentence, word.first?.isUppercase == true { limit *= 0.8 }
        guard best.cost <= limit, best.level >= (word.count >= 7 ? 10 : 14) else { return nil }
        // Surnames differ by a letter ("Eckhartt", "Eckhardt"): only fix towards names everybody knows.
        if word.first?.isUppercase == true, best.word.first?.isUppercase == true, best.level < 20 { return nil }
        // Never take an accent away: "Eén" is right.
        guard best.cost > 0.11 || SuggestionEngine.accents(best.word) >= SuggestionEngine.accents(word) else { return nil }

        if let meant {
            // "mischien" is common too, but "misschien" is that much more common that it's a mistake.
            // Forgotten accents ("ideeen") and apostrophes ("videos") are always one.
            let gap = best.level - meant
            let onlyCapital = best.word.lowercased() == word.lowercased()
            let onlyApostrophe = best.word.lowercased().replacingOccurrences(of: "'", with: "") == word.lowercased()
            let isMisspelling = (best.cost <= 0.11 || onlyApostrophe) && !onlyCapital || best.cost <= 0.6 && word.count >= 6 && gap >= 7 || best.cost <= 1.05 && word.count >= 8 && gap >= 13
            if !isMisspelling, best.total + SuggestionEngine.benefitOfTheDoubt > -SuggestionEngine.commonness * Double(meant) { return nil }
        }

        let corrected = casedCandidate(typed: word, candidate: best.word)
        return corrected == word ? nil : corrected
    }

    private static func accents(_ word: String) -> Int { word.unicodeScalars.filter { $0.value > 127 && $0.value != 0x2019 }.count }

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
        if let list = lists[language] {
            // iOS returns completions alphabetically; ours start with the most common word.
            var found = list.completions(of: word, limit: 6)
            if word.first?.isUppercase == true { found += list.completions(of: word.lowercased(), limit: 6) }
            let ranked = found
                .filter { $0.entry.verified || ($0.entry.correction == nil && spell.isKnown($0.word, language: language)) }
                .sorted { $0.entry.level + 2 * lexicon.frequency($0.word) > $1.entry.level + 2 * lexicon.frequency($1.word) }
                .map(\.word)
            return unique(learned + ranked).map { casedCandidate(typed: word, candidate: $0) }
        }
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
        if let list = lists[language] {
            return weighed(word, language: language, list: list).prefix(4).map { TypoModel.Candidate(word: $0.word, cost: $0.total) }
        }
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
