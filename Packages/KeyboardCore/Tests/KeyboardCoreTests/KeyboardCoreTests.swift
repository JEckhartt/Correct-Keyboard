import XCTest
#if canImport(CoreGraphics)
import CoreGraphics
#endif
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
        XCTAssertEqual(TypoModel.distance("teh", "the", proximity: p), 0.5, accuracy: 0.001)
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

    /// Primary means "space puts this down". Space never inserts a predicted next word.
    func testPredictionsAreNotMarkedAsWhatSpaceCommits() {
        let result = makeEngine().suggestions(for: TextContext(textBeforeCursor: ""), language: .dutch, autocorrect: true)
        XCTAssertEqual(result.slots[1]?.text, "Ik")
        XCTAssertFalse(result.slots.contains { $0?.isPrimary == true })
    }

    func testSentenceStartPredictionsAreCapitalised() {
        let result = makeEngine().suggestions(for: TextContext(textBeforeCursor: ""), language: .dutch, autocorrect: true)
        XCTAssertEqual(result.slots[1]?.text, "Ik")
    }
}

final class GrammarTests: XCTestCase {
    let g = GrammarChecker()

    /// The text after applying whatever the checker finds at the end of it.
    private func fixed(_ text: String, separator: String = " ") -> String? {
        g.check(text, separator: separator, language: .dutch).map { text.dropLast($0.original.count) + $0.replacement }
    }

    func testDutchIkWordt() {
        XCTAssertEqual(fixed("Ik wordt"), "Ik word")
        XCTAssertNil(fixed("ik word"))
    }

    func testDutchHijWord() {
        XCTAssertEqual(fixed("jij word"), "jij wordt")
        XCTAssertEqual(fixed("hij word"), "hij wordt")
        XCTAssertEqual(fixed("Ik denk dat zij word gebeld"), "Ik denk dat zij wordt gebeld")
        XCTAssertNil(fixed("als ik ze vind dan"))                           // "ik" governs it
        XCTAssertEqual(fixed("dat word ziek"), "dat wordt ziek")
        XCTAssertNil(fixed("Dat vind ik"))                                  // fronted object: correct
        XCTAssertNil(fixed("dat vind"))                                     // wait for the next word
        XCTAssertNil(fixed("hij wordt"))
    }

    func testDutchInversion() {
        XCTAssertEqual(fixed("Wordt jij"), "Word jij")
        XCTAssertNil(fixed("Wordt je"))                                     // "Wordt je auto..." is correct
        XCTAssertEqual(fixed("Wat vindt je ervan"), "Wat vind je ervan")
        XCTAssertNil(fixed("Wat vindt je moeder"))
        XCTAssertNil(fixed("Wat weerhoudt je ervan"))
    }

    func testDutchParticiple() {
        XCTAssertEqual(fixed("het is gebeurt"), "het is gebeurd")
        XCTAssertNil(fixed("Zijn moeder vertelt"))                          // his mother, not "are told"
    }

    func testDutchComparative() {
        XCTAssertEqual(fixed("hij is groter als"), "hij is groter dan")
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

    private func tempContainer() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    }

    private func freshSettings(_ name: String) -> KeyboardSettings {
        KeyboardSettings(defaults: UserDefaults(suiteName: "\(name)-\(UUID().uuidString)")!)
    }

