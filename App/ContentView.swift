import SwiftUI
import KeyboardCore

/// The app's OWN defaults. The App Group is only used for our own file (see SettingsFile),
/// because sideloading tools may give every app the same group.
private let store = UserDefaults.standard
private let appSettings = KeyboardSettings(defaults: store)
/// Our settings file in every App Group container this install can reach.
private let shared = SharedSettings.current()

struct ContentView: View {
    private typealias Key = KeyboardSettings.Key

    @AppStorage(Key.autocorrect, store: store) private var autocorrect = true
    @AppStorage(Key.suggestions, store: store) private var suggestions = true
    @AppStorage(Key.barMode, store: store) private var barMode = SuggestionBarMode.compact.rawValue
    @AppStorage(Key.grammar, store: store) private var grammar = true
    @AppStorage(Key.grammarAutoApply, store: store) private var grammarAutoApply = false
    @AppStorage(Key.autoCapitalize, store: store) private var autoCapitalize = true
    @AppStorage(Key.doubleSpacePeriod, store: store) private var doubleSpacePeriod = true
    @AppStorage(Key.numberRow, store: store) private var numberRow = false
    @AppStorage(Key.haptics, store: store) private var haptics = true
    @AppStorage(Key.sounds, store: store) private var sounds = false
    @AppStorage(Key.hapticStrength, store: store) private var hapticStrength = HapticStrength.medium.rawValue
    @AppStorage(Key.languages, store: store) private var languagesRaw = "nl,en"
    @AppStorage(Key.autoLanguage, store: store) private var autoLanguage = true
    @AppStorage(Key.resetLexiconToken, store: store) private var resetToken = 0

    @State private var keyboardSeenAt = 0.0
    @State private var readableGroups: [String] = []
    @State private var showDetails = false

    @State private var testText = ""
    @State private var confirmReset = false

