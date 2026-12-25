import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// Where the enlarged letter appears while a key is held down: right above the key,
/// so the finger doesn't cover it.
public enum KeyPreview {
    static let extraWidth: CGFloat = 16
    static let maxHeight: CGFloat = 50
    /// Lower than this and a letter would no longer fit.
    static let minHeight: CGFloat = 26
    static let gap: CGFloat = 2

    /// `top` is the highest y that is still visible: iOS clips everything above the keyboard's own
    /// top edge. Returns nil when there is no room above the key (the top row without a suggestion strip).
    public static func frame(above key: CGRect, in bounds: CGRect, top: CGFloat) -> CGRect? {
        let height = min(maxHeight, key.minY - gap - top)
        guard height >= minHeight else { return nil }
        let width = key.width + extraWidth
        let x = min(max(key.midX - width / 2, bounds.minX), bounds.maxX - width)
        return CGRect(x: x, y: key.minY - gap - height, width: width, height: height)
    }
}
