import Foundation

/// Fixed replacements that are safe to apply automatically, checked before the spell checker.
public enum QuickFixes {
    public static func fix(for word: String, language: KeyboardLanguage) -> String? {
        let lower = word.lowercased()
        guard let replacement = table[language]?[lower] else { return nil }
        // "I" and friends are capitalised no matter how they were typed.
        if replacement.first?.isUppercase == true { return replacement }
        return Casing.apply(from: word, to: replacement)
    }

    static let table: [KeyboardLanguage: [String: String]] = [
        .english: [
            "i": "I", "im": "I'm", "ive": "I've", "i'm": "I'm", "i've": "I've", "i'll": "I'll", "i'd": "I'd",
            "dont": "don't", "didnt": "didn't", "doesnt": "doesn't", "isnt": "isn't", "wasnt": "wasn't",
            "arent": "aren't", "werent": "weren't", "havent": "haven't", "hasnt": "hasn't", "hadnt": "hadn't",
            "couldnt": "couldn't", "shouldnt": "shouldn't", "wouldnt": "wouldn't", "cant": "can't",
            "thats": "that's", "whats": "what's", "theyre": "they're", "youre": "you're", "theres": "there's",
            "alot": "a lot", "teh": "the", "becuase": "because", "recieve": "receive", "untill": "until"
        ],
        .dutch: [
            "savonds": "'s avonds", "smorgens": "'s morgens", "sochtends": "'s ochtends",
            "smiddags": "'s middags", "snachts": "'s nachts", "zon'n": "zo'n", "zn": "z'n", "mn": "m'n",
            "egt": "echt", "nogsteeds": "nog steeds", "opzich": "op zich", "tenminste": "ten minste",
            "persé": "per se", "ofzo": "of zo", "eigelijk": "eigenlijk", "natuurlijkk": "natuurlijk"
        ],
        .german: [
            "gehts": "geht's", "gibts": "gibt's", "wies": "wie's", "garnicht": "gar nicht",
            "vieleicht": "vielleicht", "nähmlich": "nämlich", "wiederspruch": "Widerspruch"
        ],
        .french: [
            "ca": "ça", "cest": "c'est", "jai": "j'ai", "quil": "qu'il",
            "nest": "n'est", "daccord": "d'accord", "aujourdhui": "aujourd'hui", "jsuis": "je suis",
            "deja": "déjà", "tres": "très", "etre": "être", "voila": "voilà"
        ]
    ]
}

/// Small, friendly word → emoji map for suggestions.
public enum EmojiSuggestions {
    public static func emoji(for word: String, language: KeyboardLanguage) -> String? {
        table[language]?[word.lowercased()]
    }

    static let table: [KeyboardLanguage: [String: String]] = [
        .dutch: [
            "hart": "❤️", "liefde": "❤️", "haha": "😂", "lol": "😂", "blij": "😊", "verdrietig": "😢",
            "boos": "😠", "feest": "🎉", "verjaardag": "🎂", "taart": "🎂", "koffie": "☕️", "bier": "🍺",
            "wijn": "🍷", "pizza": "🍕", "zon": "☀️", "regen": "🌧️", "sneeuw": "❄️", "hond": "🐶",
            "kat": "🐱", "auto": "🚗", "fiets": "🚲", "vliegtuig": "✈️", "huis": "🏠", "werk": "💼",
            "geld": "💰", "muziek": "🎵", "voetbal": "⚽️", "top": "👍", "dankje": "🙏", "bedankt": "🙏",
            "slapen": "😴", "kus": "😘", "vuur": "🔥", "ok": "👌", "denken": "🤔"
        ],
        .english: [
            "heart": "❤️", "love": "❤️", "haha": "😂", "lol": "😂", "happy": "😊", "sad": "😢",
            "angry": "😠", "party": "🎉", "birthday": "🎂", "cake": "🎂", "coffee": "☕️", "beer": "🍺",
            "wine": "🍷", "pizza": "🍕", "sun": "☀️", "rain": "🌧️", "snow": "❄️", "dog": "🐶",
            "cat": "🐱", "car": "🚗", "bike": "🚲", "plane": "✈️", "home": "🏠", "work": "💼",
            "money": "💰", "music": "🎵", "football": "⚽️", "thanks": "🙏", "sleep": "😴",
            "kiss": "😘", "fire": "🔥", "ok": "👌", "think": "🤔", "cool": "😎"
        ],
        .german: [
            "herz": "❤️", "liebe": "❤️", "haha": "😂", "glücklich": "😊", "traurig": "😢",
            "party": "🎉", "geburtstag": "🎂", "kaffee": "☕️", "bier": "🍺", "wein": "🍷",
            "pizza": "🍕", "sonne": "☀️", "regen": "🌧️", "hund": "🐶", "katze": "🐱", "auto": "🚗",
            "danke": "🙏", "feuer": "🔥", "ok": "👌", "geld": "💰", "musik": "🎵"
        ],
        .french: [
            "coeur": "❤️", "cœur": "❤️", "amour": "❤️", "mdr": "😂", "haha": "😂", "content": "😊",
            "triste": "😢", "fête": "🎉", "anniversaire": "🎂", "café": "☕️", "bière": "🍺",
            "vin": "🍷", "pizza": "🍕", "soleil": "☀️", "pluie": "🌧️", "chien": "🐶", "chat": "🐱",
            "voiture": "🚗", "merci": "🙏", "feu": "🔥", "ok": "👌", "argent": "💰", "musique": "🎵"
        ]
    ]
}

/// Words offered at the start of a sentence before the keyboard has learned anything.
public enum StarterWords {
    public static func words(for language: KeyboardLanguage) -> [String] {
        switch language {
        case .dutch: return ["Ik", "Het", "De"]
        case .english: return ["I", "The", "It"]
        case .german: return ["Ich", "Das", "Wir"]
        case .french: return ["Je", "C'est", "Le"]
        }
    }
}
