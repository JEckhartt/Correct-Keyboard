import Foundation

public enum SuggestionBarMode: String, CaseIterable, Codable, Sendable {
    /// A slim 30 pt strip above the keys.
    case compact
    /// No strip at all: the correction shows on the space bar, grammar tips float over the keys.
    case hidden
}

/// Settings shared between the app and the keyboard through an App Group.
/// The keyboard can only read them when the user grants "Full Access";
/// without it every value falls back to its default.
public final class KeyboardSettings {
    /// Change this together with the entitlements files.
    public static let appGroup = "group.nl.correct.keyboard"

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
    }

    public let defaults: UserDefaults

    public init(defaults: UserDefaults? = UserDefaults(suiteName: KeyboardSettings.appGroup)) {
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
        set { defaults.set(newValue, forKey: Key.autocorrect) }
    }
    public var suggestions: Bool {
        get { defaults.bool(forKey: Key.suggestions) }
        set { defaults.set(newValue, forKey: Key.suggestions) }
    }
    public var barMode: SuggestionBarMode {
        get { SuggestionBarMode(rawValue: defaults.string(forKey: Key.barMode) ?? "") ?? .compact }
        set { defaults.set(newValue.rawValue, forKey: Key.barMode) }
    }
    public var grammar: Bool {
        get { defaults.bool(forKey: Key.grammar) }
        set { defaults.set(newValue, forKey: Key.grammar) }
    }
    public var grammarAutoApply: Bool {
        get { defaults.bool(forKey: Key.grammarAutoApply) }
        set { defaults.set(newValue, forKey: Key.grammarAutoApply) }
    }
    public var autoCapitalize: Bool {
        get { defaults.bool(forKey: Key.autoCapitalize) }
        set { defaults.set(newValue, forKey: Key.autoCapitalize) }
    }
    public var doubleSpacePeriod: Bool {
        get { defaults.bool(forKey: Key.doubleSpacePeriod) }
        set { defaults.set(newValue, forKey: Key.doubleSpacePeriod) }
    }
    public var numberRow: Bool {
        get { defaults.bool(forKey: Key.numberRow) }
        set { defaults.set(newValue, forKey: Key.numberRow) }
    }
    public var haptics: Bool {
        get { defaults.bool(forKey: Key.haptics) }
        set { defaults.set(newValue, forKey: Key.haptics) }
    }
    public var sounds: Bool {
        get { defaults.bool(forKey: Key.sounds) }
        set { defaults.set(newValue, forKey: Key.sounds) }
    }

    /// Enabled languages, in switching order. Never empty.
    public var languages: [KeyboardLanguage] {
        get {
            let parsed = (defaults.string(forKey: Key.languages) ?? "")
                .split(separator: ",")
                .compactMap { KeyboardLanguage(rawValue: String($0)) }
            return parsed.isEmpty ? [.dutch] : parsed
        }
        set { defaults.set(newValue.map(\.rawValue).joined(separator: ","), forKey: Key.languages) }
    }

    public var currentLanguage: KeyboardLanguage {
        get {
            let stored = KeyboardLanguage(rawValue: defaults.string(forKey: Key.currentLanguage) ?? "")
            let enabled = languages
            if let stored, enabled.contains(stored) { return stored }
            return enabled[0]
        }
        set { defaults.set(newValue.rawValue, forKey: Key.currentLanguage) }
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
        set { defaults.set(newValue, forKey: Key.resetLexiconToken) }
    }
}
