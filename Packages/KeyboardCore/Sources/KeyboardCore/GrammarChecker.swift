import Foundation

/// A grammar correction for the end of the text: replace `original`
/// (which the text ends with) by `replacement`.
public struct GrammarFix: Equatable, Sendable {
    public let original: String
    public let replacement: String
    public let message: String
    /// Safe enough to apply without asking.
    public let autoApply: Bool
    /// May still turn out to be right: show it, but never rewrite it unasked.
    public let onlySuggest: Bool

    public init(original: String, replacement: String, message: String, autoApply: Bool = false, onlySuggest: Bool = false) {
        self.original = original
        self.replacement = replacement
        self.message = message
        self.autoApply = autoApply
        self.onlySuggest = onlySuggest
    }
}

/// Rule-based, on-device grammar checking. Runs every time a word is finished
/// and only looks at the last few words, so it is cheap and never sends text anywhere.
public struct GrammarChecker: Sendable {
    public init() {}

    struct Token {
        let raw: String     // as typed, including trailing punctuation
        let word: String    // lowercased, punctuation stripped
        var endsClause: Bool { raw.last.map { ",;:.!?".contains($0) } ?? false }
    }

    /// `text` is everything before the separator the user just typed.
    public func check(_ text: String, language: KeyboardLanguage) -> GrammarFix? {
        let tokens = tail(of: text, count: 6)
        guard let last = tokens.last, !last.word.isEmpty, !last.endsClause else { return nil }

        let rules: [([Token]) -> GrammarFix?]
        switch language {
        case .dutch: rules = [dutchDT, dutchParticiple, dutchComparative, dutchHun]
        case .english: rules = [englishArticle, englishCouldOf, englishThen, englishYourWelcome]
        case .german: rules = [germanSeid, germanComparative]
        case .french: rules = [frenchElision]
        }
        for rule in rules {
            if let fix = rule(tokens), text.hasSuffix(fix.original) {
                return fix
            }
        }
        if let fix = repeatedWord(tokens, language: language), text.hasSuffix(fix.original) {
            return fix
        }
        return nil
    }

    // MARK: - Tokenising

    private func tail(of text: String, count: Int) -> [Token] {
        let parts = text.split(whereSeparator: { $0 == " " || $0 == "\n" || $0 == "\u{00A0}" }).suffix(count)
        return parts.map { part in
            let raw = String(part)
            let word = raw.lowercased().trimmingCharacters(in: CharacterSet.punctuationCharacters.subtracting(CharacterSet(charactersIn: "'’")))
            return Token(raw: raw, word: word)
        }
    }

    /// Replaces the last `n` tokens' text, preserving a leading capital.
    private func fix(_ tokens: [Token], last n: Int, with words: [String], _ message: String, onlySuggest: Bool = false) -> GrammarFix? {
        guard tokens.count >= n else { return nil }
        let originals = tokens.suffix(n).map(\.raw)
        let original = originals.joined(separator: " ")
        var replacement = words.joined(separator: " ")
        if original.first?.isUppercase == true { replacement = Casing.capitalizedFirst(replacement) }
        guard replacement != original else { return nil }
        return GrammarFix(original: original, replacement: replacement, message: message, onlySuggest: onlySuggest)
    }

    private func pair(_ tokens: [Token]) -> (Token, Token)? {
        guard tokens.count >= 2 else { return nil }
        let a = tokens[tokens.count - 2], b = tokens[tokens.count - 1]
        return a.endsClause ? nil : (a, b)
    }

    private func startsSentence(_ tokens: [Token], at index: Int) -> Bool {
        index == 0 || tokens[index - 1].raw.last.map { ".!?".contains($0) } == true
    }

    // MARK: - Dutch

