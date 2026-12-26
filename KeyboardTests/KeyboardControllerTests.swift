import UIKit
import XCTest
import KeyboardCore

/// A text field as the keyboard sees it.
final class MockProxy: NSObject, UITextDocumentProxy {
    /// Everything before the cursor.
    var text = ""
    var after = ""
    var selectedText: String?

    var documentContextBeforeInput: String? { text.isEmpty ? nil : text }
    var documentContextAfterInput: String? { after.isEmpty ? nil : after }
    var documentInputMode: UITextInputMode? { nil }
    var documentIdentifier = UUID()
    var hasText: Bool { !text.isEmpty }

    func insertText(_ string: String) {
        selectedText = nil
        text += string
    }

    func deleteBackward() {
        if selectedText != nil { selectedText = nil } else if !text.isEmpty { text.removeLast() }
    }

    /// Counts UTF-16 units, like iOS.
    func adjustTextPosition(byCharacterOffset offset: Int) {
        let all = Array((text + after).utf16)
        let cursor = min(max(text.utf16.count + offset, 0), all.count)
        text = String(decoding: all[..<cursor], as: UTF16.self)
        after = String(decoding: all[cursor...], as: UTF16.self)
    }

    func setMarkedText(_ markedText: String, selectedRange: NSRange) {}
    func unmarkText() {}

    var autocapitalizationType: UITextAutocapitalizationType = .sentences
    var autocorrectionType: UITextAutocorrectionType = .default
    var spellCheckingType: UITextSpellCheckingType = .default
    var keyboardType: UIKeyboardType = .default
    var keyboardAppearance: UIKeyboardAppearance = .default
    var returnKeyType: UIReturnKeyType = .default
}

/// A finger at a fixed spot.
final class FakeTouch: UITouch {
    var point: CGPoint
    init(_ point: CGPoint) { self.point = point; super.init() }
    override func location(in view: UIView?) -> CGPoint { point }
    override var timestamp: TimeInterval { 0 }
}

/// Drives the real keyboard controller: types, flips settings in its panel, and syncs with
/// an "app" through a settings file, exactly as on a phone (minus the phone).
final class KeyboardControllerTests: XCTestCase {
    private var defaults: UserDefaults!
    private var container: URL!
    private var scratch: URL!
    private var proxy: MockProxy!

    override func setUp() {
        super.setUp()
        defaults = UserDefaults(suiteName: "kbtest-\(UUID().uuidString)")!
        KeyboardViewController.settingsStore = defaults
        container = FileManager.default.temporaryDirectory.appendingPathComponent("group-\(UUID().uuidString)")
        scratch = FileManager.default.temporaryDirectory.appendingPathComponent("kb-\(UUID().uuidString)")
        proxy = MockProxy()
    }

    // MARK: Helpers

    /// Settings as the user left them before the keyboard opened.
    private func preset(_ configure: (KeyboardSettings) -> Void) {
        configure(KeyboardSettings(defaults: defaults))
    }

    private func makeKeyboard(fullAccess: Bool = true) -> KeyboardViewController {
        let vc = KeyboardViewController()
        vc.proxyOverride = proxy
        let container = self.container!
        vc.sharedOverride = SharedSettings(candidates: ["group.test"]) { _ in container }
        vc.lexiconURLOverride = scratch.appendingPathComponent("lexicon.json")
        vc.fullAccessOverride = fullAccess
        vc.loadViewIfNeeded()
        vc.view.frame = CGRect(x: 0, y: 0, width: 390, height: 300)
        vc.testLoadWords()
        vc.viewWillAppear(false)
        vc.view.layoutIfNeeded()
        return vc
    }

    private func type(_ text: String, in vc: KeyboardViewController) {
        for ch in text {
            switch ch {
            case " ": vc.keysView(vc.testKeysView, didTrigger: .space)
            case "\n": vc.keysView(vc.testKeysView, didTrigger: .returnKey)
            default: vc.keysView(vc.testKeysView, didTrigger: .character(String(ch).lowercased()))
            }
        }
    }

    private func backspace(_ vc: KeyboardViewController) {
        vc.keysView(vc.testKeysView, didTrigger: .backspace)
    }

    private func views<T: UIView>(_ type: T.Type, in root: UIView) -> [T] {
        root.subviews.flatMap { sub -> [T] in ((sub as? T).map { [$0] } ?? []) + views(type, in: sub) }
    }

    private func panelSwitch(_ label: String, in vc: KeyboardViewController) throws -> UISwitch {
        try XCTUnwrap(views(UISwitch.self, in: vc.testSettingsPanel).first { $0.accessibilityLabel == label },
                      "No switch '\(label)' in the settings panel")
    }

