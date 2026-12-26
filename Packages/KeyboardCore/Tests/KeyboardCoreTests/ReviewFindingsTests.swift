import XCTest
@testable import KeyboardCore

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

    func testListsTheWordsTheUserKept() {
        let lexicon = UserLexicon()
        lexicon.learn("goesting")
        lexicon.learn("Eckhartt")
        lexicon.learn("Gwn", startsSentence: true)      // the capital only comes from the sentence
        for _ in 0..<5 { lexicon.record(word: "fiets", previous: "de") }
        XCTAssertEqual(lexicon.taughtWords, ["Eckhartt", "goesting", "gwn"], "Only what the user put back, in alphabetical order")
    }

    func testForgettingAWordRemovesEveryTrace() {
        let e = engine()
        e.lexicon.learn("hsllo")
        for _ in 0..<3 { e.lexicon.record(word: "hsllo", previous: "oh") }
        XCTAssertNil(e.autocorrection(for: "hsllo", language: .dutch))
        XCTAssertEqual(e.lexicon.predictions(after: "oh"), ["hsllo"])

        e.lexicon.forget("hsllo")
        XCTAssertEqual(e.lexicon.taughtWords, [])
        XCTAssertEqual(e.autocorrection(for: "hsllo", language: .dutch), "hallo")
        XCTAssertEqual(e.lexicon.predictions(after: "oh"), [])
        XCTAssertEqual(e.lexicon.completions(prefix: "hsl"), [])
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

    /// The two grammar switches are gone. What an older version left behind must not be passed on,
    /// or keep the app and the keyboard rewriting the shared file.
    func testRemovedSettingsAreForgotten() {
        let file = SettingsFile(container: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        file.save([KeyboardSettings.Key.stamps: ["grammar": 5.0, KeyboardSettings.Key.numberRow: 6.0], "grammar": false, KeyboardSettings.Key.numberRow: true])
        let settings = KeyboardSettings(defaults: UserDefaults(suiteName: "old-\(UUID().uuidString)")!)
        settings.defaults.set(["grammar": 9.0], forKey: KeyboardSettings.Key.stamps)
        settings.sync(with: file)
        XCTAssertTrue(settings.numberRow)
        XCTAssertEqual(Array(settings.stamps.keys), [KeyboardSettings.Key.numberRow])
        XCTAssertNil(file.load()?["grammar"])
    }
}
