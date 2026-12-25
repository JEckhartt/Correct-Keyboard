import UIKit

/// Correct's own look: rounded slate keys and a teal accent, on iOS's own keyboard background.
struct Theme {
    /// Invisible, but not fully transparent: iOS drops touches on fully transparent spots of a
    /// keyboard, and the gaps between the keys must keep working.
    static let seeThrough = UIColor(white: 1, alpha: 0.001)

    let key: UIColor
    let functionKey: UIColor
    let keyPressed: UIColor
    let label: UIColor
    let functionLabel: UIColor
    let accent: UIColor
    let onAccent: UIColor
    let shadow: UIColor
    let secondaryLabel: UIColor
    let separator: UIColor
    let grammar: UIColor

    static let light = Theme(
        key: .white,
        functionKey: UIColor(red: 0.70, green: 0.74, blue: 0.80, alpha: 1),
        keyPressed: UIColor(red: 0.04, green: 0.50, blue: 0.45, alpha: 1),
        label: UIColor(red: 0.10, green: 0.12, blue: 0.16, alpha: 1),
        functionLabel: UIColor(red: 0.20, green: 0.23, blue: 0.29, alpha: 1),
        accent: UIColor(red: 0.04, green: 0.50, blue: 0.45, alpha: 1),
        onAccent: .white,
        shadow: UIColor(red: 0.45, green: 0.49, blue: 0.56, alpha: 0.45),
        secondaryLabel: UIColor(red: 0.28, green: 0.32, blue: 0.39, alpha: 1),
        separator: UIColor(red: 0.70, green: 0.74, blue: 0.80, alpha: 1),
        grammar: UIColor(red: 0.93, green: 0.49, blue: 0.16, alpha: 1)
    )

    static let dark = Theme(
        key: UIColor(red: 0.20, green: 0.22, blue: 0.26, alpha: 1),
        functionKey: UIColor(red: 0.13, green: 0.14, blue: 0.17, alpha: 1),
        keyPressed: UIColor(red: 0.12, green: 0.72, blue: 0.64, alpha: 1),
        label: UIColor(white: 0.96, alpha: 1),
        functionLabel: UIColor(white: 0.85, alpha: 1),
        accent: UIColor(red: 0.12, green: 0.72, blue: 0.64, alpha: 1),
        onAccent: UIColor(red: 0.03, green: 0.10, blue: 0.09, alpha: 1),
        shadow: UIColor(white: 0, alpha: 0.6),
        secondaryLabel: UIColor(white: 0.62, alpha: 1),
        separator: UIColor(white: 0.28, alpha: 1),
        grammar: UIColor(red: 1.0, green: 0.62, blue: 0.30, alpha: 1)
    )

    static func roundedFont(size: CGFloat, weight: UIFont.Weight) -> UIFont {
        let base = UIFont.systemFont(ofSize: size, weight: weight)
        guard let descriptor = base.fontDescriptor.withDesign(.rounded) else { return base }
        return UIFont(descriptor: descriptor, size: size)
    }
}