    private func flip(_ label: String, in vc: KeyboardViewController) throws {
        let control = try panelSwitch(label, in: vc)
        control.isOn.toggle()
        control.sendActions(for: .valueChanged)
    }

    private func tapDone(_ vc: KeyboardViewController) throws {
        let done = try XCTUnwrap(views(UIButton.self, in: vc.testSettingsPanel).first { $0.title(for: .normal) == "Klaar" })
        done.sendActions(for: .touchUpInside)
    }

    private var appFile: SettingsFile { SettingsFile(container: container) }

    // MARK: Typing

    func testAutocapitalizesAndAutocorrects() {
        preset { $0.languages = [.english] }
        let vc = makeKeyboard()
        type("dont ", in: vc)
        XCTAssertEqual(proxy.text, "Don't ")
    }

    func testBackspaceUndoesTheCorrection() {
        preset { $0.languages = [.english] }
        let vc = makeKeyboard()
        type("dont ", in: vc)
        backspace(vc)
        XCTAssertEqual(proxy.text, "Dont")
    }

    func testAutocorrectOffLeavesWordsAlone() {
        preset {
            $0.languages = [.english]
            $0.autocorrect = false
        }
        let vc = makeKeyboard()
        type("dont ", in: vc)
        XCTAssertEqual(proxy.text, "Dont ")
    }

    func testAutoCapitalizeSetting() {
        preset { $0.languages = [.english] }
        type("hello", in: makeKeyboard())
        XCTAssertEqual(proxy.text, "Hello")

        proxy.text = ""
        preset { $0.autoCapitalize = false }
        type("hello", in: makeKeyboard())
        XCTAssertEqual(proxy.text, "hello")
    }

    func testDoubleSpacePeriodSetting() {
        preset { $0.languages = [.english] }
        type("hello  ", in: makeKeyboard())
        XCTAssertEqual(proxy.text, "Hello. ")

        proxy.text = ""
        preset { $0.doubleSpacePeriod = false }
        type("hello  ", in: makeKeyboard())
        XCTAssertEqual(proxy.text, "Hello  ")
    }

    func testCertainVerbEndingsAreCorrectedWhileTyping() {
        preset { $0.languages = [.dutch] }
        for (typed, expected) in [
            ("ik vindt ", "Ik vind "), ("hij word ", "Hij wordt "), ("het is gebeurt ", "Het is gebeurd "),
            ("dat word lastig ", "Dat wordt lastig "), ("wat is er gebeurdt ", "Wat is er gebeurd "), ("ik heb gewerkd ", "Ik heb gewerkt ")
        ] {
            proxy.text = ""
            type(typed, in: makeKeyboard())
            XCTAssertEqual(proxy.text, expected)
        }
    }

    func testBackspaceUndoesAVerbEndingAndKeepsIt() {
        preset { $0.languages = [.dutch] }
        let vc = makeKeyboard()
        type("ik vindt ", in: vc)
        backspace(vc)
        XCTAssertEqual(proxy.text, "Ik vindt")
        type(" ", in: vc)
        XCTAssertEqual(proxy.text, "Ik vindt ", "The user insisted")
    }

    func testVerbEndingsFollowTheAutocorrectSwitch() {
        preset {
            $0.languages = [.dutch]
            $0.autocorrect = false
        }
        type("ik wordt ", in: makeKeyboard())
        XCTAssertEqual(proxy.text, "Ik wordt ")
    }

    func testDoubtfulVerbEndingsAreLeftAlone() {
        preset { $0.languages = [.dutch] }
        let vc = makeKeyboard()
        type("tom vind schaken ", in: vc)
        XCTAssertEqual(proxy.text, "Tom vind schaken ")
    }

    func testGrammarSwitchesAreGone() {
        let vc = makeKeyboard()
        vc.keysViewOpenSettings(vc.testKeysView)
        let labels = views(UISwitch.self, in: vc.testSettingsPanel).compactMap(\.accessibilityLabel)
        XCTAssertFalse(labels.isEmpty)
        XCTAssertFalse(labels.contains { $0.lowercased().contains("gramm") }, "\(labels)")
    }

    // MARK: Language

    func testDutchOnTheEnglishKeyboardSurvivesAndSwitches() {
        preset {
            $0.languages = [.english, .dutch]
            $0.currentLanguage = .english
        }
        let vc = makeKeyboard()
        type("ik ga met de trein naar mijn moeder want zij word zestig ", in: vc)
        XCTAssertEqual(proxy.text, "Ik ga met de trein naar mijn moeder want zij wordt zestig ")
        XCTAssertEqual(vc.testLanguage, .dutch)
        XCTAssertTrue(vc.testSpaceTitle.contains("Nederlands"))
    }

