import UIKit
import KeyboardCore

enum ShiftState {
    case off, once, locked
}

protocol KeysViewDelegate: AnyObject {
    func keysView(_ view: KeysView, didTrigger action: KeyAction)
    func keysView(_ view: KeysView, keyDown action: KeyAction)
    func keysViewDeleteWord(_ view: KeysView)
    /// Long press on the emoji key.
    func keysViewOpenSettings(_ view: KeysView)
    func keysView(_ view: KeysView, moveCursorBy offset: Int)
    func keysView(_ view: KeysView, switchLanguageForward forward: Bool)
    func keysView(_ view: KeysView, globeTouchedFrom keyView: UIView, with event: UIEvent?)
}

/// What the keys should show right now.
struct KeysDisplay: Equatable {
    var shift: ShiftState = .off
    var spaceTitle: String = ""
    /// Shown on the space bar instead of the title when the suggestion strip is hidden.
    var spacePreview: String?
    var returnTitle: String?
    var returnSymbol: String? = "return"
    var returnIsPrimary = false
}

/// Lays out the keys and handles every touch on them in one place, which lets us
/// use gap-free hit areas, typing roll-over, accent pop-ups, a space-bar trackpad
/// and space-bar swipes for switching languages.
final class KeysView: UIView {
    weak var delegate: KeysViewDelegate?

    private(set) var layout = KeyboardLayout(rows: [])
    private var theme: Theme = .light
    private var display = KeysDisplay()
    private var keyViews: [[KeyView]] = []
    private var touchFrames: [[CGRect]] = []
    private let accentPopup = AccentPopupView()

    private enum Mode { case normal, accent, trackpad, repeating }

    private final class TouchInfo {
        var row: Int
        var index: Int
        let start: CGPoint
        let startTime: TimeInterval
        var mode: Mode = .normal
        var timer: Timer?
        var committed = false
        var trackX: CGFloat = 0
        var repeats = 0

        init(row: Int, index: Int, start: CGPoint, startTime: TimeInterval) {
            self.row = row
            self.index = index
            self.start = start
            self.startTime = startTime
        }
    }

    private var touchInfo: [UITouch: TouchInfo] = [:]

    // Tuning
    private let longPressDelay: TimeInterval = 0.38
    private let repeatDelay: TimeInterval = 0.45
    private let repeatInterval: TimeInterval = 0.08
    private let trackpadStep: CGFloat = 9
    private let swipeDistance: CGFloat = 55

