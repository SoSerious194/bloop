import UIKit

@MainActor
protocol KeyboardViewDelegate: AnyObject {
    func keyboardView(_ view: KeyboardView, didTrigger action: KeyAction)
    /// Backspace held long enough to delete whole words.
    func keyboardViewDeleteWord(_ view: KeyboardView)
    func keyboardView(_ view: KeyboardView, didSwipe path: [CGPoint])
    func keyboardView(_ view: KeyboardView, moveCursorBy offset: Int)
    func keyboardViewDidDoubleTapShift(_ view: KeyboardView)
    /// Gesture delete (slide left from backspace) started: undo the touch-down delete.
    func keyboardViewBeginGestureDelete(_ view: KeyboardView)
    /// Deletes the previous word and returns exactly what was removed.
    func keyboardViewGestureDeleteWord(_ view: KeyboardView) -> String?
    /// Puts back text removed by gesture delete (finger slid back right).
    func keyboardView(_ view: KeyboardView, restore text: String)
}

/// Draws the keys and owns every touch on them.
///
/// One view handles all touches (instead of a UIButton per key) so we can do Gboard-style
/// things: glide typing across keys, multi-finger rollover, space-bar cursor drag, accelerating
/// backspace and long-press alternates, with zero dead zones between keys.
final class KeyboardView: UIView {
    weak var delegate: KeyboardViewDelegate?

    var page: KeyPage = .letters { didSet { if page != oldValue { rebuild() } } }
    var shift: ShiftState = .off { didSet { if shift != oldValue { rebuild() } } }
    var needsGlobe = false { didSet { if needsGlobe != oldValue { rebuild() } } }
    var returnLabel: String? { didSet { if returnLabel != oldValue { rebuild() } } }
    var returnIsPrimary = false { didSet { if returnIsPrimary != oldValue { restyle() } } }
    var spaceLabel = "Bloop" { didSet { if spaceLabel != oldValue { restyle() } } }
    var theme: KeyboardTheme = .light { didSet { restyle() } }
    /// Gboard's "Key borders"; off = flat keys with no background.
    var keyBorders = true { didSet { if keyBorders != oldValue { restyle() } } }
    var swipeEnabled = true
    var popupsEnabled = true
    var showTrail = true
    var cursorGestureEnabled = true
    var gestureDeleteEnabled = true
    var numberRow = false { didSet { if numberRow != oldValue { rebuild() } } }
    var longPressSymbols = true { didSet { if longPressSymbols != oldValue { rebuild() } } }
    var emojiKey = true { didSet { if emojiKey != oldValue { rebuild() } } }
    /// Letters split into left and right halves (only applies when `isWide`).
    var split = false { didSet { if split != oldValue { rebuild() } } }
    /// The keyboard is wide enough for two-handed split typing: iPad, or iPhone Duo unfolded.
    /// Decided from this view's own size, so it follows folding, rotation and Stage Manager.
    private(set) var isWide = false

    // MARK: Layout constants
    /// Nominal row height; the actual height is spread evenly over the current page's rows.
    var rowHeight: CGFloat = 54
    private var layoutRowHeight: CGFloat = 54
    /// Gap between keys (Appearance → Key spacing). Narrow gaps make wider keys; touches in
    /// the gaps still go to the nearest key.
    var hGap: CGFloat = KeySpacing.standard.gap { didSet { if hGap != oldValue { setNeedsLayout() } } }
    private let vGap: CGFloat = 11
    private let sideInset: CGFloat = 3

    // MARK: Key nodes
    @MainActor private final class Node {
        var spec: KeySpec
        var frame: CGRect = .zero     // visual frame
        var hitFrame: CGRect = .zero  // touch frame (fills gaps)
        let cap = KeyCapView()
        init(spec: KeySpec) { self.spec = spec }
    }
    private var rows: [[Node]] = []
    private(set) var letterCenters: [CGPoint] = Array(repeating: .zero, count: 26)
    private(set) var letterKeyWidth: CGFloat = 30

