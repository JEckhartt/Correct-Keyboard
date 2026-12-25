import UIKit
import KeyboardCore

/// Key clicks and haptics. iOS only plays either for a keyboard with Full Access.
///
/// Haptics also follow the system switch Settings › Sounds & Haptics › System Haptics,
/// and the click follows "Keyboard Clicks" there.
final class Feedback {
    enum Tap: CaseIterable {
        /// Letters and space.
        case key
        /// Backspace, shift, return and other function keys.
        case function
        /// Small confirmations: a suggestion picked, the cursor moved.
        case tick
    }

    var hapticsEnabled = true
    var soundsEnabled = false
    var hasFullAccess = false
    var strength: HapticStrength = .medium {
        didSet { if strength != oldValue { makeGenerators() } }
    }

    /// Test hooks: what actually gets played.
    var playHaptic: ((Tap, HapticStrength) -> Void)?
    var playClick: (() -> Void)?

    private var generators: [Tap: UIImpactFeedbackGenerator] = [:]

    init() {
        makeGenerators()
    }

    /// Which tap belongs to which strength.
    static func impact(for tap: Tap, strength: HapticStrength) -> (style: UIImpactFeedbackGenerator.FeedbackStyle, intensity: CGFloat) {
        switch (tap, strength) {
        case (.key, .light): return (.light, 1)
        case (.key, .medium): return (.medium, 1)
        case (.key, .strong): return (.heavy, 1)
        case (.function, .light): return (.medium, 1)
        case (.function, .medium): return (.rigid, 1)
        case (.function, .strong): return (.heavy, 1)
        // Ticks come in quick series (dragging the cursor), so they stay below the key tap.
        case (.tick, .light): return (.light, 0.5)
        case (.tick, .medium): return (.light, 0.8)
        case (.tick, .strong): return (.medium, 0.8)
        }
    }

    private func makeGenerators() {
        for tap in Tap.allCases {
            generators[tap] = UIImpactFeedbackGenerator(style: Self.impact(for: tap, strength: strength).style)
        }
        prepare()
    }

    private var hapticsPossible: Bool { hasFullAccess && hapticsEnabled }

    func prepare() {
        guard hapticsPossible else { return }
        generators.values.forEach { $0.prepare() }
    }

    func keyDown(_ action: KeyAction) {
        switch action {
        case .character, .space: haptic(.key)
        default: haptic(.function)
        }
        if soundsEnabled, hasFullAccess {
            if let playClick { playClick() } else { UIDevice.current.playInputClick() }
        }
    }

    func tick() {
        haptic(.tick)
    }

    /// One tap at the current strength, e.g. right after the user changes the haptics setting.
    func sample() {
        haptic(.key)
    }

    private func haptic(_ tap: Tap) {
        guard hapticsPossible else { return }
        if let playHaptic { return playHaptic(tap, strength) }
        guard let generator = generators[tap] else { return }
        generator.impactOccurred(intensity: Self.impact(for: tap, strength: strength).intensity)
        // Keeps the Taptic Engine awake so the next key taps back without delay.
        generator.prepare()
    }
}
