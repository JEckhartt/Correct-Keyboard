import Foundation

public enum KeyboardPage: Hashable, Sendable {
    case letters, numbers, symbols
}

public enum KeyAction: Hashable, Sendable {
    case character(String)
    case shift
    case backspace
    case space
    case returnKey
    case page(KeyboardPage)
    case emoji
    case globe
}

public struct KeySpec: Hashable, Sendable {
    public var action: KeyAction
    /// Relative width; a letter key is 1. Every full row adds up to 10.
    public var width: Double
    /// Long-press alternatives (accents, related symbols).
    public var alternates: [String]

    public init(_ action: KeyAction, width: Double = 1, alternates: [String] = []) {
        self.action = action
        self.width = width
        self.alternates = alternates
    }

    public var isCharacter: Bool {
        if case .character = action { return true }
        return false
    }
}

public struct KeyboardRow: Hashable, Sendable {
    public var keys: [KeySpec]
    /// Relative height; normal rows are 1, the optional number row is shorter.
    public var height: Double
    public var isNumberRow: Bool

    public init(_ keys: [KeySpec], height: Double = 1, isNumberRow: Bool = false) {
        self.keys = keys
        self.height = height
        self.isNumberRow = isNumberRow
    }

    public var totalWidth: Double { keys.reduce(0) { $0 + $1.width } }
}

public struct KeyboardLayout: Hashable, Sendable {
    public var rows: [KeyboardRow]
    public init(rows: [KeyboardRow]) { self.rows = rows }
    public static let unitsPerRow: Double = 10
    public var totalHeight: Double { rows.reduce(0) { $0 + $1.height } }
}

public enum LayoutBuilder {
    public static func letterRows(_ style: LayoutStyle) -> [String] {
        switch style {
        case .qwerty: return ["qwertyuiop", "asdfghjkl", "zxcvbnm"]
        case .qwertz: return ["qwertzuiop", "asdfghjkl", "yxcvbnm"]
        case .azerty: return ["azertyuiop", "qsdfghjklm", "wxcvbn'"]
        }
    }

    public static func build(language: KeyboardLanguage,
                             page: KeyboardPage,
                             numberRow: Bool,
                             showGlobe: Bool) -> KeyboardLayout {
        var rows: [KeyboardRow] = []
        switch page {
        case .letters:
            if numberRow {
                rows.append(KeyboardRow(chars("1234567890", language), height: 0.8, isNumberRow: true))
            }
            let letters = letterRows(language.layoutStyle)
            rows.append(KeyboardRow(chars(letters[0], language)))
            rows.append(KeyboardRow(chars(letters[1], language)))
            rows.append(KeyboardRow(
                [KeySpec(.shift, width: 1.5)] + chars(letters[2], language) + [KeySpec(.backspace, width: 1.5)]
            ))
        case .numbers:
            rows.append(KeyboardRow(chars("1234567890", language)))
            rows.append(KeyboardRow(chars("-/:;()\(language.currency)&@\"", language)))
            rows.append(KeyboardRow(
                [KeySpec(.page(.symbols), width: 1.5)] + punctuationRow(language) + [KeySpec(.backspace, width: 1.5)]
            ))
        case .symbols:
            let money = language == .english ? "€£¥•" : "$£¥•"
            rows.append(KeyboardRow(chars("[]{}#%^*+=", language)))
            rows.append(KeyboardRow(chars("_\\|~<>" + money, language)))
            rows.append(KeyboardRow(
                [KeySpec(.page(.numbers), width: 1.5)] + punctuationRow(language) + [KeySpec(.backspace, width: 1.5)]
            ))
        }
        rows.append(bottomRow(page: page, showGlobe: showGlobe, language: language))
        return KeyboardLayout(rows: rows)
    }

    private static func punctuationRow(_ language: KeyboardLanguage) -> [KeySpec] {
        Array(".,?!'").map { KeySpec(.character(String($0)), width: 1.4, alternates: alternates(for: String($0), language)) }
    }

    private static func bottomRow(page: KeyboardPage, showGlobe: Bool, language: KeyboardLanguage) -> KeyboardRow {
        var keys: [KeySpec] = []
        keys.append(KeySpec(.page(page == .letters ? .numbers : .letters), width: 1.25))
        if showGlobe { keys.append(KeySpec(.globe, width: 1.25)) }
        keys.append(KeySpec(.emoji, width: 1.25))
        let fixed = keys.reduce(0) { $0 + $1.width } + 1 + 2 // "." key and return key
        keys.append(KeySpec(.space, width: KeyboardLayout.unitsPerRow - fixed))
        keys.append(KeySpec(.character("."), width: 1, alternates: alternates(for: ".", language)))
        keys.append(KeySpec(.returnKey, width: 2))
        return KeyboardRow(keys)
    }

    private static func chars(_ string: String, _ language: KeyboardLanguage) -> [KeySpec] {
        string.map { KeySpec(.character(String($0)), alternates: alternates(for: String($0), language)) }
    }

    /// Long-press alternates, ordered by how common they are in the language.
    public static func alternates(for key: String, _ language: KeyboardLanguage) -> [String] {
        switch (language, key) {
        case (.dutch, "e"): return ["é", "ë", "è", "ê"]
        case (.dutch, "i"): return ["ij", "ï", "í"]
        case (.dutch, "o"): return ["ó", "ö", "ô"]
        case (.dutch, "u"): return ["ü", "ú", "û"]
        case (.dutch, "a"): return ["á", "ä", "à"]
        case (.dutch, "'"): return ["’", "‘"]

        case (.german, "a"): return ["ä", "à", "á"]
        case (.german, "o"): return ["ö", "ó", "ò"]
        case (.german, "u"): return ["ü", "ú", "ù"]
        case (.german, "s"): return ["ß", "ś"]
        case (.german, "e"): return ["é", "è", "ê"]

        case (.french, "e"): return ["é", "è", "ê", "ë"]
        case (.french, "a"): return ["à", "â", "æ"]
        case (.french, "c"): return ["ç"]
        case (.french, "u"): return ["ù", "û", "ü"]
        case (.french, "o"): return ["ô", "œ", "ö"]
        case (.french, "i"): return ["î", "ï"]
        case (.french, "y"): return ["ÿ"]
        case (.french, "'"): return ["’", "«", "»"]

        case (_, "e"): return ["é", "è", "ê", "ë"]
        case (_, "a"): return ["á", "à", "â", "ä", "å"]
        case (_, "o"): return ["ó", "ò", "ô", "ö", "ø"]
        case (_, "u"): return ["ú", "ù", "û", "ü"]
        case (_, "i"): return ["í", "ì", "î", "ï"]
        case (_, "c"): return ["ç"]
        case (_, "n"): return ["ñ"]
        case (_, "s"): return ["ß"]

        case (_, "."): return ["…", ",", "?", "!"]
        case (_, ","): return [";", ":"]
        case (_, "?"): return ["¿"]
        case (_, "!"): return ["¡"]
        case (_, "'"): return ["’", "‘", "\""]
        case (_, "\""): return ["“", "”", "„", "«", "»"]
        case (_, "-"): return ["–", "—", "•"]
        case (_, "0"): return ["°"]
        case (_, "€"), (_, "$"): return ["€", "$", "£", "¥"]
        default: return []
        }
    }
}