    // MARK: Touch tracking
    private enum TouchMode { case tap, swipe, cursor, alternates, backspaceRepeat, deleteGesture }
    @MainActor private final class TouchInfo {
        var node: Node
        /// The key the finger landed on (a fast tap that drifts still means this key).
        let startNode: Node
        let startTime = CACurrentMediaTime()
        let start: CGPoint
        var mode: TouchMode = .tap
        var path: [CGPoint] = []
        var lastSwipeKey: ObjectIdentifier?
        var cursorAnchorX: CGFloat = 0
        var deleted: [String] = []
        var longPressTimer: Timer?
        var consumed = false
        init(node: Node, start: CGPoint) { self.node = node; self.startNode = node; self.start = start }
    }
    private var touches: [UITouch: TouchInfo] = [:]
    private var lastShiftTap: CFTimeInterval = 0
    /// When a letter was last typed (or anything typed straight after one). Right after typing,
    /// a finger that slides is far more likely a fast tap than the start of a glide.
    private var lastLetterTime: CFTimeInterval = 0
    private var backspaceTimer: Timer?
    private var backspaceRepeats = 0

    private let popup = KeyPopupView()
    private let trail = CAShapeLayer()

    override init(frame: CGRect) {
        super.init(frame: frame)
        isMultipleTouchEnabled = true
        clipsToBounds = false
        trail.fillColor = nil
        trail.lineCap = .round
        trail.lineJoin = .round
        trail.lineWidth = 7
        // Above the key caps (which are added later as subviews), below the popup.
        trail.zPosition = 50
        layer.addSublayer(trail)
        popup.layer.zPosition = 100
        popup.isHidden = true
        addSubview(popup)
        rebuild()
    }

    required init?(coder: NSCoder) { fatalError() }

    /// Space above the first row's slot and under the last row's keys.
    private static let topPad: CGFloat = 4, bottomPad: CGFloat = 1

    /// The number row adds a slightly shorter fifth row; other pages spread over the same height.
    /// Keys are inset by half the row gap, which is all the last row needs under it: the
    /// keyboard ends `bottomPad` below the bottom keys instead of a full row slot later.
    var preferredHeight: CGFloat {
        rowHeight * (numberRow ? 4.75 : 4) + Self.topPad + Self.bottomPad - min(vGap, rowHeight * 0.2) / 2
    }

    // MARK: Build & layout

    private func rebuild() {
        rows.flatMap { $0 }.forEach { $0.cap.removeFromSuperview() }
        let specs = KeyLayout.rows(page: page, shift: shift, options: .init(
            needsGlobe: needsGlobe, returnLabel: returnLabel,
            numberRow: numberRow, longPressSymbols: longPressSymbols, emojiKey: emojiKey,
            splitKey: isWide, split: split))
        rows = specs.map { $0.map(Node.init) }
        for node in rows.flatMap({ $0 }) {
            node.cap.isUserInteractionEnabled = false
            insertSubview(node.cap, belowSubview: popup)
        }
        restyle()
        // Lay the new keys out now: a tap that lands before the next layout pass (typing right
        // after shift) would otherwise hit zero-sized keys and come out as "Q".
        if bounds.width > 0 { layoutKeys() }
        setNeedsLayout()
    }

    private func restyle() {
        for node in rows.flatMap({ $0 }) {
            node.cap.borders = keyBorders
            node.cap.configure(node.spec, theme: theme, returnPrimary: returnIsPrimary,
                               spaceLabel: spaceLabel, showHint: page == .letters)
        }
        trail.strokeColor = theme.trail.cgColor
        popup.theme = theme
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        // Wide = room for two thumbs (iPad, iPhone Duo inner screen); iPhone landscape is
        // excluded by its compact height.
        // Regular iPhones never reach this width (portrait is too narrow, landscape is compact).
        let wide = bounds.width >= 600 && traitCollection.verticalSizeClass != .compact
        if wide != isWide {
            isWide = wide
            rebuild()   // adds or removes the split key
        }
        layoutKeys()
    }

