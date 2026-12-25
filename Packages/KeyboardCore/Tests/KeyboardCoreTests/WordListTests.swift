import XCTest
@testable import KeyboardCore

/// Uses the word lists that ship with the keyboard.
enum Shipped {
    static let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Keyboard/Resources")
    static let lists: [KeyboardLanguage: WordList] = Dictionary(uniqueKeysWithValues: KeyboardLanguage.allCases.map {
        ($0, WordList(url: folder.appendingPathComponent("words-\($0.rawValue).txt"))!)
    })

    /// iOS's checker, as far as it matters here: it knows English, and accepts anything glued together in Dutch.
    final class Spell: SpellProvider {
        var glued: Set<String> = ["weekent", "burgermeester", "thuiswerkdag"]
        func isKnown(_ word: String, language: KeyboardLanguage) -> Bool {
            language == .dutch ? glued.contains(word.lowercased()) : Shipped.lists[language]!.entry(word.lowercased()) != nil && word != "amsterdam"
        }
        func guesses(for word: String, language: KeyboardLanguage) -> [String] { [] }
        func completions(for prefix: String, language: KeyboardLanguage) -> [String] { [] }
    }

    static func engine() -> SuggestionEngine {
        let engine = SuggestionEngine(spell: Spell(), lexicon: UserLexicon())
        engine.lists = lists
        engine.languages = [.dutch, .english]
        return engine
    }
}

final class WordListTests: XCTestCase {
    func testLookup() {
        let nl = Shipped.lists[.dutch]!
        XCTAssertTrue(nl.isDictionary)
        XCTAssertFalse(Shipped.lists[.english]!.isDictionary)
        XCTAssertEqual(nl.entry("niet")?.verified, true)
        XCTAssertNil(nl.entry("nietx"))
        XCTAssertNil(nl.entry(""))
        XCTAssertEqual(nl.entry("zo’n"), nl.entry("zo'n"))
        XCTAssertEqual(nl.entry(ignoringCapital: "Fiets")?.verified, true)
        XCTAssertGreaterThan(nl.entry("niet")!.level, nl.entry("gezellig")!.level)
        XCTAssertEqual(nl.entry("burgermeester")?.correction, "burgemeester")
    }

    func testCompletionsStartWithTheMostCommonWord() {
        XCTAssertEqual(Shipped.lists[.dutch]!.completions(of: "morg", limit: 1).first?.word, "morgen")
        XCTAssertEqual(Shipped.lists[.english]!.completions(of: "tomo", limit: 1).first?.word, "tomorrow")
    }

    func testEverydayDutchMistakes() {
        let engine = Shipped.engine()
        for (typed, meant) in [
            ("neit", "niet"), ("wnat", "want"), ("eht", "het"), ("nit", "niet"), ("hsllo", "hallo"), ("gezelig", "gezellig"), ("mischien", "misschien"),
            ("onmiddelijk", "onmiddellijk"), ("vergadring", "vergadering"), ("verjaardga", "verjaardag"), ("trzin", "trein"), ("sgool", "school"),
            ("weekent", "weekend"), ("burgermeester", "burgemeester"), ("ideeen", "ideeën"), ("gewerkd", "gewerkt"), ("gemaakd", "gemaakt"),
            ("gefietsd", "gefietst"), ("Amsetrdam", "Amsterdam"), ("belangrjk", "belangrijk")
        ] {
            XCTAssertEqual(engine.autocorrection(for: typed, language: .dutch), meant, typed)
        }
    }