    var body: some View {
        NavigationStack {
            Form {
                statusSection
                setupSection
                languageSection
                typingSection
                layoutSection
                feedbackSection
                trySection
                privacySection
            }
            .navigationTitle("Correct")
        }
        .onAppear(perform: sync)
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willEnterForegroundNotification)) { _ in sync() }
        // Also catches changes made in the keyboard while it is open in this app's own text field.
        .onReceive(Timer.publish(every: 2, on: .main, in: .common).autoconnect()) { _ in sync() }
        // Every change gets its own timestamp inside sync(), so the keyboard knows it is newer.
        .onChange(of: fingerprint) { _ in sync() }
    }

    /// Picks up changes made in the keyboard and hands ours over.
    private func sync() {
        let contents = appSettings.sync(with: shared.files, heartbeat: KeyboardSettings.Key.appSeenAt)
        keyboardSeenAt = (contents[KeyboardSettings.Key.keyboardSeenAt] as? Double) ?? 0
        readableGroups = shared.readableGroups
    }

    private var fingerprint: String {
        "\(autocorrect)\(suggestions)\(barMode)\(grammar)\(grammarAutoApply)\(autoCapitalize)"
            + "\(doubleSpacePeriod)\(numberRow)\(haptics)\(hapticStrength)\(sounds)\(languagesRaw)\(autoLanguage)\(resetToken)"
    }

    // MARK: Sections

    private var setupSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 10) {
                step(1, "Open Instellingen › Algemeen › Toetsenbord › Toetsenborden")
                step(2, "Tik op ‘Nieuw toetsenbord’ en kies Correct")
                step(3, "Tik op Correct en zet ‘Sta volledige toegang toe’ aan voor instellingen, haptiek en klikgeluid")
                step(4, "Houd 🌐 ingedrukt in een tekstveld en kies Correct")
            }
            .padding(.vertical, 4)
            Button("Open Instellingen") {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            }
        } header: {
            Text("Installeren")
        }
    }

    private var statusSection: some View {
        Section {
            let contact = KeyboardContact(seenAt: keyboardSeenAt)
            if contact == .recent {
                Label("Toetsenbord verbonden — instellingen worden gedeeld", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                Text("Laatst gezien: \(Date(timeIntervalSince1970: keyboardSeenAt).formatted(date: .abbreviated, time: .shortened))")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else if contact == .stale {
                Label("Toetsenbord al even niet gezien", systemImage: "questionmark.circle.fill")
                    .foregroundStyle(.orange)
                Text("Laatst gezien: \(Date(timeIntervalSince1970: keyboardSeenAt).formatted(date: .abbreviated, time: .shortened)). Tik in het testveld onderaan zodat het toetsenbord opent. Blijft dit staan, controleer dan of ‘Volledige toegang’ nog aanstaat.")
                    .font(.footnote)
            } else if shared.places.isEmpty {
                Label("Deze installatie heeft geen gedeelde App Group", systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                Text("De app kan het toetsenbord dan niet bereiken. Stel Correct in het toetsenbord zelf in: houd de emoji-toets ingedrukt (of tik op ⚙︎ in het emojipaneel). Daar werkt alles.")
                    .font(.footnote)
            } else {
                Label("Het toetsenbord heeft nog niet gereageerd", systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                Text("Zet ‘Volledige toegang’ aan voor Correct (stap 3 hieronder) en tik daarna in het testveld onderaan zodat het toetsenbord opent. Zonder volledige toegang kun je alles in het toetsenbord zelf instellen: houd de emoji-toets ingedrukt.")
                    .font(.footnote)
            }
            DisclosureGroup("Technische details", isExpanded: $showDetails) {
                VStack(alignment: .leading, spacing: 4) {
                    detail("App Groups in deze installatie", shared.candidates)
                    detail("Bereikbaar", shared.places.map(\.group))
                    detail("Instellingenbestand geschreven", readableGroups)
                    Text("Toetsenbord laatst gezien: \(keyboardSeenAt > 0 ? Date(timeIntervalSince1970: keyboardSeenAt).formatted(date: .abbreviated, time: .standard) : "nooit")")
                }
                .font(.caption.monospaced())
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
                Button("Opnieuw controleren", action: sync)
            }
        } header: {
            Text("Status")
        }
    }

    private func detail(_ title: String, _ values: [String]) -> some View {
        Text("\(title): \(values.isEmpty ? "geen" : values.joined(separator: ", "))")
    }

    private var languageSection: some View {
        Section {
            ForEach(KeyboardLanguage.allCases, id: \.self) { language in
                Toggle(isOn: binding(for: language)) {
                    HStack {
                        Text(language.displayName)
                        Spacer()
                        Text(layoutName(language.layoutStyle))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            Toggle("Taal zelf herkennen", isOn: $autoLanguage)
        } header: {
            Text("Talen")
        } footer: {
            Text("Correct merkt zelf in welke van je talen je typt en wisselt mee. Je kunt ook over de spatiebalk vegen. Elke taal heeft een eigen woordenboek, accenten en grammaticaregels.")
        }
    }

    private var typingSection: some View {
        Section {
            Toggle("Autocorrectie", isOn: $autocorrect)
            Toggle("Voorstellen", isOn: $suggestions)
            Toggle("Grammaticacontrole", isOn: $grammar)
            Toggle("Ook minder zekere grammatica", isOn: $grammarAutoApply)
                .disabled(!grammar)
            Toggle("Automatische hoofdletters", isOn: $autoCapitalize)
            Toggle("Dubbele spatie = punt", isOn: $doubleSpacePeriod)
        } header: {
            Text("Typen")
        } footer: {
            Text("Zekere fouten, zoals ‘hij word’ of ‘is gebeurt’, verbetert Correct zelf. Twijfelgevallen zie je oranje in de balk, tenzij je ‘Ook minder zekere grammatica’ aanzet. Eén keer backspace direct na een correctie zet je eigen woord terug — en Correct onthoudt het.")
        }
    }

    private var layoutSection: some View {
        Section {
            Picker("Voorstellenbalk", selection: $barMode) {
                Text("Smal (30 pt)").tag(SuggestionBarMode.compact.rawValue)
                Text("Geen balk").tag(SuggestionBarMode.hidden.rawValue)
            }
            Toggle("Cijferrij", isOn: $numberRow)
        } header: {
            Text("Indeling")
        } footer: {
            Text("Zonder balk staat de correctie op de spatiebalk en verschijnt een grammaticatip even boven de toetsen.")
        }
    }

    private var feedbackSection: some View {
        Section {
            Toggle("Haptiek", isOn: $haptics)
            Picker("Sterkte", selection: $hapticStrength) {
                ForEach(HapticStrength.allCases, id: \.self) { Text($0.displayName).tag($0.rawValue) }
            }
            .pickerStyle(.segmented)
            .disabled(!haptics)
            Toggle("Klikgeluid", isOn: $sounds)
        } header: {
            Text("Feedback")
        } footer: {
            Text("Haptiek en klikgeluid werken alleen met ‘Volledige toegang’. Ze volgen ook ‘Systeemhaptiek’ en ‘Toetsenbordklikken’ in Instellingen › Geluiden en haptiek.")
        }
    }

    private var trySection: some View {
        Section("Uitproberen") {
            TextField("Typ hier om Correct te testen…", text: $testText, axis: .vertical)
                .lineLimit(3...6)
        }
    }

    private var privacySection: some View {
        Section {
            Button("Geleerde woorden wissen", role: .destructive) { confirmReset = true }
                .confirmationDialog("Alle geleerde woorden en voorspellingen wissen?", isPresented: $confirmReset, titleVisibility: .visible) {
                    Button("Wissen", role: .destructive) { resetToken += 1 }
                }
        } header: {
            Text("Privacy")
        } footer: {
            Text("Correct maakt geen internetverbinding. Spelling, grammatica en voorspellingen draaien volledig op je toestel. ‘Volledige toegang’ is alleen nodig om deze instellingen te delen en voor haptiek.\n\nWoordenlijsten: OpenTaal (CC BY 3.0) en FrequencyWords, op basis van OpenSubtitles (CC BY-SA 4.0).")
        }
    }

    // MARK: Helpers

    private func step(_ number: Int, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text("\(number)")
                .font(.system(.footnote, design: .rounded).bold())
                .frame(width: 22, height: 22)
                .background(Circle().fill(Color.accentColor.opacity(0.15)))
            Text(text).font(.subheadline)
        }
    }

    private func layoutName(_ style: LayoutStyle) -> String {
        switch style {
        case .qwerty: return "QWERTY"
        case .qwertz: return "QWERTZ"
        case .azerty: return "AZERTY"
        }
    }

    private var enabledLanguages: [KeyboardLanguage] {
        languagesRaw.split(separator: ",").compactMap { KeyboardLanguage(rawValue: String($0)) }
    }

    private func binding(for language: KeyboardLanguage) -> Binding<Bool> {
        Binding(
            get: { enabledLanguages.contains(language) },
            set: { on in
                var list = enabledLanguages.filter { $0 != language }
                if on { list.append(language) }
                // At least one language must stay on.
                guard !list.isEmpty else { return }
                languagesRaw = list.map(\.rawValue).joined(separator: ",")
            }
        )
    }
}

#Preview {
    ContentView()
}
