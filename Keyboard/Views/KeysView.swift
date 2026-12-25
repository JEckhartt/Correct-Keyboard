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
    private let preview = KeyPreviewView()
    /// The touch whose letter the preview shows: always the finger that landed last.
    private weak var previewOwner: TouchInfo?

    private enum Mode { case normal, accent, trackpad, repeating }

    private final class TouchInfo {
        var row: Int
        var index: Int
        let start: CGPoint
        /// Where the finger was when the accents popped up.
        var accentStart: CGFloat = 0
        var last: CGPoint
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
            self.last = start
            self.startTime = startTime
        }
    }

    private var touchInfo: [UITouch: TouchInfo] = [:]

    // Tuning
    private let longPressDelay: TimeInterval = 0.38
    /// Longer than the rest: a slow press must still type the plain letter.
    private let accentDelay: TimeInterval = 0.5
    private let repeatDelay: TimeInterval = 0.45
    private let repeatInterval: TimeInterval = 0.08
    private let trackpadStep: CGFloat = 9
    private let swipeDistance: CGFloat = 55
    /// Keeps the preview up just long enough to be seen on a quick tap.
    private let previewLinger: TimeInterval = 0.07

    override init(frame: CGRect) {
        super.init(frame: frame)
        isMultipleTouchEnabled = true
        accentPopup.isHidden = true
        preview.isHidden = true
        addSubview(preview)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    // MARK: - Configuration

    func update(layout newLayout: KeyboardLayout, theme newTheme: Theme) {
        let themeChanged = newTheme.key != theme.key
        theme = newTheme
        if newLayout != layout, hasSameKeys(as: newLayout) {
            // Only the accents differ, as between Dutch and English. Fingers may be on the keys right
            // now, so change those in place.
            layout = newLayout
            for (views, row) in zip(keyViews, layout.rows) {
                for (view, spec) in zip(views, row.keys) { view.spec = spec }
            }
            refreshLabels()
        } else if newLayout != layout || keyViews.isEmpty {
            layout = newLayout
            cancelAllTouches()
            keyViews.flatMap { $0 }.forEach { $0.removeFromSuperview() }
            keyViews = layout.rows.map { row in
                row.keys.map { spec in
                    let view = KeyView(spec: spec, isNumberRow: row.isNumberRow)
                    view.onActivate = { [weak self] in self?.activate(spec.action) }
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

    private func hasSameKeys(as other: KeyboardLayout) -> Bool {
        !keyViews.isEmpty && layout.rows.count == other.rows.count && zip(layout.rows, other.rows).allSatisfy { a, b in
            a.height == b.height && a.keys.map(\.action) == b.keys.map(\.action) && a.keys.map(\.width) == b.keys.map(\.width)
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
            key.configure(theme: theme, title: shownText(c), symbol: nil)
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
        describe(key)
    }

    /// What a character key shows and types right now.
    private func shownText(_ c: String) -> String {
        display.shift != .off && c.count == 1 && c.first!.isLetter ? c.uppercased() : c
    }

    // MARK: - VoiceOver

    private func activate(_ action: KeyAction) {
        delegate?.keysView(self, keyDown: action)
        delegate?.keysView(self, didTrigger: action)
    }

    /// Names every key, and offers what sighted users reach by long press or swipe as actions.
    private func describe(_ key: KeyView) {
        key.accessibilityValue = nil
        var actions: [(String, (KeysView) -> Void)] = []
        switch key.spec.action {
        case .character(let c):
            key.accessibilityLabel = shownText(c)
            actions = key.spec.alternates.map { alternate in
                let text = shownText(alternate)
                return (text, { $0.activate(.character(text)) })
            }
        case .shift:
            key.accessibilityLabel = "Shift"
            key.accessibilityValue = display.shift == .locked ? "caps lock" : (display.shift == .once ? "aan" : "uit")
        case .backspace: key.accessibilityLabel = "Verwijder"
        case .space:
            key.accessibilityLabel = "Spatie"
            key.accessibilityValue = display.spacePreview ?? display.spaceTitle
            actions = [("Volgende taal", { $0.delegate?.keysView($0, switchLanguageForward: true) })]
        case .returnKey: key.accessibilityLabel = display.returnTitle ?? "Enter"
        case .page(.letters): key.accessibilityLabel = "Letters"
        case .page(.numbers): key.accessibilityLabel = "Cijfers"
        case .page(.symbols): key.accessibilityLabel = "Symbolen"
        case .emoji:
            key.accessibilityLabel = "Emoji"
            actions = [("Instellingen van Correct", { $0.delegate?.keysViewOpenSettings($0) })]
        case .globe: key.accessibilityLabel = "Volgend toetsenbord"
        }
        key.accessibilityCustomActions = actions.map { name, run in
            UIAccessibilityCustomAction(name: name) { [weak self] _ in
                guard let self else { return false }
                run(self)
                return true
            }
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
            commitPendingKeys()
            guard let (row, index) = keyIndex(at: point) else { continue }

            let info = TouchInfo(row: row, index: index, start: point, startTime: touch.timestamp)
            touchInfo[touch] = info
            let key = keyViews[row][index]
            key.isPressed = true
            showPreview(for: info)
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
                    info.timer = Timer.scheduledTimer(withTimeInterval: accentDelay, repeats: false) { [weak self, weak info] _ in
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

    /// Roll-over: a new finger lands before the previous one lifted. Commit the earlier key now
    /// so fast two-thumb typing never drops or reorders letters and spaces.
    private func commitPendingKeys() {
        let pending = touchInfo.values
            .filter { $0.mode == .normal && !$0.committed }
            .sorted { $0.startTime < $1.startTime }
        for info in pending {
            // An earlier commit may have switched the layout, which drops all touches.
            guard touchInfo.values.contains(where: { $0 === info }) else { continue }
            let key = keyViews[info.row][info.index]
            // A space that is already sliding is a language swipe, not a space.
            let isStillSpace = key.spec.action == .space && abs(info.last.x - info.start.x) < 20
            guard key.spec.isCharacter || isStillSpace else { continue }
            info.timer?.invalidate()
            info.committed = true
            key.isPressed = false
            delegate?.keysView(self, didTrigger: key.spec.action)
        }
        // The new finger must be matched against the keys that are on screen now.
        layoutIfNeeded()
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            guard let info = touchInfo[touch] else { continue }
            let point = touch.location(in: self)
            info.last = point
            let startKey = keyViews[info.row][info.index]

            switch info.mode {
            case .accent:
                accentPopup.select(movedBy: point.x - info.accentStart)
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
                        showPreview(for: info)
                        if !key.spec.alternates.isEmpty {
                            info.timer = Timer.scheduledTimer(withTimeInterval: accentDelay, repeats: false) { [weak self, weak info] _ in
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
            hidePreview(of: info, after: previewLinger)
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
            hidePreview(of: info)
            keyViews[info.row][info.index].isPressed = false
            if info.mode == .trackpad { endTrackpad() }
        }
        accentPopup.isHidden = true
    }

    private func cancelAllTouches() {
        touchInfo.values.forEach { $0.timer?.invalidate() }
        touchInfo.removeAll()
        accentPopup.isHidden = true
        previewOwner = nil
        preview.isHidden = true
    }

    // MARK: - Key preview

    private func showPreview(for info: TouchInfo) {
        let key = keyViews[info.row][info.index]
        // An iPad key is bigger than the finger on it.
        guard traitCollection.userInterfaceIdiom != .pad, case .character(let c) = key.spec.action,
              let place = KeyPreview.frame(above: key.frame, in: bounds, top: -frame.minY) else {
            previewOwner = nil
            preview.isHidden = true
            return
        }
        previewOwner = info
        preview.show(shownText(c), theme: theme, frame: place)
        bringSubviewToFront(preview)
    }

    private func hidePreview(of info: TouchInfo, after delay: TimeInterval = 0) {
        guard previewOwner === info else { return }
        previewOwner = nil
        guard delay > 0 else {
            preview.isHidden = true
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            // Another finger may have taken over the preview by now.
            guard let self, self.previewOwner == nil else { return }
            self.preview.isHidden = true
        }
    }

    // MARK: - Accents and trackpad

    private func showAccents(for info: TouchInfo) {
        let key = keyViews[info.row][info.index]
        guard case .character(let base) = key.spec.action else { return }
        let upper = display.shift != .off
        let options = ([base] + key.spec.alternates).map { upper ? $0.uppercased() : $0 }
        info.accentStart = info.last.x
        info.mode = .accent
        hidePreview(of: info)
        key.isPressed = false
        // The suggestion strip above the keys is free to cover.
        let room = CGRect(x: bounds.minX, y: -frame.minY, width: bounds.width, height: bounds.height + frame.minY)
        accentPopup.show(options: options, theme: theme, anchor: key.frame, in: room)
        bringSubviewToFront(accentPopup)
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

/// The letter under your finger, shown above it.
final class KeyPreviewView: UIView {
    private let label = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        accessibilityElementsHidden = true
        accessibilityIdentifier = "keyPreview"
        layer.cornerRadius = 10
        layer.cornerCurve = .continuous
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.3
        layer.shadowRadius = 5
        layer.shadowOffset = CGSize(width: 0, height: 2)
        label.textAlignment = .center
        addSubview(label)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    func show(_ text: String, theme: Theme, frame newFrame: CGRect) {
        frame = newFrame
        backgroundColor = theme.accent
        label.text = text
        label.textColor = theme.onAccent
        label.font = Theme.roundedFont(size: min(32, newFrame.height * 0.72), weight: .medium)
        label.frame = bounds
        isHidden = false
    }
}

/// Row of alternates shown after a long press, kept inside the keyboard's bounds. It starts on the
/// plain letter, above the finger; the accents open towards the middle of the screen.
final class AccentPopupView: UIView {
    private var labels: [UILabel] = []
    private(set) var options: [String] = []
    private var selected = 0
    private var startIndex = 0
    private var cell: CGFloat = 34
    private var theme: Theme = .light

    var selectedOption: String? { options.indices.contains(selected) ? options[selected] : nil }

    func show(options plainFirst: [String], theme: Theme, anchor: CGRect, in container: CGRect) {
        let opensLeft = anchor.midX > container.midX
        options = opensLeft ? plainFirst.reversed() : plainFirst
        startIndex = opensLeft ? options.count - 1 : 0
        self.theme = theme
        labels.forEach { $0.removeFromSuperview() }
        cell = max(anchor.width, 34)
        let width = cell * CGFloat(options.count) + 8
        let height = anchor.height + 8
        // Puts the plain letter right above its key.
        var x = anchor.midX - 4 - cell * (CGFloat(startIndex) + 0.5)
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
        selectIndex(startIndex)
    }

    private func selectIndex(_ index: Int) {
        selected = max(0, min(index, options.count - 1))
        for (i, label) in labels.enumerated() {
            let on = i == selected
            label.backgroundColor = on ? theme.accent : .clear
            label.textColor = on ? theme.onAccent : theme.label
        }
    }

    /// Counts from where the finger was, so a slight tremble doesn't pick a neighbour.
    func select(movedBy dx: CGFloat) {
        selectIndex(startIndex + Int((dx / cell).rounded()))
    }
}