    static let dutchDStems: Set<String> = [
        "word", "vind", "houd", "antwoord", "beantwoord", "rijd", "bied", "verbied", "aanbied", "raad",
        "meld", "zend", "verzend", "wend", "bind", "verbind", "leid", "verleid", "bereid", "lijd",
        "glijd", "mijd", "vermijd", "snijd", "strijd", "land", "brand", "red", "laad", "kleed",
        "verbreed", "duld", "scheid", "beleid", "ontbind", "overschrijd", "bevind", "onderhoud"
    ]
    /// Of those, the ones that are only ever a verb. The others are also nouns, adjectives or
    /// participles: "je antwoord", "het land is", "ben je bereid", "heb je beantwoord".
    static let dutchVerbOnlyStems = dutchDStems.subtracting([
        "antwoord", "beantwoord", "raad", "bereid", "strijd", "land", "brand", "kleed", "beleid", "onderhoud",
        "verleid", "verbreed"
    ])
    /// Always the subject, so "jij word" is wrong on its own.
    static let dutchSureSubjects: Set<String> = ["jij", "je", "u", "men"]
    /// Could be a fronted object: "Dat vind ik leuk" is correct, so wait for the next word.
    static let dutchMaybeSubjects: Set<String> = ["hij", "zij", "ze", "het", "dat", "die", "wie", "er", "dit"]
    static let dutchInvertedSubjects: Set<String> = ["ik", "jij", "je", "we", "wij", "u", "jullie", "ze", "zij", "hij"]

    static let dutchClauseOpeners: Set<String> = ["dat", "als", "omdat", "of", "en", "maar", "want", "wat", "die", "toen", "terwijl", "zodat", "hoe", "waar", "wanneer"]
    static let dutchPrepositions: Set<String> = ["voor", "bij", "met", "van", "aan", "op", "over", "naar", "tegen", "door", "zonder", "achter", "in", "om", "tussen"]

    /// Whether the word at `index` is an object, so the verb after it belongs to "ik":
    /// "als ik je vind", "wat ik ze bied", "van je houd ik".
    private func belongsToIk(_ tokens: [Token], at index: Int) -> Bool {
        guard index > 0 else { return false }
        if GrammarChecker.dutchPrepositions.contains(tokens[index - 1].word) { return true }
        for token in tokens[..<index].reversed() {
            if token.endsClause || GrammarChecker.dutchClauseOpeners.contains(token.word) { return false }
            if token.word == "ik" { return true }
        }
        return false
    }

    private func dutchDT(_ tokens: [Token]) -> GrammarFix? {
        guard let (a, b) = pair(tokens) else { return nil }
        // "ik wordt" → "ik word"
        if a.word == "ik", b.word.hasSuffix("dt"), GrammarChecker.dutchDStems.contains(String(b.word.dropLast())) {
            return fix(tokens, last: 2, with: [a.raw, String(b.raw.dropLast())], "Na 'ik' geen -t: ik \(b.word.dropLast())")
        }
        // "jij word" → "jij wordt"
        if GrammarChecker.dutchSureSubjects.contains(a.word), GrammarChecker.dutchVerbOnlyStems.contains(b.word),
           !belongsToIk(tokens, at: tokens.count - 2) {
            return fix(tokens, last: 2, with: [a.raw, b.raw + "t"], "Stam + t: \(a.word) \(b.word)t")
        }
        // "hij word ziek" → "hij wordt ziek", but leave "dat vind ik" alone.
        if tokens.count >= 3 {
            let s = tokens[tokens.count - 3]
            if !s.endsClause, GrammarChecker.dutchMaybeSubjects.contains(s.word),
               GrammarChecker.dutchVerbOnlyStems.contains(a.word), !GrammarChecker.dutchInvertedSubjects.contains(b.word),
               !belongsToIk(tokens, at: tokens.count - 3) {
                return fix(tokens, last: 3, with: [s.raw, a.raw + "t", b.raw], "Stam + t: \(s.word) \(a.word)t")
            }
        }
        // "wordt jij" → "word jij" (inversion drops the t)
        if b.word == "jij", a.word.hasSuffix("dt"), GrammarChecker.dutchDStems.contains(String(a.word.dropLast())) {
            return fix(tokens, last: 2, with: [String(a.raw.dropLast()), b.raw], "Bij inversie met 'jij' valt de -t weg")
        }
        return nil
    }

    static let dutchAuxiliaries: Set<String> = ["is", "ben", "bent", "zijn", "was", "waren", "heb", "hebt", "heeft", "hebben", "had", "hadden", "werd", "werden", "wordt"]
    static let dutchParticiples: [String: String] = [
        "gebeurt": "gebeurd", "verandert": "veranderd", "verbetert": "verbeterd", "geleert": "geleerd",
        "gehoort": "gehoord", "verhuist": "verhuisd", "geantwoordt": "geantwoord", "beantwoordt": "beantwoord",
        "overleeft": "overleefd", "verdient": "verdiend", "gevoelt": "gevoeld", "gespeelt": "gespeeld",
        "gebelt": "gebeld", "gewoont": "gewoond", "gedeelt": "gedeeld"
    ]

