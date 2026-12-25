import Foundation
import KeyboardCore

/// The word lists from the bundle, loaded once per process and off the main thread:
/// the keyboard must be on screen before 400,000 words are indexed.
enum WordLists {
    private static let queue = DispatchQueue(label: "nl.correct.words", qos: .userInitiated)
    /// Only touched on `queue`.
    private static var loaded: [KeyboardLanguage: WordList] = [:]

    static func load(_ languages: [KeyboardLanguage], completion: @escaping ([KeyboardLanguage: WordList]) -> Void) {
        queue.async {
            let lists = lists(for: languages)
            DispatchQueue.main.async { completion(lists) }
        }
    }

    /// Waits for the lists; for tests.
    static func loadNow(_ languages: [KeyboardLanguage]) -> [KeyboardLanguage: WordList] {
        queue.sync { lists(for: languages) }
    }

    private static func lists(for languages: [KeyboardLanguage]) -> [KeyboardLanguage: WordList] {
        for language in languages where loaded[language] == nil {
            guard let url = Bundle(for: KeyboardViewController.self).url(forResource: "words-\(language.rawValue)", withExtension: "txt") else { continue }
            loaded[language] = WordList(url: url)
        }
        return loaded.filter { languages.contains($0.key) }
    }
}
