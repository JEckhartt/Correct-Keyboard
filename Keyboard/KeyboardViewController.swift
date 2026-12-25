import UIKit
import KeyboardCore

/// Root view. Adopting UIInputViewAudioFeedback lets key clicks follow the
/// user's system "Keyboard clicks" setting.
final class KeyboardRootView: UIInputView, UIInputViewAudioFeedback {
    var enableInputClicksWhenVisible: Bool { true }
}

final class KeyboardViewController: UIInputViewController {
    // MARK: Collaborators
    /// The keyboard's own copy of the settings: always readable, also without Full Access.
    private let settings = KeyboardSettings(defaults: KeyboardViewController.settingsStore)
    private let spell = TextCheckerSpellProvider()
    private lazy var lexicon = UserLexicon(storageURL: lexiconURLOverride ?? KeyboardViewController.lexiconURL)
    private lazy var engine = SuggestionEngine(spell: spell, lexicon: lexicon)
    private let grammar = GrammarChecker()
    private let feedback = Feedback()

    // MARK: Views
    private let strip = SuggestionStripView()
    private let keysView = KeysView()
    private let emojiPanel = EmojiPanelView()
    private lazy var settingsPanel = SettingsPanelView(settings: settings)
    private var showingSettings = false
    private var syncStatus = KeyboardSyncStatus()
    private var lastSync: CFTimeInterval = 0
    private let grammarPill = UIButton(type: .custom)
    private var heightConstraint: NSLayoutConstraint?
    private var stripHeightConstraint: NSLayoutConstraint?

    // MARK: State
    private var language: KeyboardLanguage = .dutch
    /// The language of the text, which may differ from the one on the space bar.
    private var typingLanguage: KeyboardLanguage = .dutch
    /// Picked with a swipe, so only a clear majority of words may overrule it.
    private var languageWasChosen = false
    private var page: KeyboardPage = .letters
    private var shift: ShiftState = .off
    private var shiftIsAutomatic = false
    private var lastShiftTap: CFTimeInterval = 0
    private var lastSpaceTap: CFTimeInterval = 0
    private var theme: Theme = .light
    private var showingEmoji = false

    /// Lets one backspace undo the last autocorrection.
    private var lastAutocorrection: (original: String, replacement: String, separator: String, isGrammar: Bool)?
    /// Grammar fixes the user undid: leave those words alone from then on.
    private var keptGrammar: Set<String> = []
    private var pendingGrammarFix: GrammarFix?
    private var pendingFixSeparator = " "
    /// A space we added after a tapped suggestion; punctuation typed next replaces it.
    private var spaceWasAutoInserted = false
    /// After undoing a correction, the restored word must not be corrected again.
    private var suppressAutocorrectOnce = false
    private var currentResult = SuggestionResult.empty
    /// What the last suggestions were computed for. iOS reports our own typing back to us, and
    /// asking the spell checker the same thing twice per letter is wasted time.
    private struct SuggestionInput: Equatable {
        let before: String?, after: String?
        let language: KeyboardLanguage
        let autocorrect: Bool
        let words: Int
    }
    private var suggestionInput: SuggestionInput?
    private var suggestionCache = SuggestionResult.empty
    /// To notice moving to another kind of field while the keyboard stays open.
    private var lastKeyboardType: UIKeyboardType?
    private var wordsSinceSave = 0

    private static let seenResetTokenKey = "seenLexiconResetToken"

