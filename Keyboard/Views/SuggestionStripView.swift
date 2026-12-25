import UIKit
import KeyboardCore

protocol SuggestionStripDelegate: AnyObject {
    func suggestionStrip(_ strip: SuggestionStripView, didSelect suggestion: Suggestion)
}

/// A deliberately slim (30 pt) strip with three slots. The middle slot always shows
/// what the space bar will commit, so your eyes learn one place to look.
final class SuggestionStripView: UIView {
    static let compactHeight: CGFloat = 30

    weak var delegate: SuggestionStripDelegate?
    /// The buttons fill their whole slot, so a 30 pt strip is hit over its full height;
    /// the coloured pills behind them are only decoration.
    private var buttons: [UIButton] = []
    private var pills: [UIView] = []
    private var separators: [UIView] = []
    private var slots: [Suggestion?] = [nil, nil, nil]
    private var theme: Theme = .light

    override init(frame: CGRect) {
        super.init(frame: frame)
        for i in 0..<3 {
            let pill = UIView()
            pill.isUserInteractionEnabled = false
            pill.layer.cornerRadius = 8
            pill.layer.cornerCurve = .continuous
            addSubview(pill)
            pills.append(pill)

            let button = UIButton(type: .custom)
            button.tag = i
            button.titleLabel?.lineBreakMode = .byTruncatingMiddle
            button.titleLabel?.adjustsFontSizeToFitWidth = true
            button.titleLabel?.minimumScaleFactor = 0.7
            button.contentEdgeInsets = UIEdgeInsets(top: 0, left: 10, bottom: 0, right: 10)
            button.addTarget(self, action: #selector(tapped(_:)), for: .touchUpInside)
            addSubview(button)
            buttons.append(button)
        }
        for _ in 0..<2 {
            let line = UIView()
            addSubview(line)
            separators.append(line)
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    func apply(theme: Theme) {
        self.theme = theme
        separators.forEach { $0.backgroundColor = theme.separator }
        render()
    }

    func update(slots newSlots: [Suggestion?]) {
        slots = newSlots + Array(repeating: nil, count: max(0, 3 - newSlots.count))
        render()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let width = bounds.width / 3
        for (i, button) in buttons.enumerated() {
            button.frame = CGRect(x: CGFloat(i) * width, y: 0, width: width, height: bounds.height)
            pills[i].frame = button.frame.insetBy(dx: 4, dy: 3)
        }
        for (i, line) in separators.enumerated() {
            line.frame = CGRect(x: CGFloat(i + 1) * width - 0.5, y: 8, width: 1, height: max(0, bounds.height - 16))
        }
    }

    private func render() {
        for (i, button) in buttons.enumerated() {
            guard let suggestion = slots[i] else {
                button.setTitle(nil, for: .normal)
                pills[i].backgroundColor = .clear
                button.isEnabled = false
                continue
            }
            button.isEnabled = true
            var title = suggestion.text
            var color = theme.label
            var background = UIColor.clear
            var weight: UIFont.Weight = .regular

            switch suggestion.kind {
            case .literal where !suggestion.isPrimary:
                title = "“\(suggestion.text)”"
                color = theme.secondaryLabel
            case .grammar:
                title = "✓ \(suggestion.text)"
                color = UIColor(red: 0.16, green: 0.07, blue: 0.0, alpha: 1)
                background = theme.grammar
                weight = .semibold
            default:
                if suggestion.isPrimary {
                    color = suggestion.kind == .autocorrection ? theme.onAccent : theme.label
                    background = suggestion.kind == .autocorrection ? theme.accent : theme.key.withAlphaComponent(0.6)
                    weight = .semibold
                }
            }
            button.setTitle(title, for: .normal)
            button.setTitleColor(color, for: .normal)
            button.setTitleColor(color.withAlphaComponent(0.5), for: .highlighted)
            button.titleLabel?.font = Theme.roundedFont(size: 16, weight: weight)
            pills[i].backgroundColor = background
        }
        // Separators next to a filled pill look busy; hide them there.
        separators[0].isHidden = pills[0].backgroundColor != .clear || pills[1].backgroundColor != .clear
        separators[1].isHidden = pills[1].backgroundColor != .clear || pills[2].backgroundColor != .clear
    }

    @objc private func tapped(_ sender: UIButton) {
        guard let suggestion = slots[sender.tag] else { return }
        delegate?.suggestionStrip(self, didSelect: suggestion)
    }
}
