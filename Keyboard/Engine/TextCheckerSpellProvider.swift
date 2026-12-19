import UIKit
import KeyboardCore

/// Uses Apple's on-device dictionaries (UITextChecker works inside keyboard
/// extensions, offline, without Full Access).
final class TextCheckerSpellProvider: SpellProvider {
    private let checker = UITextChecker()
    private var available: Set<String> = Set(UITextChecker.availableLanguages)
    private var knownCache: [String: Bool] = [:]

    private func code(for language: KeyboardLanguage) -> String? {
        let code = language.spellCheckerCode
        if available.contains(code) { return code }
        // Fall back to any variant of the language (en_GB, fr_CA, ...).
        let prefix = language.rawValue
        return available.first { $0.hasPrefix(prefix) }
    }

    func isKnown(_ word: String, language: KeyboardLanguage) -> Bool {
        let cacheKey = language.rawValue + ":" + word
        if let cached = knownCache[cacheKey] { return cached }
        guard let code = code(for: language) else { return true } // no dictionary: never "correct"
        let ns = word as NSString
        let range = checker.rangeOfMisspelledWord(in: word, range: NSRange(location: 0, length: ns.length),
                                                  startingAt: 0, wrap: false, language: code)
        let known = range.location == NSNotFound
        if knownCache.count > 2000 { knownCache.removeAll() }
        knownCache[cacheKey] = known
        return known
    }

    func guesses(for word: String, language: KeyboardLanguage) -> [String] {
        guard let code = code(for: language) else { return [] }
        let range = NSRange(location: 0, length: (word as NSString).length)
        return checker.guesses(forWordRange: range, in: word, language: code) ?? []
    }

    func completions(for prefix: String, language: KeyboardLanguage) -> [String] {
        guard let code = code(for: language), prefix.count >= 1 else { return [] }
        let range = NSRange(location: 0, length: (prefix as NSString).length)
        return checker.completions(forPartialWordRange: range, in: prefix, language: code) ?? []
    }

    func learn(_ word: String) {
        UITextChecker.learnWord(word)
        knownCache.removeAll()
    }
}