    private func layoutKeys() {
        let unitW = (bounds.width - sideInset * 2) / 10
        letterKeyWidth = unitW - hGap
        // Split: letter rows use phone-sized keys at both edges, with a gap in the middle.
        let splitting = isWide && split
        let contentW = bounds.width - sideInset * 2
        let splitUnit = splitting ? min(unitW, 58, (contentW - 80) / 10) : unitW
        let splitGap = splitting ? contentW - splitUnit * 10 : 0
        if splitting { letterKeyWidth = splitUnit - hGap }
        // Rows share the height left after the padding, where the last row gives up the half
        // gap under its keys (see preferredHeight): n rows minus half a gap, gap = 20% of a row
        // up to `vGap`.
        let n = CGFloat(max(rows.count, 1))
        let available = bounds.height - Self.topPad - Self.bottomPad
        var rowHeight = available / (n - 0.1)
        if rowHeight * 0.2 > self.vGap { rowHeight = (available + self.vGap / 2) / n }
        rowHeight = max(28, rowHeight)
        layoutRowHeight = rowHeight
        let vGap = min(self.vGap, rowHeight * 0.2)
        for (r, row) in rows.enumerated() {
            let y = CGFloat(r) * rowHeight + Self.topPad
            let total = row.reduce(0) { $0 + $1.spec.width }
            // The bottom row (space bar) stays whole; letter rows split down the middle.
            let isSplitRow = splitting && r < rows.count - 1
            let unit = isSplitRow ? splitUnit : unitW
            // Rows narrower than 10 units (the "asdf" row) are centered.
            var u = (10 - total) / 2
            var slots: [(minX: CGFloat, maxX: CGFloat)] = []
            for node in row {
                let w = node.spec.width * unit
                var x = sideInset + u * unit
                if isSplitRow, u >= 4.99 { x += splitGap }   // right half
                slots.append((x, x + w))
                node.frame = CGRect(x: x + hGap / 2, y: y + vGap / 2, width: w - hGap, height: rowHeight - vGap)
                node.cap.frame = node.frame
                if case .char(let c) = node.spec.action, page == .letters,
                   let a = c.lowercased().unicodeScalars.first?.value, a >= 97, a <= 122 {
                    letterCenters[Int(a - 97)] = CGPoint(x: node.frame.midX, y: node.frame.midY)
                }
                u += node.spec.width
            }
            // Hit areas fill the gaps between keys (and the split gap, half each side) and the row's edges.
            for (i, node) in row.enumerated() {
                let left = i == 0 ? 0 : (slots[i - 1].maxX + slots[i].minX) / 2
                let right = i == row.count - 1 ? bounds.width : (slots[i].maxX + slots[i + 1].minX) / 2
                node.hitFrame = CGRect(x: left, y: r == 0 ? -20 : y, width: right - left,
                                       height: rowHeight + (r == 0 ? 20 : 0) + (r == rows.count - 1 ? 20 : 0))
            }
        }
    }

    private func node(at p: CGPoint) -> Node? {
        let r = min(max(Int((p.y - Self.topPad) / layoutRowHeight), 0), rows.count - 1)
        guard rows.indices.contains(r) else { return nil }
        return rows[r].first { $0.hitFrame.contains(CGPoint(x: p.x, y: $0.hitFrame.midY)) }
            ?? rows[r].min { abs($0.frame.midX - p.x) < abs($1.frame.midX - p.x) }
    }

    private func isLetter(_ node: Node) -> Bool {
        guard page == .letters, case .char(let c) = node.spec.action else { return false }
        return c.count == 1 && c.first!.isLetter
    }

    // MARK: Touches

