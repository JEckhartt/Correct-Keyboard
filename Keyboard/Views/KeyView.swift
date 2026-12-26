import UIKit
import KeyboardCore

/// One key. Purely visual: all touch handling lives in `KeysView`.
final class KeyView: UIView {
    var spec: KeySpec
    let isNumberRow: Bool
    private let label = UILabel()
    private let icon = UIImageView()
    private let hintLabel = UILabel()
    private var theme: Theme = .light

    var isPressed = false { didSet { if isPressed != oldValue { applyStyle() } } }
    /// Function keys that are "on" (shift, caps lock) use the accent colour.
    var isActive = false { didSet { if isActive != oldValue { applyStyle() } } }
    /// What a VoiceOver double-tap does.
    var onActivate: (() -> Void)?
    var isPrimaryAction = false { didSet { if isPrimaryAction != oldValue { applyStyle() } } }

    init(spec: KeySpec, isNumberRow: Bool) {
        self.spec = spec
        self.isNumberRow = isNumberRow
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        isAccessibilityElement = true
        accessibilityTraits = .keyboardKey
        layer.cornerRadius = 9
        layer.cornerCurve = .continuous
        layer.shadowOffset = CGSize(width: 0, height: 1)
        layer.shadowRadius = 0
        layer.shadowOpacity = 1

        label.textAlignment = .center
        label.adjustsFontSizeToFitWidth = true
        label.minimumScaleFactor = 0.5
        icon.contentMode = .center
        hintLabel.font = Theme.roundedFont(size: 11, weight: .semibold)
        hintLabel.textAlignment = .right
        [label, icon, hintLabel].forEach(addSubview)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func accessibilityActivate() -> Bool {
        guard let onActivate else { return false }
        onActivate()
        return true
    }

    var isFunctionKey: Bool {
        switch spec.action {
        case .character, .space: return false
        default: return true
        }
    }

    func configure(theme: Theme, title: String?, symbol: String?, fontSize: CGFloat? = nil, hint: String? = nil) {
        self.theme = theme
        label.text = title
        let size = fontSize ?? (isNumberRow ? 18 : (spec.isCharacter ? 23 : 16))
        label.font = Theme.roundedFont(size: size, weight: spec.isCharacter ? .regular : .medium)
        if let symbol {
            let config = UIImage.SymbolConfiguration(pointSize: 18, weight: .medium)
            icon.image = UIImage(systemName: symbol, withConfiguration: config)
        } else {
            icon.image = nil
        }
        hintLabel.text = hint
        hintLabel.isHidden = hint == nil
        applyStyle()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        label.frame = bounds.insetBy(dx: 3, dy: 0)
        icon.frame = bounds
        hintLabel.frame = CGRect(x: 2, y: 2, width: bounds.width - 5, height: 13)
        layer.shadowPath = UIBezierPath(roundedRect: bounds, cornerRadius: 9).cgPath
    }

    private func applyStyle() {
        let highlighted = isPressed || isActive || isPrimaryAction
        let base: UIColor
        if isPressed {
            base = theme.keyPressed
        } else if isActive || isPrimaryAction {
            base = theme.accent
        } else {
            base = isFunctionKey ? theme.functionKey : (isNumberRow ? theme.numberKey : theme.key)
        }
        backgroundColor = base
        let fg = highlighted ? theme.onAccent : (isFunctionKey ? theme.functionLabel : (isNumberRow ? theme.numberLabel : theme.label))
        label.textColor = fg
        icon.tintColor = fg
        hintLabel.textColor = highlighted ? theme.onAccent : theme.functionLabel
        layer.shadowColor = theme.shadow.cgColor
    }
}
