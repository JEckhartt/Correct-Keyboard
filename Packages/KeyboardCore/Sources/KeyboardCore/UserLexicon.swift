import Foundation
import Dispatch

/// What the keyboard learns from the user: words they use, words they insist on
/// (by undoing a correction) and which word tends to follow which.
/// Everything stays on the device.
public final class UserLexicon {
    struct Snapshot: Codable {
        var counts: [String: Int] = [:]
        var learned: Set<String> = []
        var bigrams: [String: [String: Int]] = [:]
        /// How the user writes a word when it isn't all lower case: "Amsterdam", "I", "SMS".
        var spellings: [String: String] = [:]

        init() {}

        /// Files from before `spellings` existed must keep loading.
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            counts = try c.decodeIfPresent([String: Int].self, forKey: .counts) ?? [:]
            learned = try c.decodeIfPresent(Set<String>.self, forKey: .learned) ?? []
            bigrams = try c.decodeIfPresent([String: [String: Int]].self, forKey: .bigrams) ?? [:]
            spellings = try c.decodeIfPresent([String: String].self, forKey: .spellings) ?? [:]
        }
    }

    private var data = Snapshot()
    private let storageURL: URL?
    private var dirty = false

    public static let maxWords = 8000
    public static let maxFollowersPerWord = 12
    /// An unknown word typed this often without being corrected counts as known.
    public static let implicitLearnThreshold = 3

    public init(storageURL: URL? = nil) {
        self.storageURL = storageURL
        if let url = storageURL,
           let raw = try? Data(contentsOf: url),
           let snapshot = try? JSONDecoder().decode(Snapshot.self, from: raw) {
            data = snapshot
        }
    }

    private static func key(_ word: String) -> String { word.lowercased() }

    /// Records a finished word, and the word it followed.
    public func record(word: String, previous: String?) {
        let w = UserLexicon.key(word)
        guard w.count > 1 || w.first?.isLetter == true, !w.contains(where: \.isNumber) else { return }
        data.counts[w, default: 0] += 1
        noteSpelling(of: word, key: w, startsClause: previous == nil)
        if let previous {
            let p = UserLexicon.key(previous)
            var followers = data.bigrams[p, default: [:]]
            followers[w, default: 0] += 1
            if followers.count > UserLexicon.maxFollowersPerWord,
               let weakest = followers.min(by: { $0.value < $1.value })?.key {
                followers.removeValue(forKey: weakest)
            }
            data.bigrams[p] = followers
        }
        pruneIfNeeded()
        dirty = true
    }

    /// The latest spelling wins, except where a capital says nothing about the word itself:
    /// at the start of a sentence, or when shouting.
    private func noteSpelling(of word: String, key: String, startsClause: Bool) {
        if word == key {
            data.spellings.removeValue(forKey: key)
        } else if !(startsClause && String(word.dropFirst()) == String(key.dropFirst())),
                  !(word.count > 4 && word == word.uppercased()) {
            data.spellings[key] = word
        }
    }

    private func spelled(_ key: String) -> String { data.spellings[key] ?? key }

    /// The words the user explicitly kept, for showing them: alphabetical, as they write them.
    public var taughtWords: [String] {
        data.learned.map(spelled).sorted { $0.lowercased() < $1.lowercased() }
    }

    /// The user explicitly kept this word: never autocorrect it again.
    public func learn(_ word: String, startsSentence: Bool = false) {
        let key = UserLexicon.key(word)
        data.learned.insert(key)
        noteSpelling(of: word, key: key, startsClause: startsSentence)
        dirty = true
    }

    /// As if the word was never typed: it can be corrected again and is no longer proposed.
    public func forget(_ word: String) {
        let w = UserLexicon.key(word)
        data.learned.remove(w)
        data.counts.removeValue(forKey: w)
        data.spellings.removeValue(forKey: w)
        data.bigrams.removeValue(forKey: w)
        for (previous, followers) in data.bigrams where followers[w] != nil {
            data.bigrams[previous]?.removeValue(forKey: w)
        }
        dirty = true
    }

    /// Kept on purpose, not just typed often.
    public func isTaught(_ word: String) -> Bool { data.learned.contains(UserLexicon.key(word)) }

    public func isLearned(_ word: String) -> Bool {
        let w = UserLexicon.key(word)
        return data.learned.contains(w) || data.counts[w, default: 0] >= UserLexicon.implicitLearnThreshold
    }

    public func frequency(_ word: String) -> Int {
        data.counts[UserLexicon.key(word), default: 0]
    }

    public func predictions(after previous: String?, limit: Int = 3) -> [String] {
        guard let previous, let followers = data.bigrams[UserLexicon.key(previous)] else { return [] }
        return followers
            .filter { $0.value >= 2 }
            .sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }
            .prefix(limit)
            .map { spelled($0.key) }
    }

    public func completions(prefix: String, limit: Int = 3) -> [String] {
        let p = UserLexicon.key(prefix)
        guard !p.isEmpty else { return [] }
        return data.counts
            .filter { $0.key.count > p.count && $0.key.hasPrefix(p) && ($0.value >= 2 || data.learned.contains($0.key)) }
            .sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }
            .prefix(limit)
            .map { spelled($0.key) }
    }

    public func reset() {
        data = Snapshot()
        dirty = true
        save()
    }

    /// One at a time, so an older copy never lands on top of a newer one.
    private static let saving = DispatchQueue(label: "nl.correct.lexicon", qos: .utility)

    /// Returns once the file is written.
    public func save() {
        saveInBackground()
        UserLexicon.saving.sync {}
    }

    /// Encoding a full vocabulary takes long enough to notice between two key presses.
    public func saveInBackground() {
        guard dirty, let url = storageURL else { return }
        dirty = false
        let snapshot = data
        UserLexicon.saving.async {
            // Losing a learning session is not worth crashing a keyboard over.
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? JSONEncoder().encode(snapshot).write(to: url, options: .atomic)
        }
    }

    private func pruneIfNeeded() {
        guard data.counts.count > UserLexicon.maxWords else { return }
        // Drop the rarest quarter, but never words the user explicitly taught us.
        let victims = data.counts
            .filter { !data.learned.contains($0.key) }
            .sorted { $0.value < $1.value }
            .prefix(UserLexicon.maxWords / 4)
        for (word, _) in victims {
            data.counts.removeValue(forKey: word)
            data.bigrams.removeValue(forKey: word)
            data.spellings.removeValue(forKey: word)
        }
    }
}