    private func dutchParticiple(_ tokens: [Token]) -> GrammarFix? {
        guard let (a, b) = pair(tokens), GrammarChecker.dutchAuxiliaries.contains(a.word),
              let right = GrammarChecker.dutchParticiples[b.word], right != b.word else { return nil }
        // "het is verandert" → "het is veranderd"
        return fix(tokens, last: 1, with: [Casing.apply(from: b.raw, to: right)], "Voltooid deelwoord: \(right)")
    }

    static let dutchComparatives: Set<String> = [
        "groter", "kleiner", "beter", "slechter", "meer", "minder", "sneller", "langzamer", "ouder", "jonger",
        "liever", "eerder", "later", "hoger", "lager", "langer", "korter", "slimmer", "mooier", "duurder",
        "goedkoper", "zwaarder", "lichter", "warmer", "kouder", "erger", "anders"
    ]

    private func dutchComparative(_ tokens: [Token]) -> GrammarFix? {
        guard let (a, b) = pair(tokens) else { return nil }
        // "beter als mij": certain. "beter als" alone is not: "het is beter als je komt" is fine.
        if tokens.count >= 3, a.word == "als", ["mij", "jou", "hem"].contains(b.word),
           GrammarChecker.dutchComparatives.contains(tokens[tokens.count - 3].word) {
            return fix(tokens, last: 2, with: ["dan", b.raw], "Na een vergrotende trap: 'dan'")
        }
        // About people and things, "groter als" is nearly always a comparison.
        guard b.word == "als", ["groter", "kleiner", "ouder", "jonger", "slimmer"].contains(a.word) else { return nil }
        return fix(tokens, last: 1, with: ["dan"], "Na een vergrotende trap: 'dan'", onlySuggest: true)
    }

    static let dutchPluralVerbs: Set<String> = [
        "hebben", "zijn", "gaan", "willen", "doen", "zeggen", "komen", "kunnen", "moeten", "mogen",
        "zullen", "weten", "vinden", "denken", "worden", "waren", "hadden", "wilden", "konden", "zeiden"
    ]

    private func dutchHun(_ tokens: [Token]) -> GrammarFix? {
        guard let (a, b) = pair(tokens), a.word == "hun", GrammarChecker.dutchPluralVerbs.contains(b.word),
              startsSentence(tokens, at: tokens.count - 2) else { return nil }
        return fix(tokens, last: 2, with: ["zij", b.raw], "'Hun' is geen onderwerp: zij \(b.word)")
    }

    // MARK: - English

    private func startsWithVowelSound(_ word: String) -> Bool {
        let consonantSounding = ["uni", "use", "usu", "uti", "ure", "eu", "one", "once", "ewe", "uk", "ubiq"]
        let vowelSounding = ["hour", "honest", "honor", "honour", "heir", "unident", "unim", "unin", "uniss"]
        if vowelSounding.contains(where: word.hasPrefix) { return true }
        if consonantSounding.contains(where: word.hasPrefix) { return false }
        return word.first.map { "aeiou".contains($0) } ?? false
    }

    private func englishArticle(_ tokens: [Token]) -> GrammarFix? {
        guard let (a, b) = pair(tokens), a.word == "a" || a.word == "an",
              b.word.count > 1, b.word.allSatisfy(\.isLetter),
              // Spelled out letter by letter: "an SMS", but "a NATO base".
              b.raw != b.raw.uppercased(),
              // "Plan a is better": the letter, not the article.
              !["is", "and", "or", "in", "as", "are", "of", "on", "at", "if", "it"].contains(b.word) else { return nil }
        let wantsAn = startsWithVowelSound(b.word)
        if wantsAn && a.word == "a" {
            return fix(tokens, last: 2, with: ["an", b.raw], "Use 'an' before a vowel sound")
        }
        if !wantsAn && a.word == "an" {
            return fix(tokens, last: 2, with: ["a", b.raw], "Use 'a' before a consonant sound")
        }
        return nil
    }

    private func englishCouldOf(_ tokens: [Token]) -> GrammarFix? {
        guard let (a, b) = pair(tokens), b.word == "of",
              ["could", "should", "would", "must", "might"].contains(a.word) else { return nil }
        return fix(tokens, last: 2, with: [a.raw, "have"], "'\(a.word) have', not '\(a.word) of'")
    }