    override func touchesBegan(_ set: Set<UITouch>, with event: UIEvent?) {
        Haptics.shared.prepare()
        for t in set {
            let p = t.location(in: self)
            guard let node = node(at: p) else { continue }
            // Rollover: a new finger lands while another is still tapping → commit the earlier key now.
            for (_, info) in touches where !info.consumed {
                if info.mode == .tap {
                    commitTap(info)
                    info.consumed = true
                    setPressed(info.node, false)
                } else if info.mode == .swipe, isFlick(info) {
                    // That "glide" was a fast tap that slid: type its key before the new one.
                    endTrail()
                    info.mode = .tap
                    info.node = info.startNode
                    commitTap(info)
                    info.consumed = true
                }
            }
            let info = TouchInfo(node: node, start: p)
            info.path = [p]
            touches[t] = info
            pressBegan(info, at: p)
        }
    }

    private func pressBegan(_ info: TouchInfo, at p: CGPoint) {
        let node = info.node
        setPressed(node, true)
        switch node.spec.action {
        case .char:
            Haptics.shared.key(at: p)
            if popupsEnabled { popup.show(text: node.spec.label ?? "", over: node.frame, in: self) }
            if !node.spec.alternates.isEmpty {
                info.longPressTimer = Timer.scheduledTimer(withTimeInterval: 0.38, repeats: false) { [weak self, weak info] _ in
                    MainActor.assumeIsolated {
                        guard let self, let info, info.mode == .tap, !info.consumed else { return }
                        info.mode = .alternates
                        Haptics.shared.longPress(at: info.start)
                        self.popup.showAlternates(info.node.spec.alternates, over: info.node.frame, in: self)
                    }
                }
            }
        case .backspace:
            Haptics.shared.modifier(at: p)
            delegate?.keyboardView(self, didTrigger: .backspace)
            info.consumed = true
            startBackspaceRepeat(info)
        case .shift:
            Haptics.shared.modifier(at: p)
            let now = CACurrentMediaTime()
            if now - lastShiftTap < 0.32 {
                delegate?.keyboardViewDidDoubleTapShift(self)
                lastShiftTap = 0
            } else {
                delegate?.keyboardView(self, didTrigger: .shift)
                lastShiftTap = now
            }
            info.consumed = true
        case .page:
            Haptics.shared.modifier(at: p)
            delegate?.keyboardView(self, didTrigger: node.spec.action)
            info.consumed = true
        case .space, .ret, .globe, .emoji, .split:
            Haptics.shared.modifier(at: p)
        }
    }

