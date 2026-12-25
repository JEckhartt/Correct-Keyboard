import XCTest
@testable import KeyboardCore

/// Correct sentences the grammar checker must leave alone, typed word by word like a user would.
final class GrammarFalseAlarmTests: XCTestCase {
    private func alarms(_ sentence: String, _ language: KeyboardLanguage) -> [String] {
        let words = sentence.split(separator: " ")
        return words.indices.compactMap { i in
            GrammarChecker().check(words[...i].joined(separator: " "), language: language).map { "\($0.original) → \($0.replacement)" }
        }
    }

    func testCorrectDutchIsLeftAlone() {
        for sentence in [
            "Bedankt voor je antwoord", "Kun jij antwoord geven", "Het land is groot", "Dat antwoord is goed",
            "Ben je bereid om te komen", "Bent u bereid te helpen", "Die strijd is voorbij", "Het beleid is nieuw",
            "Je kleed is mooi", "Wat vind je land van herkomst", "Je raad was goed",
            "Als ik je vind dan bel ik", "Wat ik je bied is veel", "Als ik ze vind dan bel ik", "Omdat ik het zo vind",
            "Van je houd ik het meest", "Dat vind ik leuk", "Hij heeft je verleid", "Heb je beantwoord wat hij vroeg",
            "Als je je bed opmaakt", "Als u u aanmeldt", "Als het het doet", "Omdat ze ze kent", "Dat zijn zijn ouders", "Haar haar is lang",
            "Later als ik groot ben", "Het is beter als je komt", "Liever als het droog is", "Het is goedkoper als je samen reist"
        ] {
            XCTAssertEqual(alarms(sentence, .dutch), [], sentence)
        }
    }

    func testCorrectEnglishGermanAndFrenchAreLeftAlone() {
        for (sentence, language) in [
            ("He saw an unidentified object", KeyboardLanguage.english), ("I got an SMS", .english), ("It is an unimportant detail", .english),
            ("Plan a is better", .english), ("What it is is great", .english), ("It is a ubiquitous thing", .english), ("It is a university", .english),
            ("Weil sie sie kennt", .german), ("Ob ihr ihr helft", .german),
            ("Le onze mai", .french), ("Le oui gagne", .french)
        ] {
            XCTAssertEqual(alarms(sentence, language), [], sentence)
        }
    }

    func testRealMistakesAreStillFound() {
        XCTAssertEqual(alarms("ik denk dat je word gebeld", .dutch), ["je word → je wordt"])
        XCTAssertEqual(alarms("als je je bevind", .dutch), ["je bevind → je bevindt"])
        XCTAssertEqual(alarms("dan ik antwoordt", .dutch), ["ik antwoordt → ik antwoord"])
        XCTAssertEqual(alarms("er word gebeld", .dutch), ["er word gebeld → er wordt gebeld"])
        XCTAssertEqual(alarms("hij is groter als", .dutch), ["als → dan"])
        XCTAssertEqual(alarms("dat is beter als mij", .dutch), ["als mij → dan mij"])
        XCTAssertEqual(alarms("de de", .dutch), ["de de → de"])
        XCTAssertEqual(alarms("she ate a apple", .english), ["a apple → an apple"])
    }

    /// "Groter als" can still turn out right ("groter als je het opblaast"), so never rewrite it unasked.
    func testUncertainFixesAreOnlySuggested() {
        XCTAssertEqual(GrammarChecker().check("hij is groter als", language: .dutch)?.onlySuggest, true)
        XCTAssertEqual(GrammarChecker().check("ik wordt", language: .dutch)?.onlySuggest, false)
    }
}

final class LearningTests: XCTestCase {
    private func engine(_ lexicon: UserLexicon = UserLexicon()) -> SuggestionEngine {
        SuggestionEngine(spell: MockSpell([.dutch: ["hallo", "hoe", "of"], .english: ["hello"]]), lexicon: lexicon)
    }

    func testKeptWordIsNeverQuickFixedAgain() {
        let e = engine()
        XCTAssertEqual(e.autocorrection(for: "ofzo", language: .dutch), "of zo")
        e.lexicon.learn("ofzo")                    // the user undid the correction
        XCTAssertNil(e.autocorrection(for: "ofzo", language: .dutch))
    }

    func testRealWordsAreNotQuickFixed() {
        XCTAssertNil(QuickFixes.fix(for: "tenminste", language: .dutch))
        XCTAssertNil(QuickFixes.fix(for: "wies", language: .german))
    }