    func testSettingsSyncThroughOwnFileNewestWins() throws {
        let dir = tempContainer()
        let file = SettingsFile(container: dir)
        XCTAssertTrue(file.url.path.hasSuffix("nl.correct.keyboard/settings.plist"))

        let app = freshSettings("app")
        let keyboard = freshSettings("kb")
        app.sync(with: file, heartbeat: KeyboardSettings.Key.appSeenAt)
        keyboard.sync(with: file, heartbeat: KeyboardSettings.Key.keyboardSeenAt)

        keyboard.numberRow = false
        Thread.sleep(forTimeInterval: 0.01)
        app.numberRow = true                       // the app changed last
        app.sync(with: file, heartbeat: KeyboardSettings.Key.appSeenAt)
        let seen = keyboard.sync(with: file, heartbeat: KeyboardSettings.Key.keyboardSeenAt)
        XCTAssertTrue(keyboard.numberRow)
        XCTAssertNotNil(seen[KeyboardSettings.Key.appSeenAt])

        Thread.sleep(forTimeInterval: 0.01)
        keyboard.barMode = .hidden                 // now the keyboard changed something else
        keyboard.sync(with: file, heartbeat: KeyboardSettings.Key.keyboardSeenAt)
        let fromFile = app.sync(with: file, heartbeat: KeyboardSettings.Key.appSeenAt)
        XCTAssertEqual(app.barMode, .hidden)
        XCTAssertTrue(app.numberRow)
        XCTAssertNotNil(fromFile[KeyboardSettings.Key.keyboardSeenAt])

        // Only our own folder exists in the container.
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: dir.path), ["nl.correct.keyboard"])
    }

    /// The app's @AppStorage writes straight into UserDefaults, without our setters.
    func testDirectWritesAreStampedAndSynced() {
        let file = SettingsFile(container: tempContainer())
        let app = freshSettings("app")
        let keyboard = freshSettings("kb")
        app.sync(with: file)
        keyboard.sync(with: file)

        app.defaults.set(true, forKey: KeyboardSettings.Key.numberRow)
        app.defaults.set("nl,de", forKey: KeyboardSettings.Key.languages)
        app.sync(with: file, heartbeat: KeyboardSettings.Key.appSeenAt)
        keyboard.sync(with: file, heartbeat: KeyboardSettings.Key.keyboardSeenAt)
        XCTAssertTrue(keyboard.numberRow)
        XCTAssertEqual(keyboard.languages, [.dutch, .german])
    }

    /// Each side changing a different setting must not undo the other's change.
    func testChangesOnBothSidesMergePerSetting() {
        let file = SettingsFile(container: tempContainer())
        let app = freshSettings("app")
        let keyboard = freshSettings("kb")
        app.sync(with: file)
        keyboard.sync(with: file)

        keyboard.autocorrect = false               // changed in the keyboard, not yet synced
        Thread.sleep(forTimeInterval: 0.01)
        app.numberRow = true                       // changed later in the app
        app.sync(with: file)
        keyboard.sync(with: file)
        app.sync(with: file)

        for side in [app, keyboard] {
            XCTAssertFalse(side.autocorrect)
            XCTAssertTrue(side.numberRow)
        }
    }

    /// Syncing over and over without changes must not make either side "newer".
    func testRepeatedSyncsDoNotStampAnything() {
        let file = SettingsFile(container: tempContainer())
        let app = freshSettings("app")
        let keyboard = freshSettings("kb")
        app.numberRow = true
        for _ in 0..<3 {
            app.sync(with: file)
            keyboard.sync(with: file)
        }
        let stamps = app.stamps
        Thread.sleep(forTimeInterval: 0.01)
        app.sync(with: file)
        keyboard.sync(with: file)
        XCTAssertEqual(app.stamps, stamps)
        XCTAssertEqual(keyboard.stamps, stamps)
    }

    /// An update adds a new setting: its default must not pass for a change the user just made.
    func testNewlyAddedSettingDoesNotOverwriteTheUsersChoice() {
        let file = SettingsFile(container: tempContainer())
        let app = freshSettings("app")
        let keyboard = freshSettings("kb")
        // Both sides synced before the update, when hapticStrength did not exist yet.
        for side in [app, keyboard] {
            side.sync(with: file)
            var baseline = side.defaults.dictionary(forKey: "syncBaseline")!
            baseline[KeyboardSettings.Key.hapticStrength] = nil
            side.defaults.set(baseline, forKey: "syncBaseline")
        }
        app.sync(with: file)
        app.hapticStrength = .strong
        app.sync(with: file)
        Thread.sleep(forTimeInterval: 0.01)
        keyboard.sync(with: file)                  // the updated keyboard opens for the first time
        app.sync(with: file)
        XCTAssertEqual(keyboard.hapticStrength, .strong)
        XCTAssertEqual(app.hapticStrength, .strong)
    }

    /// App and keyboard signed with different group lists: writing to every reachable group still meets.
    func testSyncAcrossSeveralGroups() {
        let shared = tempContainer()
        let onlyApp = tempContainer()
        let app = freshSettings("app")
        let keyboard = freshSettings("kb")
        app.barMode = .hidden
        app.sync(with: [SettingsFile(container: onlyApp), SettingsFile(container: shared)])
        keyboard.sync(with: [SettingsFile(container: shared)])
        XCTAssertEqual(keyboard.barMode, .hidden)
    }

    /// Files written by the previous version (one modifiedAt for everything) are still understood.
    func testReadsLegacyFile() {
        let file = SettingsFile(container: tempContainer())
        file.save([KeyboardSettings.Key.modifiedAt: Date().timeIntervalSince1970,
                   KeyboardSettings.Key.numberRow: true])
        let keyboard = freshSettings("kb")
        keyboard.sync(with: file)
        XCTAssertTrue(keyboard.numberRow)
    }

    func testSharedSettingsKeepsOnlyReachableGroups() {
        let dir = tempContainer()
        let shared = SharedSettings(candidates: ["group.a", "group.b"]) { $0 == "group.b" ? dir : nil }
        XCTAssertEqual(shared.places.map(\.group), ["group.b"])
        XCTAssertEqual(shared.readableGroups, [])
        freshSettings("x").sync(with: shared.files)
        XCTAssertEqual(shared.readableGroups, ["group.b"])
    }

    func testAppGroupFromCodeSignature() {
        // Our own string literals come first in a real binary, in any order.
        let entitlements = "<?xml version=\"1.0\" encoding=\"UTF-8\"?><plist version=\"1.0\"><dict>"
            + "<key>application-identifier</key><string>ABC.nl.correct.app</string>"
            + "<key>com.apple.security.application-groups</key>"
            + "<array><string>group.krava.one</string><string>group.krava.two</string></array></dict></plist>"
        let binary = Data(("\u{0}</plist>\u{0}<?xml\u{0}junk" + "\u{0}\u{1}\u{2}" + entitlements + "\u{0}").utf8)
        XCTAssertEqual(AppGroup.groups(inExecutable: binary), ["group.krava.one", "group.krava.two"])
        XCTAssertEqual(AppGroup.groups(inExecutable: Data("unsigned".utf8)), [])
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

final class KeyPreviewTests: XCTestCase {
    private let bounds = CGRect(x: 0, y: 0, width: 390, height: 217)

    func testSitsRightAboveTheKeyAndIsWider() throws {
        let key = CGRect(x: 180, y: 115, width: 36, height: 47)
        let frame = try XCTUnwrap(KeyPreview.frame(above: key, in: bounds, top: -30))
        XCTAssertLessThanOrEqual(frame.maxY, key.minY)
        XCTAssertEqual(frame.midX, key.midX, accuracy: 0.01)
        XCTAssertGreaterThan(frame.width, key.width)
    }

    func testStaysInsideTheKeyboardAtTheEdges() throws {
        for x in [CGFloat(2), 352] {
            let frame = try XCTUnwrap(KeyPreview.frame(above: CGRect(x: x, y: 62, width: 36, height: 47), in: bounds, top: -30))
            XCTAssertGreaterThanOrEqual(frame.minX, 0)
            XCTAssertLessThanOrEqual(frame.maxX, bounds.maxX)
        }
    }

    /// iOS clips everything above the keyboard's own top edge.
    func testTopRowUsesTheSuggestionStripAndNothingAboveIt() throws {
        let topKey = CGRect(x: 100, y: 6, width: 36, height: 47)
        let frame = try XCTUnwrap(KeyPreview.frame(above: topKey, in: bounds, top: -30))
        XCTAssertGreaterThanOrEqual(frame.minY, -30)
        XCTAssertNil(KeyPreview.frame(above: topKey, in: bounds, top: 0), "No room without the strip")
    }
}