    override func touchesMoved(_ set: Set<UITouch>, with event: UIEvent?) {
        for t in set {
            guard let info = touches[t] else { continue }
            let p = t.location(in: self)
            switch info.mode {
            case .tap:
                let dx = p.x - info.start.x, dy = p.y - info.start.y
                if case .backspace = info.node.spec.action, gestureDeleteEnabled, dx < -22 {
                    // Slide left from backspace: delete word by word, slide back to undo.
                    stopBackspaceRepeat()
                    info.mode = .deleteGesture
                    info.cursorAnchorX = info.start.x
                    delegate?.keyboardViewBeginGestureDelete(self)
                    updateDeleteGesture(info, x: p.x)
                    continue
                }
                guard !info.consumed else { continue }
                let dist = hypot(dx, dy)
                if case .space = info.node.spec.action, cursorGestureEnabled, abs(dx) > 14 {
                    info.mode = .cursor
                    info.cursorAnchorX = p.x
                    setPressed(info.node, true)
                    info.node.cap.setSpaceText("◀  ▶", theme: theme)
                } else if swipeEnabled, isLetter(info.node), touches.count == 1,
                          isStartOfGlide(info, distance: dist) {
                    beginSwipe(info, at: p)
                } else if CACurrentMediaTime() - info.startTime > 0.15,
                          let n = node(at: p), n !== info.node, case .char = n.spec.action, case .char = info.node.spec.action,
                          n.frame.insetBy(dx: -hGap / 4, dy: -vGap / 4).contains(p) {
                    // A deliberate slide onto a neighbouring key before lifting: follow it (like iOS).
                    // Fast taps keep the key they landed on: a finger rolls a little as the next
                    // one comes down, and following that drift typed "eorks" for "works".
                    setPressed(info.node, false)
                    info.node = n
                    info.longPressTimer?.invalidate()
                    setPressed(n, true)
                    if popupsEnabled { popup.show(text: n.spec.label ?? "", over: n.frame, in: self) }
                }
            case .swipe:
                if let coalesced = event?.coalescedTouches(for: t) {
                    info.path.append(contentsOf: coalesced.map { $0.location(in: self) })
                } else {
                    info.path.append(p)
                }
                if let n = node(at: p), isLetter(n), ObjectIdentifier(n) != info.lastSwipeKey {
                    info.lastSwipeKey = ObjectIdentifier(n)
                    Haptics.shared.swipeTick(at: p)
                }
                drawTrail(info.path)
            case .cursor:
                let step: CGFloat = 9
                let delta = p.x - info.cursorAnchorX
                if abs(delta) >= step {
                    let n = Int(delta / step)
                    info.cursorAnchorX += CGFloat(n) * step
                    delegate?.keyboardView(self, moveCursorBy: n)
                    Haptics.shared.selectionTick(at: p)
                }
            case .alternates:
                popup.updateSelection(at: convert(p, to: popup))
            case .deleteGesture:
                updateDeleteGesture(info, x: p.x)
            case .backspaceRepeat:
                break
            }
        }
    }

    private func updateDeleteGesture(_ info: TouchInfo, x: CGFloat) {
        let wanted = max(0, Int((info.cursorAnchorX - x - 22) / 30) + 1)
        while info.deleted.count < wanted {
            guard let removed = delegate?.keyboardViewGestureDeleteWord(self), !removed.isEmpty else { break }
            info.deleted.append(removed)
            Haptics.shared.selectionTick()
        }
        while info.deleted.count > wanted, let last = info.deleted.popLast() {
            delegate?.keyboardView(self, restore: last)
            Haptics.shared.selectionTick()
        }
    }

    override func touchesEnded(_ set: Set<UITouch>, with event: UIEvent?) {
        for t in set {
            guard let info = touches.removeValue(forKey: t) else { continue }
            info.longPressTimer?.invalidate()
            setPressed(info.node, false)
            switch info.mode {
            case .tap:
                if !info.consumed { commitTap(info) }
            case .swipe:
                info.path.append(t.location(in: self))
                endTrail()
                if isFlick(info) {
                    // A fast tap whose finger slid a little: type the key it landed on instead of
                    // decoding a two-key "glide" (which drops the letter or picks a wrong word).
                    delegate?.keyboardView(self, didTrigger: info.startNode.spec.action)
                } else {
                    delegate?.keyboardView(self, didSwipe: info.path)
                }
            case .cursor:
                restyle()
            case .alternates:
                if let s = popup.selectedAlternate { delegate?.keyboardView(self, didTrigger: .char(s)) }
            case .backspaceRepeat, .deleteGesture:
                break
            }
            if case .backspace = info.node.spec.action { stopBackspaceRepeat() }
        }
        if touches.isEmpty { popup.hide() }
    }

    override func touchesCancelled(_ set: Set<UITouch>, with event: UIEvent?) {
        for t in set {
            guard let info = touches.removeValue(forKey: t) else { continue }
            info.longPressTimer?.invalidate()
            setPressed(info.node, false)
            if info.mode == .swipe { endTrail() }
        }
        stopBackspaceRepeat()
        popup.hide()
        restyle()
    }


