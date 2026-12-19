import XCTest
@testable import KeyboardCore

/// Tiny dictionary standing in for UITextChecker.
final class MockSpell: SpellProvider {
    var words: [KeyboardLanguage: [String]]
    init(_ words: [KeyboardLanguage: [String]]) { self.words = words }

    func isKnown(_ word: String, language: KeyboardLanguage) -> Bool {
        words[language, default: []].contains { $0 == word || $0 == word.lowercased() }
    }
    func guesses(for word: String, language: KeyboardLanguage) -> [String] {
        let p = KeyProximity(style: language.layoutStyle)
        return words[language, default: []]
            .filter { TypoModel.distance(word, $0, proximity: p) <= 2.5 }
            .sorted { $0 < $1 }
    }
    func completions(for prefix: String, language: KeyboardLanguage) -> [String] {
        words[language, default: []].filter { $0.count > prefix.count && $0.hasPrefix(prefix.lowercased()) }
    }
}

final class TextContextTests: XCTestCase {
    func testCurrentAndPreviousWord() {
        let ctx = TextContext(textBeforeCursor: "Ik ga naar hu")
        XCTAssertEqual(ctx.currentWord, "hu")
        XCTAssertEqual(ctx.previousWord, "naar")
        XCTAssertFalse(ctx.isSentenceStart)
    }

    func testSentenceStart() {
        XCTAssertTrue(TextContext(textBeforeCursor: "").isSentenceStart)
        XCTAssertTrue(TextContext(textBeforeCursor: "Klaar. ").isSentenceStart)
        XCTAssertTrue(TextContext(textBeforeCursor: "Klaar!\n").isSentenceStart)
        XCTAssertFalse(TextContext(textBeforeCursor: "versie 3.").isSentenceStart)
        XCTAssertFalse(TextContext(textBeforeCursor: "Hallo, ").isSentenceStart)
    }

    func testPreviousWordResetsAfterPunctuation() {
        XCTAssertNil(TextContext(textBeforeCursor: "Klaar. Da").previousWord)
    }

    func testDutchApostropheWord() {
        XCTAssertEqual(TextContext(textBeforeCursor: "'s").currentWord, "'s")
        XCTAssertEqual(TextContext(textBeforeCursor: "zei 'hallo").currentWord, "hallo")
    }
}

final class TypoModelTests: XCTestCase {
    let p = KeyProximity(style: .qwerty)

    func testNeighbouringKeysAreCheap() {
        // 'w' sits next to 'e'; 'p' is on the other side.
        XCTAssertLessThan(TypoModel.distance("hwllo", "hello", proximity: p),
                          TypoModel.distance("hpllo", "hello", proximity: p))
    }

    func testAccentsAreNearlyFree() {
        XCTAssertEqual(TypoModel.distance("cafe", "café", proximity: p), 0.1, accuracy: 0.001)
    }

    func testMissingApostrophe() {
        XCTAssertLessThan(TypoModel.distance("dont", "don't", proximity: p), 0.2)
    }

    func testTransposition() {
        XCTAssertEqual(TypoModel.distance("teh", "the", proximity: p), 0.6, accuracy: 0.001)
    }
}

final class SuggestionEngineTests: XCTestCase {
    func makeEngine() -> SuggestionEngine {
        let spell = MockSpell([
            .dutch: ["hallo", "hoe", "gaat", "het", "met", "jou", "huis", "huizen", "huiswerk", "fiets", "morgen"],
            .english: ["hello", "help", "world", "the", "house", "how"],
            .german: ["Hund", "Haus", "hat"]
        ])
        return SuggestionEngine(spell: spell, lexicon: UserLexicon())
    }

    func testAutocorrectsTypo() {
        let engine = makeEngine()
        XCTAssertEqual(engine.autocorrection(for: "hsllo", language: .dutch), "hallo")
        XCTAssertEqual(engine.autocorrection(for: "Hsllo", language: .dutch), "Hallo")
    }

    func testKeepsKnownWords() {
        XCTAssertNil(makeEngine().autocorrection(for: "fiets", language: .dutch))
    }

    func testDoesNotTouchAcronymsOrNumbers() {
        let engine = makeEngine()
        XCTAssertNil(engine.autocorrection(for: "HSLLO", language: .dutch))
        XCTAssertNil(engine.autocorrection(for: "h4llo", language: .dutch))
    }

    func testQuickFixes() {
        let engine = makeEngine()
        XCTAssertEqual(engine.autocorrection(for: "i", language: .english), "I")
        XCTAssertEqual(engine.autocorrection(for: "dont", language: .english), "don't")
        XCTAssertEqual(engine.autocorrection(for: "savonds", language: .dutch), "'s avonds")
    }

    func testGermanNounCapitalisation() {
        XCTAssertEqual(makeEngine().autocorrection(for: "hund", language: .german), "Hund")
    }

