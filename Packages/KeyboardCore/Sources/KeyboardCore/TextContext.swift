import Foundation

/// The text around the cursor, split into what the engine cares about.
public struct TextContext: Equatable, Sendable {
    /// Everything before the word that is being typed.
    public let textBeforeWord: String
    /// The partial word directly before the cursor ("" when the cursor follows a space).
    public let currentWord: String
    /// The word before the current one, if it is in the same sentence.
    public let previousWord: String?
    /// True when the current word (or the next word, if `currentWord` is empty) starts a sentence.
    public let isSentenceStart: Bool
    /// True when the word goes on after the cursor: "im|possible".
    public let isInsideWord: Bool

    public init(textBeforeCursor: String?, textAfterCursor: String? = nil) {
        let text = textBeforeCursor ?? ""
        var start = text.endIndex
        while start > text.startIndex {
            let prev = text.index(before: start)
            guard TextContext.isWordCharacter(text[prev]) else { break }
            start = prev
        }
        // Leading hyphens and quotes are not part of the word, except Dutch 's / 't.
        var word = String(text[start...])
        while let first = word.first, first == "-" || first == "'" || first == "’" {
            let lower = word.lowercased()
            if ["'s", "’s", "'t", "’t"].contains(lower) { break }
            word.removeFirst()
            start = text.index(after: start)
        }

        self.currentWord = word
        self.textBeforeWord = String(text[..<start])
        self.previousWord = TextContext.lastWord(in: textBeforeWord)
        self.isSentenceStart = TextContext.endsSentence(textBeforeWord)
        self.isInsideWord = !word.isEmpty && TextContext.continuesWord(textAfterCursor ?? "")
    }

    public static func isWordCharacter(_ c: Character) -> Bool {
        c.isLetter || c.isNumber || c == "'" || c == "’" || c == "-"
    }

    /// A letter or digit, or an apostrophe or hyphen with a letter behind it (a lone ' is a closing quote).
    static func continuesWord(_ text: String) -> Bool {
        guard let first = text.first, isWordCharacter(first) else { return false }
        return first.isLetter || first.isNumber || text.dropFirst().first?.isLetter == true
    }

    static let sentenceTerminators: Set<Character> = [".", "!", "?", "…", "¡", "¿"]
    static let horizontalSpace: Set<Character> = [" ", "\t", "\u{00A0}", "\u{202F}"]

    /// True when a new sentence begins after `text`.
    public static func endsSentence(_ text: String) -> Bool {
        var trimmed = Substring(text)
        while let last = trimmed.last, horizontalSpace.contains(last) { trimmed = trimmed.dropLast() }
        guard let last = trimmed.last else { return true }
        if last == "\n" { return true }
        // "3.5" or "example.com" must not trigger: require whitespace after the terminator.
        let hadSpace = trimmed.count < text.count
        return hadSpace && sentenceTerminators.contains(last)
    }

    /// The last word of `text`, or nil when the text ends a sentence or clause.
    static func lastWord(in text: String) -> String? {
        var trimmed = Substring(text)
        while let last = trimmed.last, horizontalSpace.contains(last) { trimmed = trimmed.dropLast() }
        guard let last = trimmed.last, isWordCharacter(last) else { return nil }
        var start = trimmed.endIndex
        while start > trimmed.startIndex {
            let prev = trimmed.index(before: start)
            guard isWordCharacter(trimmed[prev]) else { break }
            start = prev
        }
        let word = String(trimmed[start...]).trimmingCharacters(in: CharacterSet(charactersIn: "-'’"))
        return word.isEmpty ? nil : word
    }
}

public enum Casing {
    /// Carries the capitalisation the user typed over to a suggested word.
    public static func apply(from typed: String, to candidate: String) -> String {
        guard !typed.isEmpty, !candidate.isEmpty else { return candidate }
        let letters = typed.filter(\.isLetter)
        if letters.count > 1, letters == letters.uppercased(), letters != letters.lowercased() {
            return candidate.uppercased()
        }
        if let first = typed.first, first.isUppercase {
            return capitalizedFirst(candidate)
        }
        return candidate
    }

    public static func capitalizedFirst(_ s: String) -> String {
        guard let first = s.first else { return s }
        return first.uppercased() + s.dropFirst()
    }
}
