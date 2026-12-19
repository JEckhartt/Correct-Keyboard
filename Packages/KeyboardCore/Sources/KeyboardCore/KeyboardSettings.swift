import Foundation

public enum SuggestionBarMode: String, CaseIterable, Codable, Sendable {
    /// A slim 30 pt strip above the keys.
    case compact
    /// No strip at all: the correction shows on the space bar, grammar tips float over the keys.
    case hidden
}

/// Keyboard settings, stored in the app's or keyboard's OWN UserDefaults (never the
/// App Group's shared defaults, which other apps signed with the same group may use).
/// App and keyboard exchange them through one file of our own: see `SettingsFile`.
public final class KeyboardSettings {
    public enum Key {
        public static let autocorrect = "autocorrect"
        public static let suggestions = "suggestions"
        public static let barMode = "barMode"
        public static let grammar = "grammar"
        public static let grammarAutoApply = "grammarAutoApply"
        public static let autoCapitalize = "autoCapitalize"
        public static let doubleSpacePeriod = "doubleSpacePeriod"
        public static let numberRow = "numberRow"
        public static let haptics = "haptics"
        public static let sounds = "sounds"
        public static let languages = "languages"
        public static let currentLanguage = "currentLanguage"
        public static let resetLexiconToken = "resetLexiconToken"
        /// When any setting last changed, to decide which copy is newer.
        public static let modifiedAt = "modifiedAt"
        /// Heartbeats in the shared file, so each side can show the other is connected.
        public static let keyboardSeenAt = "keyboardSeenAt"
        public static let appSeenAt = "appSeenAt"

        /// Everything that is synced between app and keyboard.
        public static let synced = [autocorrect, suggestions, barMode, grammar, grammarAutoApply, autoCapitalize,
                                    doubleSpacePeriod, numberRow, haptics, sounds, languages, currentLanguage,
                                    resetLexiconToken]
    }

    /// The synced settings plus their timestamp, as written to the shared file.
    public func snapshot() -> [String: Any] {
        var result: [String: Any] = [Key.modifiedAt: defaults.double(forKey: Key.modifiedAt)]
        for key in Key.synced {
            if let value = defaults.object(forKey: key) { result[key] = value }
        }
        return result
    }

    /// Takes over `snapshot` when it is newer than what we have. Returns true when it did.
    @discardableResult
    public func apply(_ snapshot: [String: Any]) -> Bool {
        let theirs = (snapshot[Key.modifiedAt] as? Double) ?? 0
        guard theirs > defaults.double(forKey: Key.modifiedAt) else { return false }
        for key in Key.synced {
            if let value = snapshot[key] { defaults.set(value, forKey: key) }
        }
        defaults.set(theirs, forKey: Key.modifiedAt)
        return true
    }

    /// Two-way sync with the shared file: whichever side changed last wins.
    /// `heartbeat` (keyboardSeenAt / appSeenAt) is stamped into the file so the other side can tell we exist.
    /// Returns the file's contents after syncing.
    @discardableResult
    public func sync(with file: SettingsFile, heartbeat: String? = nil) -> [String: Any] {
        var contents = file.load() ?? [:]
        apply(contents)
        let mine = defaults.double(forKey: Key.modifiedAt)
        var changed = false
        if mine > ((contents[Key.modifiedAt] as? Double) ?? 0) {
            for (key, value) in snapshot() { contents[key] = value }
            changed = true
        }
        if let heartbeat {
            contents[heartbeat] = Date().timeIntervalSince1970
            changed = true
        }
        if changed { file.save(contents) }
        return contents
    }

    /// Marks the settings as changed now.
    public func touch() {
        defaults.set(Date().timeIntervalSince1970, forKey: Key.modifiedAt)
    }

    private func store(_ value: Any, _ key: String) {
        defaults.set(value, forKey: key)
        touch()
    }

    public let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.defaults.register(defaults: [
            Key.autocorrect: true,
            Key.suggestions: true,
            Key.barMode: SuggestionBarMode.compact.rawValue,
            Key.grammar: true,
            Key.grammarAutoApply: false,
            Key.autoCapitalize: true,
            Key.doubleSpacePeriod: true,
            Key.numberRow: false,
            Key.haptics: true,
            Key.sounds: false,
            Key.languages: "nl,en",
            Key.currentLanguage: "nl",
            Key.resetLexiconToken: 0
        ])
    }

    public var autocorrect: Bool {
        get { defaults.bool(forKey: Key.autocorrect) }
        set { store(newValue, Key.autocorrect) }
    }
    public var suggestions: Bool {
        get { defaults.bool(forKey: Key.suggestions) }
        set { store(newValue, Key.suggestions) }
    }
    public var barMode: SuggestionBarMode {
        get { SuggestionBarMode(rawValue: defaults.string(forKey: Key.barMode) ?? "") ?? .compact }
        set { store(newValue.rawValue, Key.barMode) }
    }
    public var grammar: Bool {
        get { defaults.bool(forKey: Key.grammar) }
        set { store(newValue, Key.grammar) }
    }
    public var grammarAutoApply: Bool {
        get { defaults.bool(forKey: Key.grammarAutoApply) }
        set { store(newValue, Key.grammarAutoApply) }
    }
    public var autoCapitalize: Bool {
        get { defaults.bool(forKey: Key.autoCapitalize) }
        set { store(newValue, Key.autoCapitalize) }
    }
    public var doubleSpacePeriod: Bool {
        get { defaults.bool(forKey: Key.doubleSpacePeriod) }
        set { store(newValue, Key.doubleSpacePeriod) }
    }
    public var numberRow: Bool {
        get { defaults.bool(forKey: Key.numberRow) }
        set { store(newValue, Key.numberRow) }
    }
    public var haptics: Bool {
        get { defaults.bool(forKey: Key.haptics) }
        set { store(newValue, Key.haptics) }
    }
    public var sounds: Bool {
        get { defaults.bool(forKey: Key.sounds) }
        set { store(newValue, Key.sounds) }
    }

    /// Enabled languages, in switching order. Never empty.
    public var languages: [KeyboardLanguage] {
        get {
            let parsed = (defaults.string(forKey: Key.languages) ?? "")
                .split(separator: ",")
                .compactMap { KeyboardLanguage(rawValue: String($0)) }
            return parsed.isEmpty ? [.dutch] : parsed
        }
        set { store(newValue.map(\.rawValue).joined(separator: ","), Key.languages) }
    }

    public var currentLanguage: KeyboardLanguage {
        get {
            let stored = KeyboardLanguage(rawValue: defaults.string(forKey: Key.currentLanguage) ?? "")
            let enabled = languages
            if let stored, enabled.contains(stored) { return stored }
            return enabled[0]
        }
        set { store(newValue.rawValue, Key.currentLanguage) }
    }

    /// Next enabled language after the current one (wraps around).
    public func language(after current: KeyboardLanguage, forward: Bool = true) -> KeyboardLanguage {
        let enabled = languages
        guard let i = enabled.firstIndex(of: current) else { return enabled[0] }
        let next = forward ? (i + 1) % enabled.count : (i - 1 + enabled.count) % enabled.count
        return enabled[next]
    }

    /// Bumped by the app to ask the keyboard to forget what it learned.
    public var resetLexiconToken: Int {
        get { defaults.integer(forKey: Key.resetLexiconToken) }
        set { store(newValue, Key.resetLexiconToken) }
    }
}
