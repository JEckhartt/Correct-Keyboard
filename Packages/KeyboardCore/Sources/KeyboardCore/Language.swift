import Foundation

/// Physical arrangement of the letter keys.
public enum LayoutStyle: String, Sendable {
    case qwerty, qwertz, azerty
}

/// A language the keyboard can type in. Each language brings its own layout,
/// accent alternates, spell checker code, quick fixes and grammar rules.
public enum KeyboardLanguage: String, CaseIterable, Codable, Sendable {
    case dutch = "nl"
    case english = "en"
    case german = "de"
    case french = "fr"

    public var displayName: String {
        switch self {
        case .dutch: return "Nederlands"
        case .english: return "English"
        case .german: return "Deutsch"
        case .french: return "Français"
        }
    }

    public var shortName: String { rawValue.uppercased() }

    /// Language code understood by `UITextChecker`.
    public var spellCheckerCode: String {
        switch self {
        case .dutch: return "nl_NL"
        case .english: return "en_US"
        case .german: return "de_DE"
        case .french: return "fr_FR"
        }
    }

    public var layoutStyle: LayoutStyle {
        switch self {
        case .dutch, .english: return .qwerty
        case .german: return .qwertz
        case .french: return .azerty
        }
    }

    /// Currency symbol shown first on the numbers page.
    public var currency: String {
        self == .english ? "$" : "€"
    }

    /// French typography puts a narrow no-break space before ? ! : ;
    public var spacesBeforeHighPunctuation: Bool { self == .french }
}
