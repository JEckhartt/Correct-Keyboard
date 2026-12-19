import UIKit
import KeyboardCore

/// Key clicks and haptics.
///
/// - Haptics need Full Access: iOS silently drops them for keyboards without it.
///   They also follow the system switch Settings › Sounds & Haptics › System Haptics.
/// - The click sound does NOT need Full Access; it follows the system "Keyboard Clicks" switch.
final class Feedback {
    enum Tap: Equatable {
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

    private var keyGenerator = UIImpactFeedbackGenerator(style: .medium)
    private var functionGenerator = UIImpactFeedbackGenerator(style: .medium)
    private let tickGenerator = UIImpactFeedbackGenerator(style: .rigid)

    init() {
        makeGenerators()
    }

    private func makeGenerators() {
        switch strength {
        case .light:
            keyGenerator = UIImpactFeedbackGenerator(style: .light)
            functionGenerator = UIImpactFeedbackGenerator(style: .medium)
        case .medium:
            keyGenerator = UIImpactFeedbackGenerator(style: .medium)
            functionGenerator = UIImpactFeedbackGenerator(style: .rigid)
        case .strong:
            keyGenerator = UIImpactFeedbackGenerator(style: .heavy)
            functionGenerator = UIImpactFeedbackGenerator(style: .heavy)
        }
        prepare()
    }

    private var hapticsPossible: Bool { hasFullAccess && hapticsEnabled }

    func prepare() {
        guard hapticsPossible else { return }
        keyGenerator.prepare()
        functionGenerator.prepare()
        tickGenerator.prepare()
    }

    func keyDown(_ action: KeyAction) {
        switch action {
        case .character, .space: haptic(.key)
        default: haptic(.function)
        }
        if soundsEnabled {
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
        let generator: UIImpactFeedbackGenerator
        switch tap {
        case .key: generator = keyGenerator
        case .function: generator = functionGenerator
        case .tick: generator = tickGenerator
        }
        generator.impactOccurred(intensity: 1.0)
        // Keeps the Taptic Engine awake so the next key taps back without delay.
        generator.prepare()
    }
}