    func testLanguageStaysPutWhenAskedTo() {
        preset {
            $0.languages = [.english, .dutch]
            $0.currentLanguage = .english
            $0.autoLanguage = false
        }
        let vc = makeKeyboard()
        type("mijn moeder komt morgen ", in: vc)
        XCTAssertEqual(vc.testLanguage, .english)
        XCTAssertEqual(proxy.text, "Mijn moeder komt morgen ", "Words of another enabled language are left alone")
    }

    /// The layout must not change under the user's thumbs.
    func testAnotherLayoutIsFollowedWithoutMovingTheKeys() {
        preset {
            $0.languages = [.dutch, .french]
            $0.currentLanguage = .dutch
        }
        let vc = makeKeyboard()
        type("je suis avec mon ", in: vc)
        XCTAssertEqual(vc.testTypingLanguage, .french)
        XCTAssertEqual(vc.testLanguage, .dutch)
        XCTAssertEqual(vc.testLayout.rows[0].keys.first?.action, .character("q"))
    }

    // MARK: Editing in existing text

    func testSpaceInsideAWordDoesNotCorrectTheFirstHalf() {
        preset { $0.languages = [.english] }
        let vc = makeKeyboard()
        proxy.text = "It is im"
        proxy.after = "possible"
        type(" ", in: vc)
        XCTAssertEqual(proxy.text, "It is im ")
    }

    func testSuggestionReusesTheSpaceThatIsAlreadyThere() {
        preset { $0.languages = [.english] }
        let vc = makeKeyboard()
        proxy.text = "Say hel"
        proxy.after = " world"
        vc.suggestionStrip(SuggestionStripView(), didSelect: Suggestion(text: "hello", kind: .completion))
        XCTAssertEqual(proxy.text, "Say hello ")
        XCTAssertEqual(proxy.after, "world")
    }

    /// iOS may report the cursor move caused by our own typing.
    func testUndoStillWorksAfterASelectionCallback() {
        preset { $0.languages = [.english] }
        let vc = makeKeyboard()
        type("dont ", in: vc)
        vc.selectionDidChange(nil)
        backspace(vc)
        XCTAssertEqual(proxy.text, "Dont")
    }

    func testBackspaceWithASelectionOnlyRemovesTheSelection() {
        preset { $0.languages = [.english] }
        let vc = makeKeyboard()
        type("dont ", in: vc)
        proxy.selectedText = "world"
        backspace(vc)
        XCTAssertEqual(proxy.text, "Don't ")
        XCTAssertNil(proxy.selectedText)
    }

    func testCursorMovesOverWholeEmoji() {
        let vc = makeKeyboard()
        proxy.text = "a👍"
        vc.keysView(vc.testKeysView, moveCursorBy: -1)
        XCTAssertEqual(proxy.text, "a")
        XCTAssertEqual(proxy.after, "👍")
    }

    func testFrenchSpacingStaysOutOfLinksAndTimes() {
        preset {
            $0.languages = [.french]
            $0.autocorrect = false
        }
        let vc = makeKeyboard()
        for (before, mark, expected) in [("Bonjour", "!", "Bonjour\u{202F}!"), ("https", ":", "https:"), ("12", ":", "12:")] {
            proxy.text = before
            type(mark, in: vc)
            XCTAssertEqual(proxy.text, expected)
        }
    }

    func testKeysFollowTheFieldYouSwitchTo() {
        let vc = makeKeyboard()
        XCTAssertEqual(vc.testLayout.rows[0].keys.first?.action, .character("q"))
        proxy.keyboardType = .numberPad
        vc.textDidChange(nil)
        XCTAssertEqual(vc.testLayout.rows[0].keys.first?.action, .character("1"))
        proxy.keyboardType = .default
        vc.textDidChange(nil)
        XCTAssertEqual(vc.testLayout.rows[0].keys.first?.action, .character("q"))
    }

    // MARK: Layout settings

    func testNumberRowSetting() {
        let without = makeKeyboard()
        XCTAssertEqual(without.testLayout.rows.count, 4)

        preset { $0.numberRow = true }
        let with = makeKeyboard()
        XCTAssertEqual(with.testLayout.rows.count, 5)
        XCTAssertTrue(with.testLayout.rows[0].isNumberRow)
        XCTAssertGreaterThan(with.testHeight, without.testHeight)
    }

    func testBarModeSetting() {
        let compact = makeKeyboard()
        XCTAssertTrue(compact.testStripVisible)

        preset { $0.barMode = .hidden }
        let hidden = makeKeyboard()
        XCTAssertFalse(hidden.testStripVisible)
        XCTAssertLessThan(hidden.testHeight, compact.testHeight)
    }

    func testSuggestionsOffHidesTheStrip() {
        preset { $0.suggestions = false }
        XCTAssertFalse(makeKeyboard().testStripVisible)
    }

