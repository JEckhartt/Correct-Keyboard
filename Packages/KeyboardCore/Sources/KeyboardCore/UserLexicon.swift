import Foundation

/// What the keyboard learns from the user: words they use, words they insist on
/// (by undoing a correction) and which word tends to follow which.
/// Everything stays on the device.
public final class UserLexicon {
    struct Snapshot: Codable {
        var counts: [String: Int] = [:]
        var learned: Set<String> = []
        var bigrams: [String: [String: Int]] = [:]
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

    /// The user explicitly kept this word: never autocorrect it again.
    public func learn(_ word: String) {
        data.learned.insert(UserLexicon.key(word))
        dirty = true
    }

    public func forget(_ word: String) {
        let w = UserLexicon.key(word)
        data.learned.remove(w)
        data.counts.removeValue(forKey: w)
        dirty = true
    }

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
            .map(\.key)
    }

    public func completions(prefix: String, limit: Int = 3) -> [String] {
        let p = UserLexicon.key(prefix)
        guard !p.isEmpty else { return [] }
        return data.counts
            .filter { $0.key.count > p.count && $0.key.hasPrefix(p) && ($0.value >= 2 || data.learned.contains($0.key)) }
            .sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }
            .prefix(limit)
            .map(\.key)
    }

    public func reset() {
        data = Snapshot()
        dirty = true
        save()
    }

    public func save() {
        guard dirty, let url = storageURL else { return }
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(data).write(to: url, options: .atomic)
            dirty = false
        } catch {
            // Losing a learning session is not worth crashing a keyboard over.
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
        }
    }
}
