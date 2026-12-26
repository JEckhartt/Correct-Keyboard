import UIKit

/// Neutral greys on iOS's own keyboard background. What is active or pressed is a step lighter (darker
/// in the light theme) instead of coloured.
/// The background is grey without any tint, so tinted keys clash with it.
struct Theme {
    /// Invisible, but not fully transparent: iOS drops touches on fully transparent spots of a
    /// keyboard, and the gaps between the keys must keep working.
    static let seeThrough = UIColor(white: 1, alpha: 0.001)

    let key: UIColor
    let functionKey: UIColor
    /// The optional number row steps back a little: it is used far less than the letters.
    let numberKey: UIColor
    let keyPressed: UIColor
    let label: UIColor
    let functionLabel: UIColor
    let numberLabel: UIColor
    let accent: UIColor
    let onAccent: UIColor
    let shadow: UIColor
    let secondaryLabel: UIColor
    let separator: UIColor

    static let light = Theme(
        key: .white,
        functionKey: grey(0xB9),
        numberKey: grey(0xF0),
        keyPressed: grey(0x5A),
        label: grey(0x1A),
        functionLabel: grey(0x2C),
        numberLabel: grey(0x3C),
        accent: grey(0x5A),
        onAccent: .white,
        shadow: UIColor(white: 0.45, alpha: 0.45),
        secondaryLabel: grey(0x4C),
        separator: grey(0xA8)
    )

    static let dark = Theme(
        key: grey(0x45),
        functionKey: grey(0x31),
        numberKey: grey(0x38),
        keyPressed: grey(0xC9),
        label: grey(0xF5),
        functionLabel: grey(0xE0),
        numberLabel: grey(0xD6),
        accent: grey(0xC9),
        onAccent: grey(0x14),
        shadow: UIColor(white: 0, alpha: 0.6),
        secondaryLabel: grey(0x9E),
        separator: grey(0x47)
    )

    private static func grey(_ value: Int) -> UIColor { UIColor(white: CGFloat(value) / 255, alpha: 1) }

    static func roundedFont(size: CGFloat, weight: UIFont.Weight) -> UIFont {
        let base = UIFont.systemFont(ofSize: size, weight: weight)
        guard let descriptor = base.fontDescriptor.withDesign(.rounded) else { return base }
        return UIFont(descriptor: descriptor, size: size)
    }
}