    func testLanguageSwitching() {
        preset {
            $0.languages = [.dutch, .english]
            $0.currentLanguage = .dutch
        }
        let vc = makeKeyboard()
        XCTAssertEqual(vc.testLanguage, .dutch)
        XCTAssertTrue(vc.testSpaceTitle.contains("Nederlands"))

        vc.keysView(vc.testKeysView, switchLanguageForward: true)
        XCTAssertEqual(vc.testLanguage, .english)
        XCTAssertTrue(vc.testSpaceTitle.contains("English"))
        XCTAssertEqual(KeyboardSettings(defaults: defaults).currentLanguage, .english, "Language choice is not remembered")
    }

    func testSingleLanguageHasPlainSpaceTitle() {
        preset { $0.languages = [.german] }
        let vc = makeKeyboard()
        XCTAssertEqual(vc.testLanguage, .german)
        XCTAssertEqual(vc.testSpaceTitle, "Deutsch")
        XCTAssertEqual(vc.testLayout.rows[0].keys.prefix(6).compactMap { key -> String? in
            if case .character(let c) = key.action { return c } else { return nil }
        }.joined(), "qwertz")
    }

    // MARK: The settings panel inside the keyboard

    func testEveryPanelSwitchChangesItsSetting() throws {
        let vc = makeKeyboard()
        vc.keysViewOpenSettings(vc.testKeysView)
        XCTAssertTrue(vc.testShowingSettings)

        let checks: [(String, (KeyboardSettings) -> Bool)] = [
            ("Autocorrectie", { $0.autocorrect }),
            ("Voorstellen", { $0.suggestions }),
            ("Taal zelf herkennen", { $0.autoLanguage }),
            ("Automatische hoofdletters", { $0.autoCapitalize }),
            ("Dubbele spatie = punt", { $0.doubleSpacePeriod }),
            ("Cijferrij", { $0.numberRow }),
            ("Haptiek", { $0.haptics }),
            ("Klikgeluid", { $0.sounds }),
            ("Deutsch", { $0.languages.contains(.german) })
        ]
        for (label, read) in checks {
            let before = read(vc.testSettings)
            XCTAssertEqual(try panelSwitch(label, in: vc).isOn, before, "Switch '\(label)' shows the wrong state")
            try flip(label, in: vc)
            XCTAssertNotEqual(read(vc.testSettings), before, "Switch '\(label)' did nothing")
            XCTAssertNotEqual(read(KeyboardSettings(defaults: defaults)), before, "Switch '\(label)' was not saved")
        }

        let bar = try XCTUnwrap(views(UISegmentedControl.self, in: vc.testSettingsPanel).first { $0.accessibilityLabel == "Voorstellenbalk" })
        bar.selectedSegmentIndex = 1
        bar.sendActions(for: .valueChanged)
        XCTAssertEqual(vc.testSettings.barMode, .hidden)
    }

    func testPanelChangesShowAfterClosing() throws {
        preset { $0.languages = [.english] }
        let vc = makeKeyboard()
        vc.keysViewOpenSettings(vc.testKeysView)
        try flip("Cijferrij", in: vc)
        try flip("Autocorrectie", in: vc)
        try tapDone(vc)

        XCTAssertFalse(vc.testShowingSettings)
        XCTAssertFalse(vc.testKeysView.isHidden)
        XCTAssertEqual(vc.testLayout.rows.count, 5)
        type("dont ", in: vc)
        XCTAssertEqual(proxy.text, "Dont ", "Autocorrect was switched off in the panel")

        // And they survive the keyboard being closed and opened again.
        let again = makeKeyboard()
        XCTAssertEqual(again.testLayout.rows.count, 5)
    }

    func testLearnedWordsCanBeSeenAndForgotten() throws {
        preset { $0.languages = [.english] }
        let vc = makeKeyboard()
        func rows() -> [UIButton] {
            views(UIButton.self, in: vc.testSettingsPanel).filter { $0.accessibilityLabel?.hasPrefix("Vergeet ") == true }
        }
        vc.keysViewOpenSettings(vc.testKeysView)
        XCTAssertEqual(rows().count, 0)
        try tapDone(vc)

        type("dont ", in: vc)
        backspace(vc)                              // "no, I mean dont"
        XCTAssertEqual(proxy.text, "Dont")
        vc.keysViewOpenSettings(vc.testKeysView)
        XCTAssertEqual(rows().map(\.accessibilityLabel), ["Vergeet dont"])

        rows()[0].sendActions(for: .touchUpInside)
        XCTAssertEqual(rows().count, 0)
        XCTAssertEqual(vc.testLexicon.taughtWords, [])
        try tapDone(vc)
        proxy.text = ""
        vc.textDidChange(nil)                      // iOS reports an emptied field, which brings back the capital
        type("dont ", in: vc)
        XCTAssertEqual(proxy.text, "Don't ", "Forgotten, so corrected again")
    }

