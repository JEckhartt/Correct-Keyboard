import Foundation

/// iOS moves the cursor in UTF-16 units, people move it in characters.
public enum CursorStep {
    /// Steps beyond the text we can see (iOS shows a keyboard only part of it) count as one unit each.
    public static func utf16Offset(steps: Int, before: String?, after: String?) -> Int {
        let distance = abs(steps)
        let passed = steps > 0 ? Array((after ?? "").prefix(distance)) : Array((before ?? "").suffix(distance))
        let units = passed.reduce(0) { $0 + String($1).utf16.count } + distance - passed.count
        return steps > 0 ? units : -units
    }
}