    private static var lexiconURL: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("Correct", isDirectory: true)
            .appendingPathComponent("lexicon.json")
    }

    private var proxy: UITextDocumentProxy { proxyOverride ?? textDocumentProxy }

    // MARK: Test hooks (the simulator tests drive the real controller through these)
    static var settingsStore: UserDefaults = .standard
    var proxyOverride: UITextDocumentProxy?
    var sharedOverride: SharedSettings?
    var lexiconURLOverride: URL?
    var fullAccessOverride: Bool?

    private var fullAccess: Bool { fullAccessOverride ?? hasFullAccess }

    // MARK: - Lifecycle

    override func loadView() {
        view = KeyboardRootView(frame: .zero, inputViewStyle: .default)
    }

    override func viewDidLoad() {
        super.viewDidLoad()

        keysView.delegate = self
        strip.delegate = self
        emojiPanel.delegate = self
        emojiPanel.isHidden = true
        settingsPanel.delegate = self
        settingsPanel.isHidden = true

        for sub in [strip, keysView, emojiPanel, settingsPanel] as [UIView] {
            sub.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(sub)
        }
        grammarPill.isHidden = true
        grammarPill.layer.cornerRadius = 14
        grammarPill.layer.cornerCurve = .continuous
        grammarPill.layer.shadowOpacity = 0.25
        grammarPill.layer.shadowRadius = 5
        grammarPill.layer.shadowOffset = CGSize(width: 0, height: 2)
        grammarPill.contentEdgeInsets = UIEdgeInsets(top: 0, left: 14, bottom: 0, right: 14)
        grammarPill.titleLabel?.font = Theme.roundedFont(size: 15, weight: .semibold)
        grammarPill.addTarget(self, action: #selector(grammarPillTapped), for: .touchUpInside)
        grammarPill.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(grammarPill)

        let stripHeight = strip.heightAnchor.constraint(equalToConstant: SuggestionStripView.compactHeight)
        stripHeightConstraint = stripHeight
        NSLayoutConstraint.activate([
            strip.topAnchor.constraint(equalTo: view.topAnchor),
            strip.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            strip.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            stripHeight,

            keysView.topAnchor.constraint(equalTo: strip.bottomAnchor),
            keysView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            keysView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            keysView.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            emojiPanel.topAnchor.constraint(equalTo: view.topAnchor),
            emojiPanel.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            emojiPanel.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            emojiPanel.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            settingsPanel.topAnchor.constraint(equalTo: view.topAnchor),
            settingsPanel.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            settingsPanel.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            settingsPanel.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            grammarPill.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            grammarPill.topAnchor.constraint(equalTo: keysView.topAnchor, constant: 2),
            grammarPill.heightAnchor.constraint(equalToConstant: 28)
        ])

        let height = view.heightAnchor.constraint(equalToConstant: 250)
        height.priority = UILayoutPriority(999)
        height.isActive = true
        heightConstraint = height

        // Build the real keyboard now, so the very first frame already has the right
        // height and keys (instead of a placeholder that jumps when it appears).
        loadSettings()
        page = startingPage()
        rebuild()
        UIView.performWithoutAnimation { view.layoutIfNeeded() }
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        loadSettings()
        page = startingPage()
        lastKeyboardType = proxy.keyboardType
        languageWasChosen = false
        followLanguage()
        shift = .off
        showEmoji(false)
        showSettings(false)
        rebuild()
        refresh()
        feedback.prepare()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        // iOS holds back touches near the screen edges in case they become a system gesture,
        // which makes the outer keys feel sluggish.
        view.window?.gestureRecognizers?.forEach { $0.delaysTouchesBegan = false }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        lexicon.save()
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        rebuild()
    }

    override func viewWillTransition(to size: CGSize, with coordinator: UIViewControllerTransitionCoordinator) {
        super.viewWillTransition(to: size, with: coordinator)
        coordinator.animate(alongsideTransition: { _ in self.updateHeight() })
    }

    override func textDidChange(_ textInput: UITextInput?) {
        super.textDidChange(textInput)
        // The keyboard can stay loaded across apps; pick up changes made in the app now and then.
        if CACurrentMediaTime() - lastSync > 2 { loadSettings() }
        if proxy.keyboardType != lastKeyboardType {
            lastKeyboardType = proxy.keyboardType
            page = startingPage()
        }
        followLanguage()
        rebuild()
        refresh()
    }

    override func selectionDidChange(_ textInput: UITextInput?) {
        super.selectionDidChange(textInput)
        // lastAutocorrection stays: this may be our own typing. Backspace checks the text itself.
        refresh()
    }

    // MARK: - Settings and appearance

    /// Our settings file in every App Group container we can reach. Only
    /// `nl.correct.keyboard/settings.plist` is ever touched there.
    private lazy var shared: SharedSettings = sharedOverride ?? SharedSettings.current()

    /// Two-way sync with the app: per setting, whichever side changed it last wins.
    /// Reading is tried also without Full Access; writing then simply fails.
    private func syncWithApp() {
        lastSync = CACurrentMediaTime()
        let contents = settings.sync(with: shared.files, heartbeat: KeyboardSettings.Key.keyboardSeenAt)
        syncStatus = KeyboardSyncStatus(fullAccess: fullAccess,
                                        candidates: shared.candidates,
                                        reachable: shared.places.map(\.group),
                                        readable: shared.readableGroups,
                                        appSeenAt: contents[KeyboardSettings.Key.appSeenAt] as? Double)
    }

    private func pushSettingsToApp() {
        settings.sync(with: shared.files)
    }

    private func loadSettings() {
        syncWithApp()
        if language != settings.currentLanguage || typingLanguage.layoutStyle == language.layoutStyle {
            typingLanguage = settings.currentLanguage
        }
        language = settings.currentLanguage
        loadWords()

        feedback.hasFullAccess = fullAccess
        feedback.hapticsEnabled = settings.haptics
        feedback.strength = settings.hapticStrength
        feedback.soundsEnabled = settings.sounds

        let token = settings.resetLexiconToken
        if token != settings.defaults.integer(forKey: Self.seenResetTokenKey) {
            lexicon.reset()
            suggestionInput = nil
            settings.defaults.set(token, forKey: Self.seenResetTokenKey)
        }
        stripHeightConstraint?.constant = stripIsVisible ? SuggestionStripView.compactHeight : 0
        strip.isHidden = !stripIsVisible || showingEmoji || showingSettings
    }

    private var stripIsVisible: Bool { settings.suggestions && settings.barMode == .compact }

    private var isNumericField: Bool {
        switch proxy.keyboardType ?? .default {
        case .numberPad, .decimalPad, .phonePad, .asciiCapableNumberPad, .numbersAndPunctuation: return true
        default: return false
        }
    }

    private var autocorrectActive: Bool { settings.autocorrect && fieldAllowsCorrection }

    /// Correcting would be harmful in URLs, e-mail addresses, numbers, or fields that explicitly refuse it.
    private var fieldAllowsCorrection: Bool {
        guard proxy.autocorrectionType != .no, !isNumericField else { return false }
        switch proxy.keyboardType ?? .default {
        case .URL, .emailAddress: return false
        default: return true
        }
    }

    private var suggestionsActive: Bool {
        settings.suggestions && proxy.autocorrectionType != .no && !isNumericField
    }

    private var grammarActive: Bool { settings.grammar && fieldAllowsCorrection }

    // MARK: - Words and language

    private func loadWords() {
        let languages = settings.languages
        engine.languages = languages
        guard Set(engine.lists.keys) != Set(languages) else { return }
        WordLists.load(languages) { [weak self] lists in
            guard let self, Set(lists.keys) != Set(self.engine.lists.keys) else { return }
            self.engine.lists = lists
            self.followLanguage()
            self.refresh()
        }
    }

    /// Follows the language of the text, so Dutch isn't "corrected" to English because the space bar
    /// still says English.
    private func followLanguage() {
        guard settings.autoLanguage, settings.languages.count > 1, let text = proxy.documentContextBeforeInput else {
            typingLanguage = language
            return
        }
        let found = LanguageGuesser(lists: engine.lists).language(of: text, current: typingLanguage, among: settings.languages, chosen: languageWasChosen)
        guard found != typingLanguage else { return }
        typingLanguage = found
        languageWasChosen = false
        // Never move letters under the user's thumbs: AZERTY and QWERTZ stay until they swipe.
        guard found != language, found.layoutStyle == language.layoutStyle else { return }
        language = found
        settings.currentLanguage = found
        pushSettingsToApp()
        rebuild()
    }

    private func startingPage() -> KeyboardPage { isNumericField ? .numbers : .letters }

    private func currentTheme() -> Theme {
        if proxy.keyboardAppearance == .dark { return .dark }
        return traitCollection.userInterfaceStyle == .dark ? .dark : .light
    }

    private func rebuild() {
        theme = currentTheme()
        view.backgroundColor = Theme.seeThrough
        strip.apply(theme: theme)
        emojiPanel.apply(theme: theme)
        let layout = LayoutBuilder.build(language: language,
                                         page: page,
                                         numberRow: settings.numberRow,
                                         showGlobe: needsInputModeSwitchKey)
        keysView.update(layout: layout, theme: theme)
        updateDisplay()
        updateHeight()
    }

    private func updateHeight() {
        let compact = traitCollection.verticalSizeClass == .compact
        let rowHeight: CGFloat
        if traitCollection.userInterfaceIdiom == .pad {
            rowHeight = compact ? 62 : 70
        } else {
            rowHeight = compact ? 38 : 53
        }
        let strip = showingEmoji ? 0 : (stripHeightConstraint?.constant ?? 0)
        let keys = CGFloat(max(keysView.layout.totalHeight, 4)) * rowHeight + 5
        heightConstraint?.constant = strip + keys
    }

    private func updateDisplay() {
        var display = KeysDisplay()
        display.shift = page == .letters ? shift : .off
        display.spaceTitle = settings.languages.count > 1 ? "‹ \(language.displayName) ›" : language.displayName
        if !stripIsVisible, autocorrectActive {
            display.spacePreview = currentResult.autocorrection
        }
        let appearance = returnKeyAppearance()
        display.returnTitle = appearance.title
        display.returnIsPrimary = appearance.primary
        keysView.apply(display)
    }

    private func returnKeyAppearance() -> (title: String?, primary: Bool) {
        let words: [KeyboardLanguage: [UIReturnKeyType: String]] = [
            .dutch: [.go: "Ga", .search: "Zoek", .google: "Zoek", .yahoo: "Zoek", .send: "Stuur", .done: "Klaar",
                     .next: "Volgende", .join: "Doe mee", .route: "Route", .`continue`: "Verder", .emergencyCall: "Nood"],
            .english: [.go: "Go", .search: "Search", .google: "Search", .yahoo: "Search", .send: "Send", .done: "Done",
                       .next: "Next", .join: "Join", .route: "Route", .`continue`: "Continue", .emergencyCall: "SOS"],
            .german: [.go: "Los", .search: "Suchen", .google: "Suchen", .yahoo: "Suchen", .send: "Senden", .done: "Fertig",
                      .next: "Weiter", .join: "Beitreten", .route: "Route", .`continue`: "Weiter", .emergencyCall: "Notruf"],
            .french: [.go: "Aller", .search: "Chercher", .google: "Chercher", .yahoo: "Chercher", .send: "Envoyer", .done: "OK",
                      .next: "Suivant", .join: "Rejoindre", .route: "Itinéraire", .`continue`: "Continuer", .emergencyCall: "SOS"]
        ]
        let type = proxy.returnKeyType ?? .default
        guard let title = words[language]?[type] else { return (nil, false) }
        return (title, type != .next)
    }

    // MARK: - Refresh

    private func refresh() {
        updateAutoShift()
        refreshSuggestions()
        updateDisplay()
    }

    private func refreshSuggestions() {
        var result = SuggestionResult.empty
        if suggestionsActive || (!stripIsVisible && autocorrectActive) {
            let input = SuggestionInput(before: proxy.documentContextBeforeInput,
                                        after: proxy.documentContextAfterInput,
                                        language: typingLanguage,
                                        autocorrect: autocorrectActive && !suppressAutocorrectOnce,
                                        words: engine.lists.count)
            if input != suggestionInput {
                suggestionCache = engine.suggestions(for: cursorContext, language: typingLanguage, autocorrect: input.autocorrect)
                suggestionInput = input
            }
            result = suggestionCache
        }
        if let fix = pendingGrammarFix {
            result.slots[1] = Suggestion(text: fix.replacement, kind: .grammar(fix), isPrimary: true)
        }
        currentResult = result
        strip.update(slots: suggestionsActive || pendingGrammarFix != nil ? result.slots : [nil, nil, nil])

        if !stripIsVisible, let fix = pendingGrammarFix {
            grammarPill.setTitle("✓ \(fix.replacement)", for: .normal)
            grammarPill.backgroundColor = theme.grammar
            grammarPill.setTitleColor(UIColor(red: 0.16, green: 0.07, blue: 0.0, alpha: 1), for: .normal)
            grammarPill.isHidden = showingEmoji || showingSettings
        } else {
            grammarPill.isHidden = true
        }
    }

    private var cursorContext: TextContext {
        TextContext(textBeforeCursor: proxy.documentContextBeforeInput, textAfterCursor: proxy.documentContextAfterInput)
    }

    private var hasSelection: Bool { proxy.selectedText?.isEmpty == false }

    private func updateAutoShift() {
        guard page == .letters, shift != .locked else { return }
        let wanted = shouldAutoCapitalize()
        if wanted && shift == .off {
            shift = .once
            shiftIsAutomatic = true
        } else if !wanted && shift == .once && shiftIsAutomatic {
            shift = .off
        }
    }

    private func shouldAutoCapitalize() -> Bool {
        guard settings.autoCapitalize else { return false }
        let before = proxy.documentContextBeforeInput ?? ""
        switch proxy.autocapitalizationType ?? .sentences {
        case .none:
            return false
        case .allCharacters:
            return true
        case .words:
            return before.isEmpty || before.last?.isWhitespace == true
        case .sentences:
            let context = TextContext(textBeforeCursor: before)
            return context.currentWord.isEmpty && context.isSentenceStart
        @unknown default:
            return false
        }
    }

    // MARK: - Typing

    private func insertCharacter(_ key: String) {
        clearPendingGrammar()
        let isLetterPage = page == .letters
        let text = shift != .off && isLetterPage ? key.uppercased() : key
        let isPunctuation = key.count == 1 && ".,!?;:".contains(key)

        if isPunctuation {
            if spaceWasAutoInserted, proxy.documentContextBeforeInput?.hasSuffix(" ") == true {
                proxy.deleteBackward()
            }
            finishWord(separator: punctuation(text))
        } else {
            lastAutocorrection = nil
            proxy.insertText(text)
        }
        spaceWasAutoInserted = false
        suppressAutocorrectOnce = suppressAutocorrectOnce && !isPunctuation
        if shift == .once { shift = .off }
        if !isLetterPage && key == "'" {
            page = .letters
            rebuild()
        }
        refresh()
    }

    /// French typography: narrow no-break space before ? ! : ;
    private func punctuation(_ mark: String) -> String {
        guard typingLanguage.spacesBeforeHighPunctuation, "?!:;".contains(mark),
              proxy.keyboardType != .URL, proxy.keyboardType != .emailAddress,
              let before = proxy.documentContextBeforeInput, let previous = before.last,
              previous.isLetter || previous.isNumber else { return mark }
        // "12:30" and "https:" are not sentences.
        if mark == ":", previous.isNumber || ["http", "https", "mailto"].contains(TextContext(textBeforeCursor: before).currentWord.lowercased()) {
            return mark
        }
        return "\u{202F}" + mark
    }

    /// Ends the current word with `separator`, autocorrecting and grammar-checking it.
    private func finishWord(separator: String) {
        let context = cursorContext
        // Splitting an existing word, or replacing a selection: there is no finished word to judge.
        guard !context.isInsideWord, !hasSelection else {
            lastAutocorrection = nil
            suppressAutocorrectOnce = false
            proxy.insertText(separator)
            return
        }
        followLanguage()
        let word = context.currentWord
        var finalWord = word

        if !word.isEmpty, autocorrectActive, !suppressAutocorrectOnce,
           let correction = engine.autocorrection(for: word, language: typingLanguage, startsSentence: context.isSentenceStart) {
            replaceCurrentWord(word, with: correction)
            lastAutocorrection = (word, correction, separator, false)
            finalWord = correction
        } else {
            lastAutocorrection = nil
        }
        suppressAutocorrectOnce = false
        proxy.insertText(separator)

        guard !finalWord.isEmpty else { return }
        learn(finalWord, after: context.previousWord)
        checkGrammar(context.textBeforeWord + finalWord, separator: separator)
    }

    private func replaceCurrentWord(_ word: String, with replacement: String) {
        for _ in 0..<word.count { proxy.deleteBackward() }
        proxy.insertText(replacement)
    }

    private func learn(_ word: String, after previous: String?) {
        guard suggestionsActive else { return }
        lexicon.record(word: word, previous: previous)
        wordsSinceSave += 1
        if wordsSinceSave >= 25 {
            lexicon.saveInBackground()
            wordsSinceSave = 0
        }
    }

    private func checkGrammar(_ text: String, separator: String) {
        guard grammarActive, let fix = grammar.check(text, separator: separator, language: typingLanguage),
              !keptGrammar.contains(fix.original.lowercased()) else { return }
        if (fix.autoApply && settings.autocorrect) || (settings.grammarAutoApply && !fix.onlySuggest) {
            apply(fix, separator: separator)
        } else {
            pendingGrammarFix = fix
            pendingFixSeparator = separator
        }
    }

    private func apply(_ fix: GrammarFix, separator: String) {
        let before = proxy.documentContextBeforeInput ?? ""
        guard before.hasSuffix(fix.original + separator) else {
            clearPendingGrammar()
            return
        }
        for _ in 0..<(fix.original.count + separator.count) { proxy.deleteBackward() }
        proxy.insertText(fix.replacement + separator)
        // One backspace undoes this too, back to what was typed: "gebeurdt" may have become "gebeurt" on the way.
        if let last = lastAutocorrection, last.replacement == fix.original {
            lastAutocorrection = (last.original, fix.replacement, separator, false)
        } else {
            lastAutocorrection = (fix.original, fix.replacement, separator, true)
        }
        clearPendingGrammar()
    }

    private func clearPendingGrammar() {
        pendingGrammarFix = nil
        grammarPill.isHidden = true
    }

    private func handleSpace() {
        clearPendingGrammar()
        let now = CACurrentMediaTime()
        let before = proxy.documentContextBeforeInput ?? ""
        if settings.doubleSpacePeriod, now - lastSpaceTap < 0.45, before.hasSuffix(" "),
           let previous = before.dropLast().last, previous.isLetter || previous.isNumber {
            proxy.deleteBackward()
            proxy.insertText(". ")
            lastSpaceTap = 0
            lastAutocorrection = nil
        } else {
            finishWord(separator: " ")
            lastSpaceTap = now
        }
        spaceWasAutoInserted = false
        if page != .letters && !isNumericField {
            page = .letters
            rebuild()
        }
        refresh()
    }

    private func handleReturn() {
        clearPendingGrammar()
        finishWord(separator: "\n")
        lastAutocorrection = nil
        clearPendingGrammar()
        spaceWasAutoInserted = false
        refresh()
    }

    private func handleBackspace() {
        clearPendingGrammar()
        if let last = lastAutocorrection, !hasSelection,
           let before = proxy.documentContextBeforeInput,
           before.hasSuffix(last.replacement + last.separator) {
            // Undo the correction: the user meant what they typed.
            for _ in 0..<(last.replacement.count + last.separator.count) { proxy.deleteBackward() }
            proxy.insertText(last.original)
            if last.isGrammar { keptGrammar.insert(last.original.lowercased()) } else { lexicon.learn(last.original) }
            suppressAutocorrectOnce = true
            lastAutocorrection = nil
        } else {
            proxy.deleteBackward()
            lastAutocorrection = nil
        }
        spaceWasAutoInserted = false
        refresh()
    }

    private func deleteWordBackward() {
        guard let before = proxy.documentContextBeforeInput, !before.isEmpty else {
            proxy.deleteBackward()
            return
        }
        var chars = Array(before)
        var count = 0
        while let c = chars.last, c.isWhitespace { chars.removeLast(); count += 1 }
        while let c = chars.last, !c.isWhitespace { chars.removeLast(); count += 1 }
        for _ in 0..<max(count, 1) { proxy.deleteBackward() }
        lastAutocorrection = nil
        refresh()
    }

    private func handleShift() {
        let now = CACurrentMediaTime()
        if now - lastShiftTap < 0.3 {
            shift = .locked
        } else {
            shift = shift == .off ? .once : .off
        }
        lastShiftTap = now
        shiftIsAutomatic = false
        updateDisplay()
    }

    private func showEmoji(_ show: Bool) {
        showingEmoji = show
        emojiPanel.isHidden = !show
        keysView.isHidden = show || showingSettings
        strip.isHidden = show || showingSettings || !stripIsVisible
        if show {
            emojiPanel.prepareForDisplay()
            grammarPill.isHidden = true
        }
        updateHeight()
    }

    @objc private func grammarPillTapped() {
        guard let fix = pendingGrammarFix else { return }
        feedback.tick()
        apply(fix, separator: pendingFixSeparator)
        refresh()
    }

    private func setLanguage(_ newLanguage: KeyboardLanguage) {
        language = newLanguage
        typingLanguage = newLanguage
        languageWasChosen = true
        settings.currentLanguage = newLanguage
        pushSettingsToApp()
        rebuild()
        refresh()
    }

    private func showSettings(_ show: Bool) {
        showingSettings = show
        settingsPanel.isHidden = !show
        if show {
            showingEmoji = false
            emojiPanel.isHidden = true
            syncWithApp()
            settingsPanel.reload(theme: theme, status: syncStatus)
            feedback.prepare()
            view.bringSubviewToFront(settingsPanel)
        }
        keysView.isHidden = show || showingEmoji
        strip.isHidden = show || showingEmoji || !stripIsVisible
        grammarPill.isHidden = true
    }
}