    /// The frequency source cuts words at an apostrophe, so these used to count as never seen: "autos" became "auto".
    func testForgottenApostrophes() {
        let engine = Shipped.engine()
        for (typed, meant) in [
            ("autos", "auto's"), ("fotos", "foto's"), ("babys", "baby's"), ("paginas", "pagina's"), ("videos", "video's"), ("collegas", "collega's"),
            ("menus", "menu's"), ("opas", "opa's"), ("euros", "euro's"), ("cameras", "camera's"), ("Fotos", "Foto's"), ("hobbys", "hobby's")
        ] {
            XCTAssertEqual(engine.autocorrection(for: typed, language: .dutch), meant, typed)
        }
        for word in ["auto's", "foto’s", "zo'n", "Lucas", "Thomas", "Jonas", "Texas", "atlas", "kompas", "jas"] {
            XCTAssertNil(engine.autocorrection(for: word, language: .dutch), word)
        }
        // Whoever types the apostrophe means it: "Tom's fiets", "da's goed".
        for word in ["Tom's", "da's", "John’s", "Eckhartt's"] {
            XCTAssertNil(engine.autocorrection(for: word, language: .dutch), word)
        }
        // On an English sentence "videos" is right.
        XCTAssertNil(engine.autocorrection(for: "videos", language: .english))
        XCTAssertTrue(Shipped.lists[.dutch]!.completions(of: "foto", limit: 6).contains { $0.word == "foto's" })
    }

    func testRealWordsSlangAndNamesStay() {
        let engine = Shipped.engine()
        for word in ["fiets", "thuiswerkdag", "zo’n", "Eén", "hey", "joh", "amai", "goesting", "gij", "chill", "appen", "meeting", "deadline", "sorry", "weekend"] {
            XCTAssertNil(engine.autocorrection(for: word, language: .dutch), word)
        }
        XCTAssertNil(engine.autocorrection(for: "Fadil", language: .dutch, startsSentence: false))
        // Someone's name is not a misspelling of a slightly more common name.
        for start in [true, false] {
            for name in ["Eckhartt", "Janssens", "Sanne", "Meijer"] {
                XCTAssertNil(engine.autocorrection(for: name, language: .dutch, startsSentence: start), name)
            }
        }
        // An English word, not the city.
        XCTAssertNil(engine.autocorrection(for: "nice", language: .dutch))
        XCTAssertEqual(engine.autocorrection(for: "amsterdam", language: .dutch), "Amsterdam")
    }

    /// The keyboard on English, the user typing Dutch.
    func testDutchWordsSurviveOnTheEnglishKeyboard() {
        let engine = Shipped.engine()
        for word in "ik ga morgen met de trein naar mijn moeder en dan eten we samen want zij wordt zestig jaar en dat vinden wij heel leuk".split(separator: " ") {
            XCTAssertNil(engine.autocorrection(for: String(word), language: .english), String(word))
        }
        for slang in ["oke", "joh"] { XCTAssertNil(engine.autocorrection(for: slang, language: .english), slang) }
    }

    func testGuessesTheLanguage() {
        let guesser = LanguageGuesser(lists: Shipped.lists)
        let both: [KeyboardLanguage] = [.english, .dutch]
        XCTAssertEqual(guesser.language(of: "ik ga morgen", current: .english, among: both), .dutch)
        XCTAssertEqual(guesser.language(of: "Mijn moeder", current: .english, among: both), .dutch)
        XCTAssertEqual(guesser.language(of: "I think we should", current: .dutch, among: both), .english)
        // Not enough to go on, or simply right already.
        XCTAssertEqual(guesser.language(of: "is", current: .english, among: both), .english)
        XCTAssertEqual(guesser.language(of: "We hebben een meeting over de deadline", current: .dutch, among: both), .dutch)
        XCTAssertEqual(guesser.language(of: "", current: .english, among: both), .english)
        // Only languages the user has switched on.
        XCTAssertEqual(guesser.language(of: "ik ga morgen", current: .english, among: [.english, .french]), .english)
        // Picked by hand: one Dutch word doesn't overrule that, a Dutch sentence does.
        XCTAssertEqual(guesser.language(of: "moeder", current: .english, among: both, chosen: true), .english)
        XCTAssertEqual(guesser.language(of: "ik ga morgen naar mijn moeder", current: .english, among: both, chosen: true), .dutch)
    }

    /// Runs on every letter typed.
    func testFastEnough() {
        let engine = Shipped.engine()
        let words = ["vergadri", "verjaardga", "neit", "onmiddelij", "boodschapoen"]
        let start = Date()
        for word in words { _ = engine.autocorrection(for: word, language: .dutch) }
        XCTAssertLessThan(Date().timeIntervalSince(start) / Double(words.count), 0.25, "per word, in a debug build")
    }
}