    func testLastLanguageCannotBeSwitchedOff() throws {
        preset { $0.languages = [.dutch] }
        let vc = makeKeyboard()
        vc.keysViewOpenSettings(vc.testKeysView)
        try flip("Nederlands", in: vc)
        XCTAssertEqual(vc.testSettings.languages, [.dutch])
    }

    func testEmojiPanelGearOpensSettings() {
        let vc = makeKeyboard()
        vc.keysView(vc.testKeysView, didTrigger: .emoji)
        vc.emojiPanelDidTapSettings(EmojiPanelView())
        XCTAssertTrue(vc.testShowingSettings)
    }

    // MARK: Haptics and click sound

    private func recordFeedback(_ vc: KeyboardViewController) -> (haptics: () -> [(Feedback.Tap, HapticStrength)], clicks: () -> Int) {
        var haptics: [(Feedback.Tap, HapticStrength)] = []
        var clicks = 0
        vc.testFeedback.playHaptic = { haptics.append(($0, $1)) }
        vc.testFeedback.playClick = { clicks += 1 }
        return ({ haptics }, { clicks })
    }

    func testKeyPressTapsBackWithFullAccess() {
        let vc = makeKeyboard(fullAccess: true)
        let played = recordFeedback(vc)
        vc.keysView(vc.testKeysView, keyDown: .character("a"))
        vc.keysView(vc.testKeysView, keyDown: .backspace)
        XCTAssertEqual(played.haptics().map { $0.0 }, [.key, .function])
        XCTAssertEqual(played.haptics().map { $0.1 }, [.medium, .medium])
    }

    /// Apple: playing audio, "including keyboard clicks using the playInputClick method", needs open access.
    func testNoHapticsAndNoClicksWithoutFullAccess() {
        preset { $0.sounds = true }
        let vc = makeKeyboard(fullAccess: false)
        let played = recordFeedback(vc)
        vc.keysView(vc.testKeysView, keyDown: .character("a"))
        XCTAssertTrue(played.haptics().isEmpty)
        XCTAssertEqual(played.clicks(), 0)
    }

    func testHapticsOffSetting() {
        preset { $0.haptics = false }
        let vc = makeKeyboard(fullAccess: true)
        let played = recordFeedback(vc)
        vc.keysView(vc.testKeysView, keyDown: .character("a"))
        XCTAssertTrue(played.haptics().isEmpty)
        XCTAssertEqual(played.clicks(), 0)
    }

    func testStrengthFromThePanelIsFeltAtOnceAndUsedForKeys() throws {
        let vc = makeKeyboard(fullAccess: true)
        let played = recordFeedback(vc)
        vc.keysViewOpenSettings(vc.testKeysView)
        let strength = try XCTUnwrap(views(UISegmentedControl.self, in: vc.testSettingsPanel).first { $0.accessibilityLabel == "Sterkte" })
        XCTAssertEqual(strength.selectedSegmentIndex, 1)
        strength.selectedSegmentIndex = 2
        strength.sendActions(for: .valueChanged)
        XCTAssertEqual(vc.testSettings.hapticStrength, .strong)
        XCTAssertEqual(played.haptics().last?.1, .strong, "Changing the strength should give a sample tap")

        try tapDone(vc)
        vc.keysView(vc.testKeysView, keyDown: .character("a"))
        XCTAssertEqual(played.haptics().last?.1, .strong)
    }

    func testTurningHapticsOnGivesASampleTap() throws {
        preset { $0.haptics = false }
        let vc = makeKeyboard(fullAccess: true)
        let played = recordFeedback(vc)
        vc.keysViewOpenSettings(vc.testKeysView)
        try flip("Haptiek", in: vc)
        XCTAssertEqual(played.haptics().count, 1)
    }

    /// Dragging the cursor plays one tick per step: louder than the keys would feel like a rattle.
    func testTicksAreSofterThanKeysAtEveryStrength() {
        let weight: [UIImpactFeedbackGenerator.FeedbackStyle: CGFloat] = [.soft: 1, .light: 1, .medium: 2, .rigid: 2, .heavy: 3]
        for strength in HapticStrength.allCases {
            let tick = Feedback.impact(for: .tick, strength: strength), key = Feedback.impact(for: .key, strength: strength)
            XCTAssertLessThan(weight[tick.style]! * tick.intensity, weight[key.style]! * key.intensity, "\(strength)")
        }
    }