// MARK: - KeysViewDelegate

extension KeyboardViewController: KeysViewDelegate {
    func keysView(_ view: KeysView, didTrigger action: KeyAction) {
        switch action {
        case .character(let c): insertCharacter(c)
        case .space: handleSpace()
        case .returnKey: handleReturn()
        case .backspace: handleBackspace()
        case .shift: handleShift()
        case .page(let newPage):
            page = newPage
            rebuild()
            refresh()
        case .emoji: showEmoji(true)
        case .globe: advanceToNextInputMode()
        }
    }

    func keysView(_ view: KeysView, keyDown action: KeyAction) {
        feedback.keyDown(action)
    }

    func keysViewOpenSettings(_ view: KeysView) {
        feedback.tick()
        showSettings(true)
    }

    func keysViewDeleteWord(_ view: KeysView) {
        deleteWordBackward()
    }

    func keysView(_ view: KeysView, moveCursorBy offset: Int) {
        proxy.adjustTextPosition(byCharacterOffset: CursorStep.utf16Offset(steps: offset,
                                                                           before: proxy.documentContextBeforeInput,
                                                                           after: proxy.documentContextAfterInput))
        feedback.tick()
        lastAutocorrection = nil
        refresh()
    }

    func keysView(_ view: KeysView, switchLanguageForward forward: Bool) {
        guard settings.languages.count > 1 else { return }
        feedback.tick()
        setLanguage(settings.language(after: language, forward: forward))
    }