    /// A short, quick slide is a tap, not a glide: the finger travelled less than about
    /// 1.25 key widths in under a quarter of a second. Real glides go further and take longer.
    private func isFlick(_ info: TouchInfo) -> Bool {
        guard let end = info.path.last else { return true }
        let travel = hypot(end.x - info.start.x, end.y - info.start.y)
        return CACurrentMediaTime() - info.startTime < 0.25 && travel < max(letterKeyWidth, 28) * 1.25
    }

    private func commitTap(_ info: TouchInfo) {
        let now = CACurrentMediaTime()
        if isLetter(info.node) || now - lastLetterTime < 0.5 { lastLetterTime = now }
        info.longPressTimer?.invalidate()
        delegate?.keyboardView(self, didTrigger: info.node.spec.action)
        if touches.count <= 1 { popup.hide() }
    }

    /// Whether a sliding finger has started a glide, using AOSP LatinIME's rule
    /// (GestureStrokeRecognitionPoints.isStartOfAGesture with config-common.xml's values).
    /// Within half a second of typing a letter, a glide has to travel 6 key widths and last
    /// 300 ms, easing to half a key and 20 ms over 450 ms; fast taps that slide stay taps.
    private func isStartOfGlide(_ info: TouchInfo, distance: CGFloat) -> Bool {
        let elapsed = CACurrentMediaTime() - info.startTime
        let keyW = max(letterKeyWidth, 28)
        let afterFastTyping = info.startTime - lastLetterTime < 0.5
        guard afterFastTyping, elapsed < 0.45 else {
            return distance > max(keyW * 0.6, 16)
        }
        let decay = elapsed / 0.45
        return elapsed >= 0.3 - 0.28 * decay && distance >= keyW * (6 - 5.5 * decay)
    }

    // MARK: Swipe trail

    private func beginSwipe(_ info: TouchInfo, at p: CGPoint) {
        info.mode = .swipe
        info.longPressTimer?.invalidate()
        setPressed(info.node, false)
        popup.hide()
        info.lastSwipeKey = ObjectIdentifier(info.node)
        info.path.append(p)
        trail.removeAllAnimations()
        trail.opacity = 1
        drawTrail(info.path)
    }

    private func drawTrail(_ pts: [CGPoint]) {
        guard showTrail, pts.count > 1 else { return }
        let path = UIBezierPath()
        path.move(to: pts[0])
        // Quadratic smoothing through midpoints.
        for i in 1..<pts.count {
            let mid = CGPoint(x: (pts[i - 1].x + pts[i].x) / 2, y: (pts[i - 1].y + pts[i].y) / 2)
            path.addQuadCurve(to: mid, controlPoint: pts[i - 1])
        }
        path.addLine(to: pts[pts.count - 1])
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        trail.path = path.cgPath
        CATransaction.commit()
    }

    private func endTrail() {
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 1
        fade.toValue = 0
        fade.duration = 0.22
        trail.opacity = 0
        trail.add(fade, forKey: "fade")
    }

    // MARK: Backspace

    private func startBackspaceRepeat(_ info: TouchInfo) {
        backspaceRepeats = 0
        backspaceTimer?.invalidate()
        backspaceTimer = Timer.scheduledTimer(withTimeInterval: 0.42, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.repeatBackspace() }
        }
    }

    private func repeatBackspace() {
        backspaceRepeats += 1
        // Characters first, then whole words after ~1.3s of holding (Gboard-style acceleration).
        let wordMode = backspaceRepeats > 14
        if wordMode { delegate?.keyboardViewDeleteWord(self) } else { delegate?.keyboardView(self, didTrigger: .backspace) }
        Haptics.shared.selectionTick()
        backspaceTimer = Timer.scheduledTimer(withTimeInterval: wordMode ? 0.2 : 0.065, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.repeatBackspace() }
        }
    }

    private func stopBackspaceRepeat() {
        backspaceTimer?.invalidate()
        backspaceTimer = nil
    }

    private func setPressed(_ node: Node, _ pressed: Bool) {
        node.cap.setPressed(pressed, theme: theme, showColorChange: !(popupsEnabled && !node.spec.isSpecial && node.spec.action != .space))
    }
}

