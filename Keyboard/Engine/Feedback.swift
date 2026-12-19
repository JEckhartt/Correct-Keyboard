import UIKit
import KeyboardCore

/// Key clicks and haptics. Both only work when the user has granted Full Access.
final class Feedback {
    private let light = UIImpactFeedbackGenerator(style: .light)
    private let soft = UIImpactFeedbackGenerator(style: .soft)
    var hapticsEnabled = true
    var soundsEnabled = false
    var hasFullAccess = false

    func prepare() {
        guard hasFullAccess, hapticsEnabled else { return }
        light.prepare()
        soft.prepare()
    }

    func keyDown(_ action: KeyAction) {
        guard hasFullAccess else { return }
        if hapticsEnabled {
            switch action {
            case .character, .space: light.impactOccurred(intensity: 0.6)
            default: soft.impactOccurred(intensity: 0.8)
            }
        }
        if soundsEnabled {
            UIDevice.current.playInputClick()
        }
    }

    func tick() {
        guard hasFullAccess, hapticsEnabled else { return }
        soft.impactOccurred(intensity: 0.4)
    }
}