    func keysView(_ view: KeysView, globeTouchedFrom keyView: UIView, with event: UIEvent?) {
        if let event {
            // Lets the system handle tap (next keyboard) and long-press (keyboard list).
            handleInputModeList(from: keyView, with: event)
        }
    }
}

// MARK: - SuggestionStripDelegate

extension KeyboardViewController: SuggestionStripDelegate {
    func suggestionStrip(_ strip: SuggestionStripView, didSelect suggestion: Suggestion) {
        feedback.tick()
        let context = cursorContext

        switch suggestion.kind {
        case .grammar(let fix):
            apply(fix, separator: pendingFixSeparator)
        case .emoji:
            proxy.insertText(context.currentWord.isEmpty ? suggestion.text : " " + suggestion.text)
            lastAutocorrection = nil
        case .literal:
            if !engine.isKnown(context.currentWord, language: typingLanguage) {
                lexicon.learn(context.currentWord)
            }
            addSpaceAfterSuggestion()
            learn(context.currentWord, after: context.previousWord)
            lastAutocorrection = nil
        case .autocorrection, .completion:
            replaceCurrentWord(context.currentWord, with: suggestion.text)
            addSpaceAfterSuggestion()
            learn(suggestion.text, after: context.previousWord)
            lastAutocorrection = nil
            checkGrammar(context.textBeforeWord + suggestion.text, separator: " ")
        case .prediction:
            if let last = proxy.documentContextBeforeInput?.last, !last.isWhitespace {
                proxy.insertText(" ")
            }
            proxy.insertText(suggestion.text)
            addSpaceAfterSuggestion()
            learn(suggestion.text, after: context.previousWord)
            lastAutocorrection = nil
        }
        suppressAutocorrectOnce = false
        if shift == .once { shift = .off }
        refresh()
    }
}