// MARK: - Key cap

final class KeyCapView: UIView {
    private let label = UILabel()
    private let hint = UILabel()
    private let icon = UIImageView()
    private var spec: KeySpec?
    private var isSpecialStyle = false
    private var isPrimary = false
    var borders = true

    override init(frame: CGRect) {
        super.init(frame: frame)
        layer.cornerRadius = 7
        layer.cornerCurve = .continuous
        layer.shadowOffset = CGSize(width: 0, height: 1)
        layer.shadowRadius = 0
        layer.shadowOpacity = 0.35
        label.textAlignment = .center
        label.adjustsFontSizeToFitWidth = true
        label.minimumScaleFactor = 0.6
        hint.textAlignment = .right
        hint.font = .systemFont(ofSize: 10, weight: .medium)
        icon.contentMode = .center
        [label, hint, icon].forEach(addSubview)
    }

    required init?(coder: NSCoder) { fatalError() }

    func configure(_ spec: KeySpec, theme: KeyboardTheme, returnPrimary: Bool, spaceLabel: String, showHint: Bool) {
        self.spec = spec
        isPrimary = spec.action == .ret && returnPrimary
        isSpecialStyle = spec.isSpecial
        layer.shadowColor = theme.shadow.cgColor
        layer.shadowOpacity = borders && !isPrimary ? 0.35 : 0
        label.textColor = isPrimary ? .white : theme.text
        icon.tintColor = isPrimary ? .white : theme.text
        hint.textColor = theme.secondaryText

        switch spec.action {
        case .char(let c) where c.count == 1 && c.first!.isLetter:
            label.font = .systemFont(ofSize: 24, weight: .regular)
        case .char:
            label.font = .systemFont(ofSize: 22, weight: .regular)
        case .space:
            label.font = .systemFont(ofSize: 14, weight: .medium)
        default:
            label.font = .systemFont(ofSize: 16, weight: .medium)
        }
        if spec.action == .space {
            label.text = spaceLabel
            label.textColor = theme.secondaryText
        } else {
            label.text = spec.label
        }
        if let symbol = spec.symbol {
            icon.image = UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 18, weight: .medium))
            icon.isHidden = false
        } else {
            icon.isHidden = true
        }
        let first = spec.alternates.first
        hint.text = showHint && first.map { $0.count == 1 && !$0.first!.isLetter } == true ? first : nil
        setPressed(false, theme: theme, showColorChange: true)
    }

    func setSpaceText(_ text: String, theme: KeyboardTheme) {
        label.text = text
        label.textColor = theme.text
    }

    func setPressed(_ pressed: Bool, theme: KeyboardTheme, showColorChange: Bool) {
        let bg: UIColor
        if !borders && !isPrimary {
            // Flat keys: only a soft highlight while pressed.
            bg = pressed && (showColorChange || isSpecialStyle) ? theme.keyPressed.withAlphaComponent(0.6) : .clear
        } else if isPrimary {
            bg = pressed ? theme.accent.withAlphaComponent(0.75) : theme.accent
        } else if isSpecialStyle {
            bg = pressed ? theme.specialPressed : theme.special
        } else {
            bg = pressed && showColorChange ? theme.keyPressed : theme.key
        }
        backgroundColor = bg
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        label.frame = bounds.insetBy(dx: 2, dy: 0)
        icon.frame = bounds
        hint.frame = CGRect(x: 0, y: 2, width: bounds.width - 4, height: 12)
        layer.shadowPath = UIBezierPath(roundedRect: bounds, cornerRadius: 7).cgPath
    }
}

// MARK: - Popup

