import Foundation

/// Finds out which of the user's languages they are typing, by how common the last few words are in each.
/// Typing Dutch with the keyboard still on English used to turn "moeder" into "molder".
public struct LanguageGuesser {
    let lists: [KeyboardLanguage: WordList]

    public init(lists: [KeyboardLanguage: WordList]) { self.lists = lists }

    /// A difference of this many steps in how common the words are is enough to switch…
    static let enough = 22
    /// …but after the user picked a language by hand it takes a clear majority of words.
    static let enoughAgainstChoice = 60
    private static let window = 8

    /// `current` unless the text clearly says otherwise. `chosen`: the user just picked `current` themselves.
    public func language(of text: String, current: KeyboardLanguage, among languages: [KeyboardLanguage], chosen: Bool = false) -> KeyboardLanguage {
        guard languages.count > 1, let currentList = lists[current] else { return current }
        let words = text.split(whereSeparator: { !TextContext.isWordCharacter($0) }).suffix(LanguageGuesser.window)
            .map { $0.lowercased() }
            .filter { word in word.count > 1 && word.contains(where: \.isLetter) && !word.contains(where: \.isNumber) }
        guard !words.isEmpty else { return current }

        func score(_ list: WordList) -> Int {
            words.reduce(0) { sum, word in
                guard let entry = list.entry(word), entry.correction == nil else { return sum }
                // Very common words say no more than common ones: "is" and "in" exist in several languages.
                return sum + min(30, entry.level)
            }
        }
        let own = score(currentList)
        let best = languages.filter { $0 != current }.compactMap { l in lists[l].map { (l, score($0)) } }.max { $0.1 < $1.1 }
        guard let best, best.1 - own >= (chosen ? LanguageGuesser.enoughAgainstChoice : LanguageGuesser.enough) else { return current }
        return best.0
    }
}
