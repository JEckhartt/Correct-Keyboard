import Foundation

public enum SuggestionBarMode: String, CaseIterable, Codable, Sendable {
    /// A slim 30 pt strip above the keys.
    case compact
    /// No strip at all: the correction shows on the space bar, grammar tips float over the keys.
    case hidden
}

/// How hard a key press taps back.
public enum HapticStrength: String, CaseIterable, Codable, Sendable {
    case light, medium, strong

    public var displayName: String {
        switch self {
        case .light: return "Licht"
        case .medium: return "Middel"
        case .strong: return "Sterk"
        }
    }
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
        public static let hapticStrength = "hapticStrength"
        public static let languages = "languages"
        public static let autoLanguage = "autoLanguage"
        public static let currentLanguage = "currentLanguage"
        public static let resetLexiconToken = "resetLexiconToken"
        /// When any setting last changed, to decide which copy is newer.
        public static let modifiedAt = "modifiedAt"
        /// Heartbeats in the shared file, so each side can show the other is connected.
        public static let keyboardSeenAt = "keyboardSeenAt"
        public static let appSeenAt = "appSeenAt"
        /// Per-setting change times, and the values seen at the last sync.
        public static let stamps = "stamps"
        static let baseline = "syncBaseline"

        /// Everything that is synced between app and keyboard.
        public static let synced = [autocorrect, suggestions, barMode, grammar, grammarAutoApply, autoCapitalize,
                                    doubleSpacePeriod, numberRow, haptics, hapticStrength, sounds, languages, autoLanguage, currentLanguage,
                                    resetLexiconToken]
    }

    // MARK: - Sync

    /// Per setting: when it last changed. Lets app and keyboard each change different
    /// settings without one side's older copy overwriting the other's.
    public var stamps: [String: Double] {
        (defaults.dictionary(forKey: Key.stamps) as? [String: Double]) ?? [:]
    }

    /// Stamps settings that changed behind our back (the app's @AppStorage writes straight
    /// into UserDefaults), by comparing with the values seen at the previous sync.
    public func noteChanges(now: Double = Date().timeIntervalSince1970) {
        var stamps = self.stamps
        var baseline = defaults.dictionary(forKey: Key.baseline) ?? [:]
        if baseline.isEmpty, stamps.isEmpty {
            // Coming from the version with one timestamp for everything.
            let legacy = defaults.double(forKey: Key.modifiedAt)
            if legacy > 0 {
                for key in Key.synced { stamps[key] = legacy }
            }
        }
        for key in Key.synced {
            guard let value = defaults.object(forKey: key) else { continue }
            if let seen = baseline[key] {
                if !Self.same(seen, value) { stamps[key] = now }
            } else if stamps[key] == nil, !Self.same(Self.defaultValues[key], value) {
                // A key we never saw before (first run, or a setting added by an update) only counts as
                // changed when it differs from the default: stamping a default would let it overwrite
                // a choice made on the other side.
                stamps[key] = now
            }
            baseline[key] = value
        }
        defaults.set(stamps, forKey: Key.stamps)
        defaults.set(baseline, forKey: Key.baseline)
    }

    /// Two-way sync with the shared file(s). Per setting, the newest change wins.
    /// `heartbeat` (keyboardSeenAt / appSeenAt) tells the other side we exist.
    /// Writes to every file given (one per reachable App Group) and returns the merged contents.
    @discardableResult
    public func sync(with files: [SettingsFile], heartbeat: String? = nil,
                     now: Double = Date().timeIntervalSince1970) -> [String: Any] {
        noteChanges(now: now)
        var stamps = self.stamps
        var baseline = defaults.dictionary(forKey: Key.baseline) ?? [:]

        // Newest value per setting across all files.
        let loaded = files.map { $0.load() }
        var theirValue: [String: Any] = [:]
        var theirStamp: [String: Double] = [:]
        var seen: [String: Double] = [:]
        for contents in loaded.compactMap({ $0 }) {
            let fileStamps = Self.fileStamps(contents)
            for key in Key.synced {
                guard let value = contents[key], let stamp = fileStamps[key], stamp > (theirStamp[key] ?? -1) else { continue }
                theirValue[key] = value
                theirStamp[key] = stamp
            }
            for key in [Key.appSeenAt, Key.keyboardSeenAt] {
                if let t = contents[key] as? Double { seen[key] = max(seen[key] ?? 0, t) }
            }
        }

        // Take over what the other side changed more recently.
        for (key, stamp) in theirStamp where stamp > (stamps[key] ?? 0) {
            defaults.set(theirValue[key], forKey: key)
            stamps[key] = stamp
            baseline[key] = theirValue[key]
        }
        defaults.set(stamps, forKey: Key.stamps)
        defaults.set(baseline, forKey: Key.baseline)

        // What every file should hold now.
        var merged: [String: Any] = [Key.stamps: stamps]
        for key in Key.synced where stamps[key] != nil {
            if let value = defaults.object(forKey: key) { merged[key] = value }
        }
        merged[Key.modifiedAt] = stamps.values.max() ?? 0
        for (key, t) in seen { merged[key] = t }
        if let heartbeat { merged[heartbeat] = now }

        for (file, contents) in zip(files, loaded) {
            let current = contents ?? [:]
            let stale = Self.fileStamps(current) != stamps
                || Key.synced.contains { key in stamps[key] != nil && !Self.same(current[key], merged[key]) }
            // Heartbeats are refreshed at most every 30 s, so frequent syncs don't keep rewriting the file.
            let beat = heartbeat.map { now - ((current[$0] as? Double) ?? 0) > 30 } ?? false
            if stale || beat || contents == nil { file.save(merged) }
        }
        return merged
    }

    @discardableResult
    public func sync(with file: SettingsFile, heartbeat: String? = nil) -> [String: Any] {
        sync(with: [file], heartbeat: heartbeat)
    }

    /// Stamps in a file; files from the older version only have one `modifiedAt`.
    static func fileStamps(_ contents: [String: Any]) -> [String: Double] {
        if let stamps = contents[Key.stamps] as? [String: Double] { return stamps }
        guard let legacy = contents[Key.modifiedAt] as? Double, legacy > 0 else { return [:] }
        var result: [String: Double] = [:]
        for key in Key.synced where contents[key] != nil { result[key] = legacy }
        return result
    }

    /// Value equality for plist values, also across Bool/NSNumber bridging.
    static func same(_ a: Any?, _ b: Any?) -> Bool {
        guard let a, let b else { return a == nil && b == nil }
        if let x = a as? String, let y = b as? String { return x == y }
        if let x = a as? Bool, let y = b as? Bool { return x == y }
        if let x = a as? Int, let y = b as? Int { return x == y }
        if let x = a as? Double, let y = b as? Double { return x == y }
        return String(describing: a) == String(describing: b)
    }

    private func store(_ value: Any, _ key: String) {
        defaults.set(value, forKey: key)
        let now = Date().timeIntervalSince1970
        var stamps = self.stamps
        stamps[key] = now
        defaults.set(stamps, forKey: Key.stamps)
        var baseline = defaults.dictionary(forKey: Key.baseline) ?? [:]
        if !baseline.isEmpty { baseline[key] = value }
        defaults.set(baseline, forKey: Key.baseline)
        defaults.set(now, forKey: Key.modifiedAt)
    }

    static let defaultValues: [String: Any] = [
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
        Key.hapticStrength: HapticStrength.medium.rawValue,
        Key.languages: "nl,en",
        Key.autoLanguage: true,
        Key.currentLanguage: "nl",
        Key.resetLexiconToken: 0
    ]

    public let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.defaults.register(defaults: Self.defaultValues)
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
    public var hapticStrength: HapticStrength {
        get { HapticStrength(rawValue: defaults.string(forKey: Key.hapticStrength) ?? "") ?? .medium }
        set { store(newValue.rawValue, Key.hapticStrength) }
    }
    public var sounds: Bool {
        get { defaults.bool(forKey: Key.sounds) }
        set { store(newValue, Key.sounds) }
    }

    /// Follow the language being typed instead of only the one on the space bar.
    public var autoLanguage: Bool {
        get { defaults.bool(forKey: Key.autoLanguage) }
        set { store(newValue, Key.autoLanguage) }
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