    static let englishComparatives: Set<String> = [
        "better", "worse", "more", "less", "rather", "bigger", "smaller", "faster", "slower", "larger",
        "older", "younger", "higher", "lower", "greater", "easier", "harder", "longer", "shorter", "cheaper"
    ]

    private func englishThen(_ tokens: [Token]) -> GrammarFix? {
        guard let (a, b) = pair(tokens), b.word == "then", GrammarChecker.englishComparatives.contains(a.word) else { return nil }
        return fix(tokens, last: 1, with: ["than"], "Comparisons use 'than'", onlySuggest: true)
    }

    private func englishYourWelcome(_ tokens: [Token]) -> GrammarFix? {
        guard let (a, b) = pair(tokens), a.word == "your", b.word == "welcome" else { return nil }
        return fix(tokens, last: 2, with: ["you're", b.raw], "you're = you are")
    }

    // MARK: - German

    private func germanSeid(_ tokens: [Token]) -> GrammarFix? {
        guard let (a, b) = pair(tokens), a.word == "ihr", b.word == "seit" else { return nil }
        return fix(tokens, last: 1, with: ["seid"], "'ihr seid' (Verb), 'seit' ist zeitlich")
    }

    static let germanComparatives: Set<String> = [
        "größer", "kleiner", "besser", "schlechter", "mehr", "weniger", "schneller", "älter", "jünger",
        "höher", "länger", "kürzer", "schöner", "lieber", "teurer", "billiger", "früher", "später"
    ]

    private func germanComparative(_ tokens: [Token]) -> GrammarFix? {
        guard let (a, b) = pair(tokens), b.word == "wie", GrammarChecker.germanComparatives.contains(a.word) else { return nil }
        return fix(tokens, last: 1, with: ["als"], "Nach dem Komparativ: 'als'", onlySuggest: true)
    }

    // MARK: - French

    private func frenchElision(_ tokens: [Token]) -> GrammarFix? {
        guard let (a, b) = pair(tokens) else { return nil }
        let elisions: [String: String] = ["si": "s'", "que": "qu'", "je": "j'", "ne": "n'", "le": "l'", "la": "l'", "de": "d'", "me": "m'", "te": "t'", "se": "s'"]
        guard let short = elisions[a.word], let first = b.word.first else { return nil }
        let mutedH: Set<String> = ["homme", "hommes", "heure", "heures", "hôtel", "histoire", "habite", "hiver", "habitude"]
        let noElision: Set<String> = ["onze", "onzième", "oui"]
        guard "aeiouéèêàâîôû".contains(first) || mutedH.contains(b.word), !noElision.contains(b.word) else { return nil }
        // "si" only elides before il/ils.
        if a.word == "si" && !(b.word == "il" || b.word == "ils") { return nil }
        return fix(tokens, last: 2, with: [short + b.raw], "Élision : \(short)\(b.word)")
    }

    // MARK: - All languages

    static let allowedRepeats: [KeyboardLanguage: Set<String>] = [
        // Often right: "als je je …", "als u u aanmeldt", "dat zijn zijn ouders", "als het het doet".
        .dutch: ["dat", "die", "heel", "hele", "erg", "veel", "zo", "ha", "nee", "ja", "bla",
                 "je", "ze", "het", "jullie", "zijn", "haar", "was", "wat"],
        .english: ["had", "that", "very", "so", "ha", "no", "yes", "is", "do", "bye", "really"],
        .german: ["die", "das", "der", "sie", "ihr", "sehr", "so", "ha", "nein", "ja"],
        .french: ["nous", "vous", "très", "si", "ha", "non", "oui"]
    ]

    private func repeatedWord(_ tokens: [Token], language: KeyboardLanguage) -> GrammarFix? {
        guard let (a, b) = pair(tokens), a.word == b.word, a.word.count > 1,
              !(GrammarChecker.allowedRepeats[language]?.contains(a.word) ?? false) else { return nil }
        let message: String
        switch language {
        case .dutch: message = "Dubbel woord"
        case .english: message = "Repeated word"
        case .german: message = "Doppeltes Wort"
        case .french: message = "Mot répété"
        }
        return fix(tokens, last: 2, with: [a.raw], message)
    }
}