private extension KeyboardViewController {
    /// Steps over a space that is already there instead of adding a second one.
    func addSpaceAfterSuggestion() {
        if proxy.documentContextAfterInput?.first == " " {
            proxy.adjustTextPosition(byCharacterOffset: 1)
            spaceWasAutoInserted = false
        } else {
            proxy.insertText(" ")
            spaceWasAutoInserted = true
        }
    }
}

// MARK: - EmojiPanelDelegate

extension KeyboardViewController: EmojiPanelDelegate {
    func emojiPanel(_ panel: EmojiPanelView, didPick emoji: String) {
        feedback.keyDown(.character(emoji))
        proxy.insertText(emoji)
        lastAutocorrection = nil
        spaceWasAutoInserted = false
    }

    func emojiPanelDidTapBackspace(_ panel: EmojiPanelView) {
        feedback.keyDown(.backspace)
        handleBackspace()
    }

    func emojiPanelDidTapSettings(_ panel: EmojiPanelView) {
        showSettings(true)
    }

    func emojiPanelDidClose(_ panel: EmojiPanelView) {
        showEmoji(false)
        refresh()
    }
}

// MARK: - SettingsPanelDelegate

extension KeyboardViewController: SettingsPanelDelegate {
    func settingsPanelDidChange(_ panel: SettingsPanelView) {
        pushSettingsToApp()
        language = settings.currentLanguage
        typingLanguage = language
        loadWords()
        let hapticsChanged = feedback.hapticsEnabled != settings.haptics || feedback.strength != settings.hapticStrength
        feedback.hapticsEnabled = settings.haptics
        feedback.strength = settings.hapticStrength
        feedback.soundsEnabled = settings.sounds
        // Let the user feel the new setting straight away.
        if hapticsChanged { feedback.sample() }
        stripHeightConstraint?.constant = stripIsVisible ? SuggestionStripView.compactHeight : 0
        rebuild()
        refresh()
    }