    func testLearnedWordIsNotCorrected() {
        let engine = makeEngine()
        engine.lexicon.learn("hsllo")
        XCTAssertNil(engine.autocorrection(for: "hsllo", language: .dutch))
    }

    func testSlotsWithCorrection() {
        let result = makeEngine().suggestions(for: TextContext(textBeforeCursor: "hsllo"), language: .dutch, autocorrect: true)
        XCTAssertEqual(result.autocorrection, "hallo")
        XCTAssertEqual(result.slots[0]?.text, "hsllo")
        XCTAssertEqual(result.slots[0]?.kind, .literal)
        XCTAssertEqual(result.slots[1]?.text, "hallo")
        XCTAssertTrue(result.slots[1]?.isPrimary ?? false)
    }

    func testCompletions() {
        let result = makeEngine().suggestions(for: TextContext(textBeforeCursor: "hui"), language: .dutch, autocorrect: true)
        let texts = result.slots.compactMap { $0?.text }
        XCTAssertTrue(texts.contains("huis"))
    }

    func testEmojiSuggestion() {
        let result = makeEngine().suggestions(for: TextContext(textBeforeCursor: "fiets"), language: .dutch, autocorrect: true)
        XCTAssertEqual(result.slots[2]?.text, "🚲")
    }

    func testPredictionsFromLearnedBigrams() {
        let engine = makeEngine()
        for _ in 0..<3 { engine.lexicon.record(word: "morgen", previous: "tot") }
        let result = engine.suggestions(for: TextContext(textBeforeCursor: "Oké tot "), language: .dutch, autocorrect: true)
        XCTAssertEqual(result.slots[1]?.text, "morgen")
    }

    func testSentenceStartPredictionsAreCapitalised() {
        let result = makeEngine().suggestions(for: TextContext(textBeforeCursor: ""), language: .dutch, autocorrect: true)
        XCTAssertEqual(result.slots[1]?.text, "Ik")
    }
}

final class GrammarTests: XCTestCase {
    let g = GrammarChecker()

    func testDutchIkWordt() {
        let fix = g.check("Ik wordt", language: .dutch)
        XCTAssertEqual(fix?.original, "Ik wordt")
        XCTAssertEqual(fix?.replacement, "Ik word")
    }

    func testDutchHijWord() {
        XCTAssertEqual(g.check("jij word", language: .dutch)?.replacement, "jij wordt")
        XCTAssertEqual(g.check("Morgen hij word ziek", language: .dutch)?.replacement, "hij wordt ziek")
        XCTAssertNil(g.check("Dat vind ik", language: .dutch)) // fronted object: correct
        XCTAssertNil(g.check("hij word", language: .dutch))    // wait for the next word
        XCTAssertNil(g.check("hij wordt", language: .dutch))
        XCTAssertNil(g.check("ik word", language: .dutch))
    }

    func testDutchInversion() {
        XCTAssertEqual(g.check("Wordt jij", language: .dutch)?.replacement, "Word jij")
        XCTAssertNil(g.check("Wordt je", language: .dutch)) // "Wordt je auto..." is correct
    }

    func testDutchParticiple() {
        XCTAssertEqual(g.check("het is gebeurt", language: .dutch)?.replacement, "gebeurd")
    }

    func testDutchComparative() {
        XCTAssertEqual(g.check("hij is groter als", language: .dutch)?.replacement, "dan")
    }

    func testDutchHun() {
        XCTAssertEqual(g.check("Hun hebben", language: .dutch)?.replacement, "Zij hebben")
        XCTAssertNil(g.check("met hun hebben", language: .dutch))
    }

    func testEnglishArticles() {
        XCTAssertEqual(g.check("I ate a apple", language: .english)?.replacement, "an apple")
        XCTAssertEqual(g.check("an car", language: .english)?.replacement, "a car")
        XCTAssertNil(g.check("a university", language: .english))
        XCTAssertNil(g.check("an hour", language: .english))
    }

    func testEnglishCouldOf() {
        XCTAssertEqual(g.check("you could of", language: .english)?.replacement, "could have")
    }

    func testRepeatedWord() {
        XCTAssertEqual(g.check("ik ga naar de de", language: .dutch)?.replacement, "de")
        XCTAssertNil(g.check("ik weet dat dat", language: .dutch))
    }

    func testClauseBoundaryBlocksRules() {
        XCTAssertNil(g.check("de, de", language: .dutch))
    }

    func testGerman() {
        XCTAssertEqual(g.check("ihr seit", language: .german)?.replacement, "seid")
        XCTAssertEqual(g.check("größer wie", language: .german)?.replacement, "als")
    }

    func testFrenchElision() {
        XCTAssertEqual(g.check("je ai", language: .french)?.replacement, "j'ai")
        XCTAssertEqual(g.check("si il", language: .french)?.replacement, "s'il")
        XCTAssertNil(g.check("si elle", language: .french))
    }
}