/// The magnified key preview, and the long-press alternates strip.
final class KeyPopupView: UIView {
    var theme: KeyboardTheme = .light { didSet { backgroundColor = theme.popup; label.textColor = theme.text } }
    private let label = UILabel()
    private var altLabels: [UILabel] = []
    private var alternates: [String] = []
    private(set) var selectedIndex = 0
    var selectedAlternate: String? { alternates.indices.contains(selectedIndex) ? alternates[selectedIndex] : nil }

    override init(frame: CGRect) {
        super.init(frame: frame)
        layer.cornerRadius = 10
        layer.cornerCurve = .continuous
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.25
        layer.shadowRadius = 6
        layer.shadowOffset = CGSize(width: 0, height: 2)
        isUserInteractionEnabled = false
        label.textAlignment = .center
        label.font = .systemFont(ofSize: 34, weight: .regular)
        addSubview(label)
    }

    required init?(coder: NSCoder) { fatalError() }

    func show(text: String, over key: CGRect, in parent: UIView) {
        clearAlternates()
        label.isHidden = false
        label.text = text
        let w = key.width + 18
        let (y, h) = Self.placement(above: key, in: parent)
        frame = CGRect(x: key.midX - w / 2, y: y, width: w, height: h)
        frame.origin.x = min(max(frame.minX, 2), parent.bounds.width - w - 2)
        label.frame = bounds
        isHidden = false
        superview?.bringSubviewToFront(self)
    }

    /// Where a popup above `key` goes. iOS clips anything a keyboard draws above its own
    /// view, so on the top row the popup gets shorter and, if needed, overlaps the key a
    /// little instead of being cut off.
    private static func placement(above key: CGRect, in parent: UIView) -> (y: CGFloat, height: CGFloat) {
        let ideal = key.height * 1.05
        // Top of the keyboard's own area, in the key view's coordinates.
        let top = (parent.superview.map { parent.convert($0.bounds.origin, from: $0).y } ?? 0) + 2
        let room = key.minY - 4 - top
        let h = room >= ideal ? ideal : max(room, min(ideal, 38))
        return (max(key.minY - h - 4, top), h)
    }

    func showAlternates(_ alts: [String], over key: CGRect, in parent: UIView) {
        clearAlternates()
        alternates = alts
        label.isHidden = true
        let cell = max(key.width, 30)
        let (y, h) = Self.placement(above: key, in: parent)
        let w = cell * CGFloat(alts.count)
        var x = key.midX - cell / 2
        if x + w > parent.bounds.width - 2 { x = key.maxX - w + (cell - key.width) / 2 }
        x = min(max(x, 2), parent.bounds.width - w - 2)
        frame = CGRect(x: x, y: y, width: w, height: h)
        for (i, a) in alts.enumerated() {
            let l = UILabel(frame: CGRect(x: CGFloat(i) * cell, y: 0, width: cell, height: h))
            l.text = a
            l.textAlignment = .center
            l.font = .systemFont(ofSize: 24)
            l.layer.cornerRadius = 7
            l.layer.masksToBounds = true
            addSubview(l)
            altLabels.append(l)
        }
        // Preselect the alternate nearest the key the finger is on.
        selectedIndex = 0
        updateSelection(at: CGPoint(x: key.midX - frame.minX, y: 0))
        isHidden = false
    }

    func updateSelection(at p: CGPoint) {
        guard !altLabels.isEmpty else { return }
        let cell = bounds.width / CGFloat(altLabels.count)
        let i = min(max(Int(p.x / cell), 0), altLabels.count - 1)
        if i != selectedIndex { Haptics.shared.selectionTick() }
        selectedIndex = i
        for (n, l) in altLabels.enumerated() {
            l.backgroundColor = n == i ? theme.accent : .clear
            l.textColor = n == i ? .white : theme.text
        }
    }

    func hide() {
        isHidden = true
        clearAlternates()
    }

    private func clearAlternates() {
        altLabels.forEach { $0.removeFromSuperview() }
        altLabels = []
        alternates = []
    }
}