    override init(frame: CGRect) {
        super.init(frame: frame)
        isMultipleTouchEnabled = true
        accentPopup.isHidden = true
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    // MARK: - Configuration

    func update(layout newLayout: KeyboardLayout, theme newTheme: Theme) {
        let themeChanged = newTheme.background != theme.background
        theme = newTheme
        if newLayout != layout || keyViews.isEmpty {
            layout = newLayout
            cancelAllTouches()
            keyViews.flatMap { $0 }.forEach { $0.removeFromSuperview() }
            keyViews = layout.rows.map { row in
                row.keys.map { spec in
                    let view = KeyView(spec: spec, isNumberRow: row.isNumberRow)
                    addSubview(view)
                    return view
                }
            }
            if accentPopup.superview == nil { addSubview(accentPopup) } else { bringSubviewToFront(accentPopup) }
            setNeedsLayout()
            refreshLabels()
        } else if themeChanged {
            refreshLabels()
        }
    }

    var testDisplay: KeysDisplay { display }

    func apply(_ newDisplay: KeysDisplay) {
        guard newDisplay != display else { return }
        display = newDisplay
        refreshLabels()
    }

    private func refreshLabels() {
        for row in keyViews {
            for key in row { configure(key) }
        }
    }

    private func configure(_ key: KeyView) {
        switch key.spec.action {
        case .character(let c):
            let shifted = display.shift != .off && c.count == 1 && c.first!.isLetter
            key.configure(theme: theme, title: shifted ? c.uppercased() : c, symbol: nil)
        case .shift:
            let symbol: String
            switch display.shift {
            case .off: symbol = "shift"
            case .once: symbol = "shift.fill"
            case .locked: symbol = "capslock.fill"
            }
            key.configure(theme: theme, title: nil, symbol: symbol)
            key.isActive = display.shift == .locked
        case .backspace:
            key.configure(theme: theme, title: nil, symbol: "delete.left")
        case .space:
            let title = display.spacePreview.map { "→ \($0)" } ?? display.spaceTitle
            key.configure(theme: theme, title: title, symbol: nil, fontSize: 15)
        case .returnKey:
            key.configure(theme: theme, title: display.returnTitle, symbol: display.returnTitle == nil ? display.returnSymbol : nil, fontSize: 15)
            key.isPrimaryAction = display.returnIsPrimary
        case .page(let page):
            let title: String
            switch page {
            case .letters: title = "ABC"
            case .numbers: title = "123"
            case .symbols: title = "#+="
            }
            key.configure(theme: theme, title: title, symbol: nil, fontSize: 15)
        case .emoji:
            key.configure(theme: theme, title: nil, symbol: "face.smiling", hint: "⚙︎")
        case .globe:
            key.configure(theme: theme, title: nil, symbol: "globe")
        }
    }

    // MARK: - Layout

    private let sidePadding: CGFloat = 2
    private let gapX: CGFloat = 3
    private let gapY: CGFloat = 6
    private let topPadding: CGFloat = 3
    private let bottomPadding: CGFloat = 2

    override func layoutSubviews() {
        super.layoutSubviews()
        // iOS lays the keyboard out inside its slide-up animation. Without this, freshly made keys
        // animate from a zero frame and show stretched for a moment.
        UIView.performWithoutAnimation { layoutKeys() }
    }

    private func layoutKeys() {
        guard !layout.rows.isEmpty, bounds.width > 0 else { return }
        let unit = (bounds.width - 2 * sidePadding) / CGFloat(KeyboardLayout.unitsPerRow)
        let rowUnit = (bounds.height - topPadding - bottomPadding) / CGFloat(layout.totalHeight)
        var y = topPadding
        touchFrames = []

        for (r, row) in layout.rows.enumerated() {
            let height = CGFloat(row.height) * rowUnit
            let rowWidth = CGFloat(row.totalWidth) * unit
            var x = sidePadding + (bounds.width - 2 * sidePadding - rowWidth) / 2
            var frames: [CGRect] = []
            for (i, spec) in row.keys.enumerated() {
                let width = CGFloat(spec.width) * unit
                let frame = CGRect(x: x, y: y, width: width, height: height)
                keyViews[r][i].frame = frame.insetBy(dx: gapX / 2, dy: gapY / 2)
                frames.append(frame)
                x += width
            }
            // No dead zones: edge keys own the space up to the screen edge.
            if !frames.isEmpty {
                frames[0].size.width += frames[0].minX
                frames[0].origin.x = 0
                let last = frames.count - 1
                frames[last].size.width = bounds.width - frames[last].minX
            }
            if r == 0 { frames = frames.map { CGRect(x: $0.minX, y: 0, width: $0.width, height: $0.maxY) } }
            if r == layout.rows.count - 1 {
                frames = frames.map { CGRect(x: $0.minX, y: $0.minY, width: $0.width, height: bounds.height - $0.minY) }
            }
            touchFrames.append(frames)
            y += height
        }
    }

    private func keyIndex(at point: CGPoint) -> (row: Int, index: Int)? {
        guard !touchFrames.isEmpty else { return nil }
        let row = touchFrames.firstIndex { frames in
            guard let f = frames.first else { return false }
            return point.y >= f.minY && point.y < f.maxY
        } ?? (point.y < 0 ? 0 : touchFrames.count - 1)
        let frames = touchFrames[row]
        if let hit = frames.firstIndex(where: { point.x >= $0.minX && point.x < $0.maxX }) {
            return (row, hit)
        }
        // Between keys of a centred row: take the nearest one.
        let nearest = frames.indices.min { abs(frames[$0].midX - point.x) < abs(frames[$1].midX - point.x) }
        return nearest.map { (row, $0) }
    }

    // MARK: - Touches

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            let point = touch.location(in: self)
            guard let (row, index) = keyIndex(at: point) else { continue }

            // Roll-over: a new finger lands before the previous one lifted. Commit the earlier key now
            // so fast two-thumb typing never drops or reorders letters.
            for (_, other) in touchInfo where other.mode == .normal && !other.committed {
                let otherKey = keyViews[other.row][other.index]
                if otherKey.spec.isCharacter {
                    other.timer?.invalidate()
                    other.committed = true
                    otherKey.isPressed = false
                    delegate?.keysView(self, didTrigger: otherKey.spec.action)
                }
            }

            let info = TouchInfo(row: row, index: index, start: point, startTime: touch.timestamp)
            touchInfo[touch] = info
            let key = keyViews[row][index]
            key.isPressed = true
            delegate?.keysView(self, keyDown: key.spec.action)

            switch key.spec.action {
            case .backspace:
                delegate?.keysView(self, didTrigger: .backspace)
                info.committed = true
                info.timer = Timer.scheduledTimer(withTimeInterval: repeatDelay, repeats: false) { [weak self, weak info] _ in
                    guard let self, let info else { return }
                    info.mode = .repeating
                    info.timer = Timer.scheduledTimer(withTimeInterval: self.repeatInterval, repeats: true) { [weak self, weak info] _ in
                        guard let self, let info else { return }
                        info.repeats += 1
                        // After a moment, speed up from characters to whole words.
                        if info.repeats <= 14 {
                            self.delegate?.keysView(self, didTrigger: .backspace)
                        } else if info.repeats % 3 == 0 {
                            self.delegate?.keysViewDeleteWord(self)
                        }
                    }
                }
            case .shift:
                delegate?.keysView(self, didTrigger: .shift)
                info.committed = true
            case .globe:
                delegate?.keysView(self, globeTouchedFrom: key, with: event)
                info.committed = true
            case .character:
                if !key.spec.alternates.isEmpty {
                    info.timer = Timer.scheduledTimer(withTimeInterval: longPressDelay, repeats: false) { [weak self, weak info] _ in
                        guard let self, let info, info.mode == .normal, !info.committed else { return }
                        self.showAccents(for: info)
                    }
                }
            case .space:
                info.timer = Timer.scheduledTimer(withTimeInterval: longPressDelay, repeats: false) { [weak self, weak info] _ in
                    guard let self, let info, info.mode == .normal else { return }
                    self.beginTrackpad(info)
                }
            case .emoji:
                info.timer = Timer.scheduledTimer(withTimeInterval: longPressDelay + 0.1, repeats: false) { [weak self, weak info] _ in
                    guard let self, let info, info.mode == .normal, !info.committed else { return }
                    info.committed = true
                    self.keyViews[info.row][info.index].isPressed = false
                    self.delegate?.keysViewOpenSettings(self)
                }
            default:
                break
            }
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            guard let info = touchInfo[touch] else { continue }
            let point = touch.location(in: self)
            let startKey = keyViews[info.row][info.index]

            switch info.mode {
            case .accent:
                accentPopup.select(atX: convert(point, to: accentPopup).x)
            case .trackpad:
                let steps = Int((point.x - info.trackX) / trackpadStep)
                if steps != 0 {
                    delegate?.keysView(self, moveCursorBy: steps)
                    info.trackX += CGFloat(steps) * trackpadStep
                }
            case .repeating:
                break
            case .normal:
                switch startKey.spec.action {
                case .globe:
                    delegate?.keysView(self, globeTouchedFrom: startKey, with: event)
                case .space:
                    // A clear sideways move is a swipe, not the start of a trackpad hold.
                    if abs(point.x - info.start.x) > 30 { info.timer?.invalidate() }
                case .character where !info.committed:
                    // The letter typed is the one under the finger when it lifts.
                    if let (row, index) = keyIndex(at: point), (row, index) != (info.row, info.index),
                       keyViews[row][index].spec.isCharacter {
                        startKey.isPressed = false
                        info.timer?.invalidate()
                        info.row = row
                        info.index = index
                        let key = keyViews[row][index]
                        key.isPressed = true
                        if !key.spec.alternates.isEmpty {
                            info.timer = Timer.scheduledTimer(withTimeInterval: longPressDelay, repeats: false) { [weak self, weak info] _ in
                                guard let self, let info, info.mode == .normal, !info.committed else { return }
                                self.showAccents(for: info)
                            }
                        }
                    }
                default:
                    break
                }
            }
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            guard let info = touchInfo.removeValue(forKey: touch) else { continue }
            info.timer?.invalidate()
            let key = keyViews[info.row][info.index]
            key.isPressed = false
            let point = touch.location(in: self)

            switch info.mode {
            case .accent:
                if let choice = accentPopup.selectedOption {
                    delegate?.keysView(self, didTrigger: .character(choice))
                }
                accentPopup.isHidden = true
            case .trackpad:
                endTrackpad()
            case .repeating:
                break
            case .normal:
                if case .globe = key.spec.action {
                    delegate?.keysView(self, globeTouchedFrom: key, with: event)
                }
                guard !info.committed else { continue }
                if case .space = key.spec.action {
                    let dx = point.x - info.start.x, dy = point.y - info.start.y
                    if abs(dx) > swipeDistance && abs(dy) < 40 {
                        delegate?.keysView(self, switchLanguageForward: dx < 0)
                        continue
                    }
                }
                delegate?.keysView(self, didTrigger: key.spec.action)
            }
        }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            guard let info = touchInfo.removeValue(forKey: touch) else { continue }
            info.timer?.invalidate()
            keyViews[info.row][info.index].isPressed = false
            if info.mode == .trackpad { endTrackpad() }
        }
        accentPopup.isHidden = true
    }

    private func cancelAllTouches() {
        touchInfo.values.forEach { $0.timer?.invalidate() }
        touchInfo.removeAll()
        accentPopup.isHidden = true
    }

    // MARK: - Accents and trackpad

    private func showAccents(for info: TouchInfo) {
        let key = keyViews[info.row][info.index]
        guard case .character(let base) = key.spec.action else { return }
        let upper = display.shift != .off
        let options = ([base] + key.spec.alternates).map { upper ? $0.uppercased() : $0 }
        info.mode = .accent
        key.isPressed = false
        accentPopup.show(options: options, theme: theme, anchor: key.frame, in: bounds)
        bringSubviewToFront(accentPopup)
        // Start on the first alternate, like most people expect after a long press.
        accentPopup.selectIndex(options.count > 1 ? 1 : 0)
    }

    private func beginTrackpad(_ info: TouchInfo) {
        info.mode = .trackpad
        info.trackX = info.start.x
        UIView.animate(withDuration: 0.15) {
            for row in self.keyViews {
                for key in row { key.alpha = 0.25 }
            }
        }
        delegate?.keysView(self, keyDown: .space)
    }

    private func endTrackpad() {
        UIView.animate(withDuration: 0.15) {
            for row in self.keyViews {
                for key in row { key.alpha = 1 }
            }
        }
    }
}