final class LayoutTests: XCTestCase {
    func testRowsAddUpToTenUnits() {
        for language in KeyboardLanguage.allCases {
            for page in [KeyboardPage.letters, .numbers, .symbols] {
                for globe in [true, false] {
                    let layout = LayoutBuilder.build(language: language, page: page, numberRow: true, showGlobe: globe)
                    for row in layout.rows where row.keys.count > 9 || !row.keys.allSatisfy(\.isCharacter) {
                        XCTAssertEqual(row.totalWidth, 10, accuracy: 0.001, "\(language) \(page) \(row.keys.map(\.action))")
                    }
                }
            }
        }
    }

    func testNumberRowIsOptional() {
        XCTAssertEqual(LayoutBuilder.build(language: .dutch, page: .letters, numberRow: false, showGlobe: false).rows.count, 4)
        XCTAssertEqual(LayoutBuilder.build(language: .dutch, page: .letters, numberRow: true, showGlobe: false).rows.count, 5)
    }

    func testBottomRowHasNoPeriodKey() {
        let layout = LayoutBuilder.build(language: .dutch, page: .letters, numberRow: false, showGlobe: false)
        XCTAssertFalse(layout.rows.last!.keys.contains { $0.action == .character(".") })
        XCTAssertEqual(layout.rows.last!.keys.first { $0.action == .space }?.width, 5.5)
    }

    func testLanguagesHaveTheirOwnLayout() {
        let fr = LayoutBuilder.build(language: .french, page: .letters, numberRow: false, showGlobe: false)
        XCTAssertEqual(fr.rows[0].keys.first?.action, .character("a"))
        let de = LayoutBuilder.build(language: .german, page: .letters, numberRow: false, showGlobe: false)
        XCTAssertEqual(de.rows[0].keys[5].action, .character("z"))
    }
}

final class LexiconTests: XCTestCase {
    func testImplicitLearning() {
        let lex = UserLexicon()
        XCTAssertFalse(lex.isLearned("brb"))
        for _ in 0..<UserLexicon.implicitLearnThreshold { lex.record(word: "brb", previous: nil) }
        XCTAssertTrue(lex.isLearned("brb"))
    }

    func testPersistence() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathComponent("lex.json")
        let a = UserLexicon(storageURL: url)
        a.learn("Fietsenmaker")
        a.save()
        XCTAssertTrue(UserLexicon(storageURL: url).isLearned("fietsenmaker"))
    }

    func testSettingsSyncThroughOwnFileNewestWins() {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let file = SettingsFile(container: dir)
        XCTAssertTrue(file.url.path.hasSuffix("nl.correct.keyboard/settings.plist"))

        let app = KeyboardSettings(defaults: UserDefaults(suiteName: "app-\(UUID().uuidString)")!)
        let keyboard = KeyboardSettings(defaults: UserDefaults(suiteName: "kb-\(UUID().uuidString)")!)

        keyboard.numberRow = false
        Thread.sleep(forTimeInterval: 0.01)
        app.numberRow = true                       // the app changed last
        app.sync(with: file, heartbeat: KeyboardSettings.Key.appSeenAt)
        let seen = keyboard.sync(with: file, heartbeat: KeyboardSettings.Key.keyboardSeenAt)
        XCTAssertTrue(keyboard.numberRow)
        XCTAssertNotNil(seen[KeyboardSettings.Key.appSeenAt])

        Thread.sleep(forTimeInterval: 0.01)
        keyboard.barMode = .hidden                 // now the keyboard changed last
        keyboard.sync(with: file, heartbeat: KeyboardSettings.Key.keyboardSeenAt)
        let fromFile = app.sync(with: file, heartbeat: KeyboardSettings.Key.appSeenAt)
        XCTAssertEqual(app.barMode, .hidden)
        XCTAssertTrue(app.numberRow)
        XCTAssertNotNil(fromFile[KeyboardSettings.Key.keyboardSeenAt])

        // Only our own folder exists in the container.
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: dir.path), ["nl.correct.keyboard"])
    }

    func testAppGroupFromProvisioningProfile() {
        let profile = Data(("garbage\u{0}\u{1}<?xml version=\"1.0\" encoding=\"UTF-8\"?><plist version=\"1.0\"><dict>"
            + "<key>Entitlements</key><dict><key>com.apple.security.application-groups</key>"
            + "<array><string>group.com.signer.shared</string></array></dict></dict></plist>\u{0}trailer").utf8)
        XCTAssertEqual(AppGroup.groups(inProfile: profile), ["group.com.signer.shared"])
        XCTAssertEqual(AppGroup.groups(inProfile: Data("nothing".utf8)), [])
    }

    func testSettingsLanguageCycle() {
        let defaults = UserDefaults(suiteName: "test-\(UUID().uuidString)")!
        let s = KeyboardSettings(defaults: defaults)
        s.languages = [.dutch, .english, .french]
        XCTAssertEqual(s.language(after: .french), .dutch)
        XCTAssertEqual(s.language(after: .dutch, forward: false), .french)
    }
}