    func testHapticStrengthFromTheApp() {
        let vc = makeKeyboard(fullAccess: true)
        let app = KeyboardSettings(defaults: UserDefaults(suiteName: "app-\(UUID().uuidString)")!)
        app.sync(with: [appFile])
        app.defaults.set(HapticStrength.light.rawValue, forKey: KeyboardSettings.Key.hapticStrength)
        app.sync(with: [appFile])
        vc.viewWillAppear(false)
        let played = recordFeedback(vc)
        vc.keysView(vc.testKeysView, keyDown: .space)
        XCTAssertEqual(played.haptics().first?.1, .light)
    }

    // MARK: Look and touch

    private func alpha(_ color: UIColor?) -> CGFloat {
        var a: CGFloat = 0
        color?.getRed(nil, green: nil, blue: nil, alpha: &a)
        return a
    }

    private func keyView(_ letter: String, in vc: KeyboardViewController) throws -> KeyView {
        try XCTUnwrap(views(KeyView.self, in: vc.testKeysView).first { $0.spec.action == .character(letter) })
    }

    private func preview(in vc: KeyboardViewController) -> UIView? {
        views(UIView.self, in: vc.view).first { $0.accessibilityIdentifier == "keyPreview" && !$0.isHidden }
    }

    /// An opaque background showed as a slab on top of iOS's own rounded keyboard area. But iOS drops
    /// touches on fully transparent spots, and the gaps between keys must keep working.
    func testBackgroundShowsIOSButStillCatchesTouches() {
        let vc = makeKeyboard()
        XCTAssertLessThan(alpha(vc.view.backgroundColor), 0.02)
        XCTAssertGreaterThan(alpha(vc.view.backgroundColor), 0)
    }