/// Row of alternates shown after a long press, kept inside the keyboard's bounds.
final class AccentPopupView: UIView {
    private var labels: [UILabel] = []
    private(set) var options: [String] = []
    private var selected = 0
    private var theme: Theme = .light

    var selectedOption: String? { options.indices.contains(selected) ? options[selected] : nil }

    func show(options: [String], theme: Theme, anchor: CGRect, in container: CGRect) {
        self.options = options
        self.theme = theme
        labels.forEach { $0.removeFromSuperview() }
        let cell = max(anchor.width, 34)
        let width = cell * CGFloat(options.count) + 8
        let height = anchor.height + 8
        var x = anchor.midX - width / 2
        x = min(max(x, container.minX + 2), container.maxX - width - 2)
        let y = max(container.minY + 1, anchor.minY - height - 2)
        frame = CGRect(x: x, y: y, width: width, height: height)

        backgroundColor = theme.key
        layer.cornerRadius = 12
        layer.cornerCurve = .continuous
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.25
        layer.shadowRadius = 6
        layer.shadowOffset = CGSize(width: 0, height: 2)

        labels = options.enumerated().map { i, option in
            let label = UILabel(frame: CGRect(x: 4 + CGFloat(i) * cell, y: 4, width: cell, height: anchor.height))
            label.text = option
            label.textAlignment = .center
            label.font = Theme.roundedFont(size: 22, weight: .regular)
            label.layer.cornerRadius = 8
            label.layer.cornerCurve = .continuous
            label.clipsToBounds = true
            addSubview(label)
            return label
        }
        isHidden = false
    }

    func selectIndex(_ index: Int) {
        selected = max(0, min(index, options.count - 1))
        for (i, label) in labels.enumerated() {
            let on = i == selected
            label.backgroundColor = on ? theme.accent : .clear
            label.textColor = on ? theme.onAccent : theme.label
        }
    }

    func select(atX x: CGFloat) {
        guard let first = labels.first else { return }
        selectIndex(Int(floor((x - first.frame.minX) / first.frame.width)))
    }
}