    func testPredictionsAndCompletionsKeepTheirCapitals() {
        let lexicon = UserLexicon()
        for _ in 0..<3 {
            lexicon.record(word: "Amsterdam", previous: "in")
            lexicon.record(word: "I", previous: "and")
        }
        XCTAssertEqual(lexicon.predictions(after: "in"), ["Amsterdam"])
        XCTAssertEqual(lexicon.predictions(after: "and"), ["I"])
        XCTAssertEqual(lexicon.completions(prefix: "ams"), ["Amsterdam"])
    }

    func testCapitalAtTheStartOfASentenceSaysNothing() {
        let lexicon = UserLexicon()
        for _ in 0..<3 { lexicon.record(word: "Morgen", previous: nil) }
        XCTAssertEqual(lexicon.completions(prefix: "mor"), ["morgen"])
    }

    func testSpellingSurvivesSavingAndOldFilesStillLoad() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).json")
        let lexicon = UserLexicon(storageURL: url)
        for _ in 0..<2 { lexicon.record(word: "Sam", previous: "hoi") }
        lexicon.saveInBackground()
        lexicon.save()
        XCTAssertEqual(UserLexicon(storageURL: url).predictions(after: "hoi"), ["Sam"])

        try Data(#"{"counts":{"fiets":4},"learned":["hsllo"],"bigrams":{"de":{"fiets":3}}}"#.utf8).write(to: url)
        let old = UserLexicon(storageURL: url)
        XCTAssertTrue(old.isLearned("hsllo"))
        XCTAssertEqual(old.predictions(after: "de"), ["fiets"])
    }
}

final class CursorTests: XCTestCase {
    func testKnowsWhenTheCursorIsInsideAWord() {
        XCTAssertTrue(TextContext(textBeforeCursor: "im", textAfterCursor: "possible").isInsideWord)
        XCTAssertTrue(TextContext(textBeforeCursor: "it", textAfterCursor: "'s").isInsideWord)
        XCTAssertFalse(TextContext(textBeforeCursor: "'hallo", textAfterCursor: "' zei").isInsideWord)
        XCTAssertFalse(TextContext(textBeforeCursor: "im", textAfterCursor: " possible").isInsideWord)
        XCTAssertFalse(TextContext(textBeforeCursor: "im").isInsideWord)
    }

    func testNoSuggestionsInsideAWord() {
        let e = SuggestionEngine(spell: MockSpell([.dutch: ["hallo", "hoe", "of"], .english: ["hello"]]), lexicon: UserLexicon())
        let result = e.suggestions(for: TextContext(textBeforeCursor: "hsllo", textAfterCursor: "tje"), language: .dutch, autocorrect: true)
        XCTAssertNil(result.autocorrection)
        XCTAssertTrue(result.slots.allSatisfy { $0 == nil })
    }

    /// iOS counts UTF-16 units: one step over 👨‍👩‍👧 has to be 8 of them, or the cursor lands inside it.
    func testCursorStepsOverWholeEmoji() {
        XCTAssertEqual(CursorStep.utf16Offset(steps: 1, before: "", after: "👨‍👩‍👧a"), 8)
        XCTAssertEqual(CursorStep.utf16Offset(steps: -2, before: "a👍", after: ""), -3)
        XCTAssertEqual(CursorStep.utf16Offset(steps: 3, before: nil, after: "ab"), 3)
        XCTAssertEqual(CursorStep.utf16Offset(steps: -1, before: nil, after: nil), -1)
    }
}

final class ConnectionTests: XCTestCase {
    func testOldSignOfLifeIsNotCalledConnected() {
        let now = 1_000_000.0
        XCTAssertEqual(KeyboardContact(seenAt: nil, now: now), .never)
        XCTAssertEqual(KeyboardContact(seenAt: now - 60, now: now), .recent)
        XCTAssertEqual(KeyboardContact(seenAt: now - 3 * 86_400, now: now), .stale)
    }

    /// Changed before the very first sync after an update: no baseline yet, but clearly a choice.
    func testChoiceMadeBeforeTheFirstSyncIsNotLost() {
        let settings = KeyboardSettings(defaults: UserDefaults(suiteName: "first-\(UUID().uuidString)")!)
        settings.defaults.set(true, forKey: KeyboardSettings.Key.numberRow)
        settings.noteChanges()
        XCTAssertNotNil(settings.stamps[KeyboardSettings.Key.numberRow])
        XCTAssertNil(settings.stamps[KeyboardSettings.Key.haptics])
    }
}