    func settingsPanelDidClose(_ panel: SettingsPanelView) {
        showSettings(false)
        loadSettings()
        rebuild()
        refresh()
    }
}

// MARK: - Sync status

/// What the settings panel shows about the connection with the app.
struct KeyboardSyncStatus {
    var fullAccess = false
    var candidates: [String] = []
    var reachable: [String] = []
    var readable: [String] = []
    var appSeenAt: Double?

    /// Both ways. Without Full Access the keyboard can at most read what the app wrote.
    var connected: Bool { fullAccess && appSeenAt != nil }
}

// MARK: - Read-only views for the simulator tests

extension KeyboardViewController {
    var testLayout: KeyboardLayout { keysView.layout }
    var testStripVisible: Bool { !strip.isHidden && (stripHeightConstraint?.constant ?? 0) > 0 }
    var testHeight: CGFloat { heightConstraint?.constant ?? 0 }
    var testSlots: [Suggestion?] { currentResult.slots }
    var testLanguage: KeyboardLanguage { language }
    var testSettings: KeyboardSettings { settings }
    var testSettingsPanel: SettingsPanelView { settingsPanel }
    var testShowingSettings: Bool { showingSettings }
    var testSyncStatus: KeyboardSyncStatus { syncStatus }
    var testSpaceTitle: String { keysView.testDisplay.spaceTitle }
    var testKeysView: KeysView { keysView }
    var testFeedback: Feedback { feedback }
    var testTypingLanguage: KeyboardLanguage { typingLanguage }
    /// Waits for the word lists, which otherwise arrive a moment after the keyboard.
    func testLoadWords() { engine.lists = WordLists.loadNow(settings.languages) }
}
