import UIKit
import KeyboardCore

protocol SettingsPanelDelegate: AnyObject {
    func settingsPanelDidChange(_ panel: SettingsPanelView)
    func settingsPanelDidClose(_ panel: SettingsPanelView)
    /// The words the user kept by undoing a correction.
    func settingsPanelLearnedWords(_ panel: SettingsPanelView) -> [String]
    func settingsPanel(_ panel: SettingsPanelView, forget word: String)
}

/// Settings inside the keyboard itself. These always work, also without
/// Full Access and also when the app's settings cannot reach the keyboard.
final class SettingsPanelView: UIView {
    weak var delegate: SettingsPanelDelegate?

    private let settings: KeyboardSettings
    private let header = UIView()
    private let titleLabel = UILabel()
    private let doneButton = UIButton(type: .custom)
    private let scroll = UIScrollView()
    private let stack = UIStackView()
    private var theme: Theme = .light
    private var status = KeyboardSyncStatus()

    init(settings: KeyboardSettings) {
        self.settings = settings
        super.init(frame: .zero)

        titleLabel.text = "Instellingen"
        titleLabel.font = Theme.roundedFont(size: 17, weight: .bold)
        doneButton.setTitle("Klaar", for: .normal)
        doneButton.titleLabel?.font = Theme.roundedFont(size: 16, weight: .semibold)
        doneButton.layer.cornerRadius = 10
        doneButton.layer.cornerCurve = .continuous
        doneButton.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            self.delegate?.settingsPanelDidClose(self)
        }, for: .touchUpInside)
        header.addSubview(titleLabel)
        header.addSubview(doneButton)
        addSubview(header)

        stack.axis = .vertical
        stack.spacing = 0
        scroll.addSubview(stack)
        scroll.alwaysBounceVertical = true
        addSubview(scroll)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func layoutSubviews() {
        super.layoutSubviews()
        let headerHeight: CGFloat = 44
        header.frame = CGRect(x: 0, y: 0, width: bounds.width, height: headerHeight)
        titleLabel.frame = CGRect(x: 16, y: 0, width: bounds.width / 2, height: headerHeight)
        doneButton.frame = CGRect(x: bounds.width - 88, y: 5, width: 76, height: headerHeight - 8)
        scroll.frame = CGRect(x: 0, y: headerHeight, width: bounds.width, height: bounds.height - headerHeight)
        let size = stack.systemLayoutSizeFitting(CGSize(width: bounds.width - 24, height: UIView.layoutFittingCompressedSize.height),
                                                 withHorizontalFittingPriority: .required,
                                                 verticalFittingPriority: .fittingSizeLevel)
        stack.frame = CGRect(x: 12, y: 0, width: bounds.width - 24, height: size.height)
        scroll.contentSize = CGSize(width: bounds.width, height: size.height + 12)
    }

    func reload(theme: Theme, status: KeyboardSyncStatus) {
        self.theme = theme
        self.status = status
        backgroundColor = .clear
        titleLabel.textColor = theme.label
        doneButton.backgroundColor = theme.accent
        doneButton.setTitleColor(theme.onAccent, for: .normal)
        stack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        buildRows()
        setNeedsLayout()
    }

    // MARK: - Rows

    private func buildRows() {
        section("Typen")
        toggle("Autocorrectie", settings.autocorrect) { [unowned self] in settings.autocorrect = $0 }
        toggle("Voorstellen", settings.suggestions) { [unowned self] in settings.suggestions = $0 }
        toggle("Automatische hoofdletters", settings.autoCapitalize) { [unowned self] in settings.autoCapitalize = $0 }
        toggle("Dubbele spatie = punt", settings.doubleSpacePeriod) { [unowned self] in settings.doubleSpacePeriod = $0 }

        section("Indeling")
        barModeRow()
        toggle("Cijferrij", settings.numberRow) { [unowned self] in settings.numberRow = $0 }

        section("Talen")
        for language in KeyboardLanguage.allCases {
            let enabled = settings.languages.contains(language)
            toggle(language.displayName, enabled) { [unowned self] on in
                var list = settings.languages.filter { $0 != language }
                if on { list.append(language) }
                if list.isEmpty {
                    // At least one language stays on: undo the switch.
                    reload(theme: theme, status: status)
                    return
                }
                settings.languages = list
            }
        }

        toggle("Taal zelf herkennen", settings.autoLanguage) { [unowned self] in settings.autoLanguage = $0 }

        section("Feedback")
        toggle("Haptiek", settings.haptics) { [unowned self] in settings.haptics = $0 }
        segmented("Sterkte", HapticStrength.allCases.map(\.displayName),
                  selected: HapticStrength.allCases.firstIndex(of: settings.hapticStrength) ?? 1) { [unowned self] index in
            settings.hapticStrength = HapticStrength.allCases[index]
        }
        toggle("Klikgeluid", settings.sounds) { [unowned self] in settings.sounds = $0 }
        note(status.fullAccess
             ? "Voel je niets? Zet ‘Systeemhaptiek’ aan in Instellingen › Geluiden en haptiek. Het klikgeluid volgt ‘Toetsenbordklikken’ daar."
             : "Haptiek en klikgeluid werken alleen met volledige toegang: iOS blokkeert trillen en geluid voor toetsenborden zonder.")

        learnedWords()

        section("Verbinding met de app")
        let statusLabel = UILabel()
        statusLabel.numberOfLines = 0
        statusLabel.font = Theme.roundedFont(size: 13, weight: .regular)
        statusLabel.textColor = theme.secondaryLabel
        statusLabel.text = Self.statusText(self.status)
        statusLabel.accessibilityIdentifier = "syncStatus"
        let wrapper = UIView()
        statusLabel.translatesAutoresizingMaskIntoConstraints = false
        wrapper.addSubview(statusLabel)
        NSLayoutConstraint.activate([
            statusLabel.leadingAnchor.constraint(equalTo: wrapper.leadingAnchor, constant: 4),
            statusLabel.trailingAnchor.constraint(equalTo: wrapper.trailingAnchor, constant: -4),
            statusLabel.topAnchor.constraint(equalTo: wrapper.topAnchor, constant: 14),
            statusLabel.bottomAnchor.constraint(equalTo: wrapper.bottomAnchor, constant: -8)
        ])
        stack.addArrangedSubview(wrapper)
    }

    static func statusText(_ status: KeyboardSyncStatus) -> String {
        var lines: [String] = []
        if status.connected, let seen = status.appSeenAt {
            let date = Date(timeIntervalSince1970: seen).formatted(date: .abbreviated, time: .shortened)
            lines.append("✓ Verbonden met de Correct-app (app laatst gezien \(date)). Wijzigingen gaan beide kanten op.")
        } else if !status.fullAccess, status.appSeenAt != nil {
            lines.append("Volledige toegang staat uit. Wijzigingen uit de app komen hier aan, maar wat je hier wijzigt bereikt de app niet. "
                + "Aanzetten: Instellingen › Algemeen › Toetsenbord › Toetsenborden › Correct › Sta volledige toegang toe.")
        } else if !status.fullAccess {
            lines.append("Volledige toegang staat uit, dus de app kan het toetsenbord niet bereiken. De instellingen hier werken wel. "
                + "Aanzetten: Instellingen › Algemeen › Toetsenbord › Toetsenborden › Correct › Sta volledige toegang toe.")
        } else if status.reachable.isEmpty {
            lines.append("Deze installatie heeft geen gedeelde App Group, dus de app kan het toetsenbord niet bereiken. De instellingen hier werken wel.")
        } else {
            lines.append("Nog geen contact met de app: open de Correct-app één keer en kom dan terug.")
        }
        lines.append("")
        lines.append("Volledige toegang: \(status.fullAccess ? "aan" : "uit")")
        lines.append("App Groups: \(status.candidates.isEmpty ? "geen" : status.candidates.joined(separator: ", "))")
        lines.append("Bereikbaar: \(status.reachable.isEmpty ? "geen" : status.reachable.joined(separator: ", "))")
        lines.append("Instellingenbestand: \(status.readable.isEmpty ? "niet gevonden" : status.readable.joined(separator: ", "))")
        return lines.joined(separator: "\n")
    }

    private func section(_ title: String) {
        let label = UILabel()
        label.text = title.uppercased()
        label.font = Theme.roundedFont(size: 12, weight: .bold)
        label.textColor = theme.secondaryLabel
        label.translatesAutoresizingMaskIntoConstraints = false
        let wrapper = UIView()
        wrapper.addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: wrapper.leadingAnchor, constant: 4),
            label.trailingAnchor.constraint(equalTo: wrapper.trailingAnchor),
            label.topAnchor.constraint(equalTo: wrapper.topAnchor, constant: 14),
            label.bottomAnchor.constraint(equalTo: wrapper.bottomAnchor, constant: -6)
        ])
        stack.addArrangedSubview(wrapper)
    }

    private func row(_ title: String, control: UIView) {
        let rowView = UIView()
        rowView.backgroundColor = theme.key
        rowView.layer.cornerRadius = 10
        rowView.layer.cornerCurve = .continuous
        let label = UILabel()
        label.text = title
        label.font = Theme.roundedFont(size: 16, weight: .regular)
        label.textColor = theme.label
        label.adjustsFontSizeToFitWidth = true
        label.minimumScaleFactor = 0.75
        [label, control].forEach {
            $0.translatesAutoresizingMaskIntoConstraints = false
            rowView.addSubview($0)
        }
        NSLayoutConstraint.activate([
            rowView.heightAnchor.constraint(equalToConstant: 46),
            label.leadingAnchor.constraint(equalTo: rowView.leadingAnchor, constant: 14),
            label.centerYAnchor.constraint(equalTo: rowView.centerYAnchor),
            label.trailingAnchor.constraint(lessThanOrEqualTo: control.leadingAnchor, constant: -10),
            control.trailingAnchor.constraint(equalTo: rowView.trailingAnchor, constant: -12),
            control.centerYAnchor.constraint(equalTo: rowView.centerYAnchor)
        ])
        let spacer = UIView()
        spacer.heightAnchor.constraint(equalToConstant: 4).isActive = true
        stack.addArrangedSubview(rowView)
        stack.addArrangedSubview(spacer)
    }

    private func toggle(_ title: String, _ value: Bool, onChange: @escaping (Bool) -> Void) {
        let control = UISwitch()
        control.accessibilityLabel = title
        control.isOn = value
        // Keeps iOS's own green: a grey switch looks switched off.
        control.addAction(UIAction { [weak self, weak control] _ in
            guard let self, let control else { return }
            onChange(control.isOn)
            self.delegate?.settingsPanelDidChange(self)
        }, for: .valueChanged)
        row(title, control: control)
    }

    private func barModeRow() {
        segmented("Voorstellenbalk", ["Smal", "Geen"], selected: settings.barMode == .compact ? 0 : 1) { [unowned self] index in
            settings.barMode = index == 0 ? .compact : .hidden
        }
    }

    private func segmented(_ title: String, _ items: [String], selected: Int, onChange: @escaping (Int) -> Void) {
        let control = UISegmentedControl(items: items)
        control.accessibilityLabel = title
        control.selectedSegmentIndex = selected
        control.selectedSegmentTintColor = theme.accent
        control.setTitleTextAttributes([.foregroundColor: theme.onAccent], for: .selected)
        control.setTitleTextAttributes([.foregroundColor: theme.label], for: .normal)
        control.addAction(UIAction { [weak self, weak control] _ in
            guard let self, let control else { return }
            onChange(control.selectedSegmentIndex)
            self.delegate?.settingsPanelDidChange(self)
        }, for: .valueChanged)
        row(title, control: control)
    }

    /// More than this is no longer a list anyone reads, and every row costs memory.
    private static let mostWords = 150

    private func learnedWords() {
        section("Geleerde woorden")
        let words = delegate?.settingsPanelLearnedWords(self) ?? []
        guard !words.isEmpty else {
            note("Nog geen. Zet je een verbetering terug met backspace, dan onthoudt Correct jouw woord en verschijnt het hier.")
            return
        }
        for word in words.prefix(SettingsPanelView.mostWords) {
            let button = UIButton(type: .system)
            button.setImage(UIImage(systemName: "xmark"), for: .normal)
            button.tintColor = theme.secondaryLabel
            button.accessibilityLabel = "Vergeet \(word)"
            button.addAction(UIAction { [weak self] _ in
                guard let self else { return }
                self.delegate?.settingsPanel(self, forget: word)
                self.reload(theme: self.theme, status: self.status)
            }, for: .touchUpInside)
            NSLayoutConstraint.activate([
                button.widthAnchor.constraint(equalToConstant: 44),
                button.heightAnchor.constraint(equalToConstant: 44)
            ])
            row(word, control: button)
        }
        let more = words.count - SettingsPanelView.mostWords
        note((more > 0 ? "En nog \(more). " : "") + "Deze woorden verbetert Correct niet. Tik op ✕ om er een te vergeten. Ze blijven in het toetsenbord en worden met geen enkele app gedeeld.")
    }

    private func note(_ text: String) {
        let label = UILabel()
        label.numberOfLines = 0
        label.text = text
        label.font = Theme.roundedFont(size: 13, weight: .regular)
        label.textColor = theme.secondaryLabel
        label.translatesAutoresizingMaskIntoConstraints = false
        let wrapper = UIView()
        wrapper.addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: wrapper.leadingAnchor, constant: 4),
            label.trailingAnchor.constraint(equalTo: wrapper.trailingAnchor, constant: -4),
            label.topAnchor.constraint(equalTo: wrapper.topAnchor, constant: 2),
            label.bottomAnchor.constraint(equalTo: wrapper.bottomAnchor, constant: -4)
        ])
        stack.addArrangedSubview(wrapper)
    }
}
