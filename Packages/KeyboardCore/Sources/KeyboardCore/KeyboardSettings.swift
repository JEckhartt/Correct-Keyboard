import Foundation

public enum SuggestionBarMode: String, CaseIterable, Codable, Sendable {
    /// A slim 30 pt strip above the keys.
    case compact
    /// No strip at all: the correction shows on the space bar, grammar tips float over the keys.
    case hidden
}

/// Keyboard settings. The keyboard keeps its own copy (always readable, also
/// without Full Access) and syncs it with the app through an App Group when it can:
/// whichever side changed last wins.
public final class KeyboardSettings {
    /// Change this together with the entitlements files.
    public static let defaultAppGroup = "group.nl.correct.keyboard"

    /// The App Group this build is actually signed with. Sideloading tools such as
    /// AltStore re-sign with a different group and list it under `ALTAppGroups`.
    public static func appGroupIdentifier(bundle: Bundle = .main) -> String {
        if let groups = bundle.object(forInfoDictionaryKey: "ALTAppGroups") as? [String],
           let first = groups.first(where: { $0.hasPrefix(defaultAppGroup) }) ?? groups.first {
            return first
        }
        return defaultAppGroup
    }

    public static var appGroup: String { appGroupIdentifier() }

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
        /// Written by the keyboard so the app can show it is connected.
        public static let keyboardSeenAt = "keyboardSeenAt"

        /// Everything that is synced between app and keyboard.
        public static let synced = [autocorrect, suggestions, barMode, grammar, grammarAutoApply, autoCapitalize,
                                    doubleSpacePeriod, numberRow, haptics, sounds, languages, currentLanguage,
                                    resetLexiconToken]
    }

    /// Copies all synced settings from `source` into `target` when `source` changed more recently.
    /// Returns true when something was copied.
    @discardableResult
    public static func syncNewer(from source: UserDefaults, into target: UserDefaults) -> Bool {
        let sourceTime = source.double(forKey: Key.modifiedAt)
        guard sourceTime > target.double(forKey: Key.modifiedAt) else { return false }
        for key in Key.synced {
            if let value = source.object(forKey: key) {
                target.set(value, forKey: key)
            } else {
                target.removeObject(forKey: key)
            }
        }
        target.set(sourceTime, forKey: Key.modifiedAt)
        return true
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

    public init(defaults: UserDefaults? = UserDefaults(suiteName: KeyboardSettings.appGroupIdentifier())) {
        self.defaults = defaults ?? .standard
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