    private func luminance(_ color: UIColor) -> CGFloat {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0
        color.getRed(&r, green: &g, blue: &b, alpha: nil)
        func linear(_ v: CGFloat) -> CGFloat { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        return 0.2126 * linear(r) + 0.7152 * linear(g) + 0.0722 * linear(b)
    }

    private func contrast(_ a: UIColor, _ b: UIColor) -> CGFloat {
        let (x, y) = (luminance(a), luminance(b))
        return (max(x, y) + 0.05) / (min(x, y) + 0.05)
    }

    /// Bluish keys clashed with iOS's plain grey background, and shift, 123 and return (1.02 against it) vanished.
    func testKeysAreNeutralAndStandOutFromIOSBackground() {
        // Dark as measured on an iPhone (#222222); light is iOS's usual keyboard grey.
        for (theme, background) in [(Theme.dark, UIColor(white: 0x22 / 255, alpha: 1)), (Theme.light, UIColor(red: 0.82, green: 0.83, blue: 0.85, alpha: 1))] {
            for color in [theme.key, theme.functionKey, theme.numberKey, theme.label, theme.functionLabel, theme.numberLabel, theme.secondaryLabel, theme.accent, theme.keyPressed, theme.onAccent] {
                var saturation: CGFloat = 1
                color.getHue(nil, saturation: &saturation, brightness: nil, alpha: nil)
                XCTAssertEqual(saturation, 0, accuracy: 0.01)
            }
            XCTAssertGreaterThan(contrast(theme.functionKey, background), 1.2)
            // Grey on grey: a pressed key must still jump out between its neighbours.
            XCTAssertGreaterThan(contrast(theme.keyPressed, theme.key), 3)
            XCTAssertGreaterThan(contrast(theme.accent, theme.functionKey), 3)
            XCTAssertGreaterThan(contrast(theme.key, background), 1.4)
            XCTAssertGreaterThan(contrast(theme.key, background), contrast(theme.numberKey, background), "The number row should be calmer than the letters")
            for (text, key) in [(theme.label, theme.key), (theme.functionLabel, theme.functionKey), (theme.numberLabel, theme.numberKey),
                                (theme.onAccent, theme.accent), (theme.secondaryLabel, background)] {
                XCTAssertGreaterThan(contrast(text, key), 4.5)
            }
        }
    }

    func testPressedLetterShowsAboveTheFinger() throws {
        let vc = makeKeyboard()
        let key = try keyView("g", in: vc)
        let touch = FakeTouch(CGPoint(x: key.frame.midX, y: key.frame.midY))
        XCTAssertNil(preview(in: vc))

        vc.testKeysView.touchesBegan([touch], with: nil)
        let shown = try XCTUnwrap(preview(in: vc), "No preview while the key is down")
        XCTAssertEqual(views(UILabel.self, in: shown).first?.text, "G", "Shift is on at the start of a sentence")
        XCTAssertLessThanOrEqual(shown.convert(shown.bounds, to: vc.testKeysView).maxY, key.frame.minY)

        vc.testKeysView.touchesEnded([touch], with: nil)
        wait(0.3)
        XCTAssertNil(preview(in: vc))
        XCTAssertEqual(proxy.text, "G")
    }

    func testPreviewFollowsTheFingerToTheNextKey() throws {
        let vc = makeKeyboard()
        let g = try keyView("g", in: vc), h = try keyView("h", in: vc)
        let touch = FakeTouch(CGPoint(x: g.frame.midX, y: g.frame.midY))
        vc.testKeysView.touchesBegan([touch], with: nil)
        touch.point = CGPoint(x: h.frame.midX, y: h.frame.midY)
        vc.testKeysView.touchesMoved([touch], with: nil)
        XCTAssertEqual(preview(in: vc).flatMap { views(UILabel.self, in: $0).first?.text }, "H")
        vc.testKeysView.touchesCancelled([touch], with: nil)
        XCTAssertNil(preview(in: vc))
    }

    private func wait(_ seconds: TimeInterval) {
        let done = expectation(description: "waited")
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { done.fulfill() }
        wait(for: [done], timeout: seconds + 3)
    }

    func testSlowPressStillTypesThePlainLetter() throws {
        let vc = makeKeyboard()
        let e = try keyView("e", in: vc)
        let touch = FakeTouch(CGPoint(x: e.frame.midX, y: e.frame.midY))
        vc.testKeysView.touchesBegan([touch], with: nil)
        wait(0.7)
        touch.point.x += 3                         // a finger never holds perfectly still
        vc.testKeysView.touchesMoved([touch], with: nil)
        vc.testKeysView.touchesEnded([touch], with: nil)
        XCTAssertEqual(proxy.text, "E")
    }

    func testSlidingAfterALongPressPicksTheAccent() throws {
        for (letter, direction, expected) in [("e", CGFloat(1), "É"), ("o", -1, "Ó")] {
            proxy.text = ""
            let vc = makeKeyboard()
            let key = try keyView(letter, in: vc)
            let touch = FakeTouch(CGPoint(x: key.frame.midX, y: key.frame.midY))
            vc.testKeysView.touchesBegan([touch], with: nil)
            wait(0.7)
            touch.point.x += direction * key.frame.width
            vc.testKeysView.touchesMoved([touch], with: nil)
            vc.testKeysView.touchesEnded([touch], with: nil)
            XCTAssertEqual(proxy.text, expected)
        }
    }

    /// Fast two-thumb typing: the next letter lands before the thumb has left the space bar.
    func testLetterDuringSpaceComesAfterTheSpace() throws {
        preset { $0.autocorrect = false }
        let vc = makeKeyboard()
        proxy.text = "hallo"
        let space = try XCTUnwrap(views(KeyView.self, in: vc.testKeysView).first { $0.spec.action == .space })
        let d = try keyView("d", in: vc)
        let left = FakeTouch(CGPoint(x: space.frame.midX, y: space.frame.midY))
        let right = FakeTouch(CGPoint(x: d.frame.midX, y: d.frame.midY))
        vc.testKeysView.touchesBegan([left], with: nil)
        vc.testKeysView.touchesBegan([right], with: nil)
        vc.testKeysView.touchesEnded([right], with: nil)
        vc.testKeysView.touchesEnded([left], with: nil)
        XCTAssertEqual(proxy.text.lowercased(), "hallo d")
    }

    /// iOS holds back touches near the screen edges to see if they become a system gesture.
    func testTouchesAtTheScreenEdgeAreNotDelayed() {
        let vc = makeKeyboard()
        let window = UIWindow(frame: vc.view.bounds)
        let gesture = UITapGestureRecognizer()
        gesture.delaysTouchesBegan = true
        window.addGestureRecognizer(gesture)
        window.addSubview(vc.view)
        vc.viewDidAppear(false)
        XCTAssertFalse(gesture.delaysTouchesBegan)
    }

    /// The strip is only 30 pt high, so every point of it has to count.
    func testSuggestionsCanBeHitOverTheFullHeightOfTheStrip() throws {
        let vc = makeKeyboard()
        let strip = try XCTUnwrap(views(SuggestionStripView.self, in: vc.view).first)
        XCTAssertEqual(strip.bounds.height, 30)
        for y in [CGFloat(1), 29] {
            XCTAssertTrue(strip.hitTest(CGPoint(x: strip.bounds.midX, y: y), with: nil) is UIButton, "Dead zone at y = \(y)")
        }
    }

    func testEveryKeyIsUsableWithVoiceOver() throws {
        let vc = makeKeyboard()
        let keys = views(KeyView.self, in: vc.testKeysView)
        XCTAssertFalse(keys.isEmpty)
        for key in keys {
            XCTAssertTrue(key.isAccessibilityElement, "\(key.spec.action) is invisible to VoiceOver")
            XCTAssertFalse((key.accessibilityLabel ?? "").isEmpty, "\(key.spec.action) has no name")
            XCTAssertTrue(key.accessibilityTraits.contains(.keyboardKey))
        }
        XCTAssertTrue(try keyView("a", in: vc).accessibilityActivate())
        XCTAssertEqual(proxy.text, "A")
    }

    func testCurrentEmojiCategoryIsHighlighted() throws {
        let vc = makeKeyboard()
        vc.keysView(vc.testKeysView, didTrigger: .emoji)
        let panel = try XCTUnwrap(views(EmojiPanelView.self, in: vc.view).first)
        vc.view.layoutIfNeeded()
        let categories = views(UIButton.self, in: panel).filter { $0.accessibilityIdentifier?.hasPrefix("category") == true }
        XCTAssertGreaterThan(categories.count, 3)
        XCTAssertEqual(categories.filter(\.isSelected).count, 1)
        categories[2].sendActions(for: .touchUpInside)
        XCTAssertEqual(categories.firstIndex(where: \.isSelected), 2)
    }

    // MARK: Sync with the app

    func testAppChangesReachAnOpenKeyboard() {
        let vc = makeKeyboard()
        XCTAssertEqual(vc.testLayout.rows.count, 4)

        // What the app does: @AppStorage writes UserDefaults, then it syncs.
        let app = KeyboardSettings(defaults: UserDefaults(suiteName: "app-\(UUID().uuidString)")!)
        app.sync(with: [appFile], heartbeat: KeyboardSettings.Key.appSeenAt)
        app.defaults.set(true, forKey: KeyboardSettings.Key.numberRow)
        app.defaults.set(SuggestionBarMode.hidden.rawValue, forKey: KeyboardSettings.Key.barMode)
        app.defaults.set("en,fr", forKey: KeyboardSettings.Key.languages)
        app.sync(with: [appFile], heartbeat: KeyboardSettings.Key.appSeenAt)

        vc.viewWillAppear(false)
        XCTAssertEqual(vc.testLayout.rows.count, 5)
        XCTAssertFalse(vc.testStripVisible)
        XCTAssertEqual(vc.testLanguage, .english)
        XCTAssertTrue(vc.testSyncStatus.connected)
    }

    func testAppChangesArriveWhileTyping() {
        let vc = makeKeyboard()
        let app = KeyboardSettings(defaults: UserDefaults(suiteName: "app-\(UUID().uuidString)")!)
        app.sync(with: [appFile])
        app.defaults.set(true, forKey: KeyboardSettings.Key.numberRow)
        app.sync(with: [appFile])

        Thread.sleep(forTimeInterval: 2.1)
        vc.textDidChange(nil)
        XCTAssertEqual(vc.testLayout.rows.count, 5)
    }

    func testKeyboardChangesReachTheApp() throws {
        let app = KeyboardSettings(defaults: UserDefaults(suiteName: "app-\(UUID().uuidString)")!)
        app.sync(with: [appFile], heartbeat: KeyboardSettings.Key.appSeenAt)

        let vc = makeKeyboard()
        vc.keysViewOpenSettings(vc.testKeysView)
        try flip("Cijferrij", in: vc)
        try flip("Haptiek", in: vc)

        let contents = app.sync(with: [appFile], heartbeat: KeyboardSettings.Key.appSeenAt)
        XCTAssertTrue(app.numberRow)
        XCTAssertFalse(app.haptics)
        XCTAssertTrue(app.defaults.bool(forKey: KeyboardSettings.Key.numberRow), "@AppStorage would not see it")
        XCTAssertNotNil(contents[KeyboardSettings.Key.keyboardSeenAt])
    }

    func testOnlyOurOwnFolderIsWrittenInTheGroup() throws {
        let vc = makeKeyboard()
        vc.keysViewOpenSettings(vc.testKeysView)
        try flip("Cijferrij", in: vc)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: container.path), ["nl.correct.keyboard"])
    }

    func testStatusTextExplainsWhatIsWrong() {
        var status = KeyboardSyncStatus(fullAccess: false, candidates: ["group.x"], reachable: ["group.x"], readable: [])
        XCTAssertTrue(SettingsPanelView.statusText(status).contains("Volledige toegang staat uit"))
        // Without Full Access the keyboard may be able to read the app's settings, but not send its own.
        status.appSeenAt = Date().timeIntervalSince1970
        XCTAssertFalse(SettingsPanelView.statusText(status).contains("beide kanten"))
        XCTAssertTrue(SettingsPanelView.statusText(status).contains("Volledige toegang staat uit"))
        status.appSeenAt = nil
        status.fullAccess = true
        status.reachable = []
        XCTAssertTrue(SettingsPanelView.statusText(status).contains("geen gedeelde App Group"))
        status.reachable = ["group.x"]
        status.appSeenAt = Date().timeIntervalSince1970
        XCTAssertTrue(SettingsPanelView.statusText(status).contains("Verbonden"))
    }
}
