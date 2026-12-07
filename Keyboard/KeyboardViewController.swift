import SwiftUI
import UIKit
import UniformTypeIdentifiers

final class KeyboardViewController: UIInputViewController, KeyboardViewDelegate {
    private let keyboard = KeyboardView()
    private let model = AssistantModel()
    private var topBar: UIHostingController<TopBarView>!
    private var panel: UIHostingController<AssistantPanelView>!
    private var heightConstraint: NSLayoutConstraint!
    private var topBarHeight: NSLayoutConstraint!
    private let suggester = SuggestionWorker()
    /// Theme background (solid or gradient) behind the top bar, keys and panels.
    private let backgroundLayer = CAGradientLayer()

    // Typing state
    private var shift: ShiftState = .on
    private var page: KeyPage = .letters
    /// After a swiped word, the next word (tapped or swiped) gets a leading space.
    private var pendingAutoSpace = false
    /// A space we added after a suggestion; typed punctuation replaces it ("word ." → "word.").
    private var autoSpaceInserted = false
    private var lastSpaceTime: CFTimeInterval = 0
    /// Backspace right after an autocorrection restores what you typed.
    private var lastCorrection: (original: String, corrected: String, trailing: String)?
    /// The last swiped word and its alternatives, so a suggestion tap can swap it.
    private var lastSwipe: (word: String, alternatives: [String])?
    private var aiTask: Task<Void, Never>?
    /// The single character the last plain backspace removed (so gesture delete can put it back).
    private var lastBackspaceDeleted: String?

    private var isComposing: Bool { if case .composing = model.mode { true } else { false } }
    private var isShowing: Bool { if case .showing = model.mode { true } else { false } }
    /// A panel (answer, results or settings) is covering the keys.
    private var isPanel: Bool {
        if case .languages = model.mode { return true }
        return isShowing || model.mode == .settings || model.mode == .emoji || model.mode == .clipboard
            || model.mode == .gif
    }
    private var isTranslating: Bool { if case .composing(.translate) = model.mode { true } else { false } }
    private var translateTask: Task<Void, Never>?
    /// The live translation is shown as marked (composing) text until committed.
    private var translationMarked = false

    // MARK: Lifecycle

    override func viewDidLoad() {
        super.viewDidLoad()
        observeSettingsChanges()
        DispatchQueue.global(qos: .userInitiated).async { Lexicon.shared.loadIfNeeded() }
        suggester.warmUp()

        backgroundLayer.startPoint = CGPoint(x: 0, y: 0)
        backgroundLayer.endPoint = CGPoint(x: 1, y: 1)
        view.layer.insertSublayer(backgroundLayer, at: 0)
        keyboard.delegate = self
        keyboard.translatesAutoresizingMaskIntoConstraints = false

        topBar = UIHostingController(rootView: TopBarView(model: model))
        panel = UIHostingController(rootView: AssistantPanelView(model: model))
        for host in [topBar!, panel!] as [UIViewController] {
            addChild(host)
            host.view.translatesAutoresizingMaskIntoConstraints = false
            host.view.backgroundColor = .clear
            (host as? UIHostingController<TopBarView>)?.safeAreaRegions = []
            (host as? UIHostingController<AssistantPanelView>)?.safeAreaRegions = []
            view.addSubview(host.view)
            host.didMove(toParent: self)
        }
        // Keys sit above the top bar so key popups can overlap it.
        view.addSubview(keyboard)
        panel.view.isHidden = true

        topBarHeight = topBar.view.heightAnchor.constraint(equalToConstant: 46)
        heightConstraint = view.heightAnchor.constraint(equalToConstant: 46 + keyboard.preferredHeight)
        heightConstraint.priority = .init(999)
        NSLayoutConstraint.activate([
            topBar.view.topAnchor.constraint(equalTo: view.topAnchor),
            topBar.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            topBar.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            topBarHeight,
            keyboard.topAnchor.constraint(equalTo: topBar.view.bottomAnchor),
            keyboard.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            keyboard.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            keyboard.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            panel.view.topAnchor.constraint(equalTo: topBar.view.bottomAnchor),
            panel.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            panel.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            panel.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            heightConstraint,
        ])
        wireModel()
    }

    /// Picks up changes made in the Bloop app (e.g. on its Appearance page) while this keyboard
    /// is open, so the new theme, spacing or borders show without reopening the keyboard.
    private func observeSettingsChanges() {
        let observer = Unmanaged.passUnretained(self).toOpaque()
        CFNotificationCenterAddObserver(
            CFNotificationCenterGetDarwinNotifyCenter(), observer,
            { _, observer, _, _, _ in
                guard let observer else { return }
                let vc = Unmanaged<KeyboardViewController>.fromOpaque(observer).takeUnretainedValue()
                // A short wait lets the app's write reach this process before re-reading.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { vc.model.onSettingsChanged() }
            },
            BloopSettings.changedNotification as CFString, nil, .deliverImmediately)
    }

    deinit {
        CFNotificationCenterRemoveEveryObserver(CFNotificationCenterGetDarwinNotifyCenter(),
                                                Unmanaged.passUnretained(self).toOpaque())
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        NextWordPredictor.shared.reloadIfCleared()
        applySettings()
        model.hasFullAccess = hasFullAccess
        checkClipboardFreshness()
        refreshAppearance()
        refreshAfterEdit()
        updateLayout()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        // iOS's system-gesture recognizers on the keyboard's window hold touches back while they
        // check for a system swipe (about 80 ms near the screen edges), so edge keys could land
        // late and out of order. They can still cancel a touch for a real system swipe.
        // (Same fix as the open-source OpenWhispr and Hex keyboards.)
        for recognizer in view.window?.gestureRecognizers ?? [] {
            recognizer.delaysTouchesBegan = false
            recognizer.delaysTouchesEnded = false
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        backgroundLayer.frame = view.bounds
        CATransaction.commit()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        NextWordPredictor.shared.flush()
    }

    /// Pushes the shared settings into the key view, haptics and top bar.
    private func applySettings() {
        Haptics.shared.configure(for: view)
        keyboard.swipeEnabled = BloopSettings.swipeTyping
        keyboard.popupsEnabled = BloopSettings.keyPopups
        keyboard.showTrail = BloopSettings.showGestureTrail
        keyboard.cursorGestureEnabled = BloopSettings.gestureCursor
        keyboard.gestureDeleteEnabled = BloopSettings.gestureDelete
        keyboard.numberRow = BloopSettings.numberRow
        keyboard.longPressSymbols = BloopSettings.longPressSymbols
        keyboard.emojiKey = BloopSettings.showEmojiKey
        keyboard.split = BloopSettings.splitKeyboard
        keyboard.hGap = BloopSettings.keySpacing.gap
        model.showSuggestionStrip = BloopSettings.showSuggestionStrip
        model.quickActions = QuickAction.enabled
        // Apple Intelligence features only where this iPhone supports them.
        model.aiSupport = AIService.support
        if BloopSettings.suggestionEngine == .ai, BloopSettings.nextWordSuggestions { AIPredictor.shared.prewarm() }
        // Seamless: in chat apps whose message bar is attached to the keyboard (WhatsApp,
        // Instagram…) iOS adds ~16 pt of panel above us; plain text boxes don't, and a keyboard
        // can't tell which (its view, window and containers report identical frames). The bar is
        // tuned for chat apps: ~24 pt above the icons and ~18 pt below (measured on device).
    }

    override func traitCollectionDidChange(_ previous: UITraitCollection?) {
        super.traitCollectionDidChange(previous)
        refreshAppearance()
        updateLayout()
    }

    override func textDidChange(_ textInput: UITextInput?) {
        super.textDidChange(textInput)
        refreshAppearance()
        checkClipboardFreshness()
        if !isComposing && !isPanel && lastSwipe == nil { refreshAfterEdit() }
    }

    // MARK: Text target (host field, or our own query field while composing)

    private var proxy: UITextDocumentProxy { textDocumentProxy }

    private var contextBefore: String {
        isComposing ? model.queryBeforeCursor : (proxy.documentContextBeforeInput ?? "")
    }

    private func insert(_ s: String) {
        if isComposing {
            model.insertAtCursor(s)
            if isTranslating { scheduleTranslate() }
            if model.mode == .composing(.gif) { scheduleGIFSearch() }
        } else {
            proxy.insertText(s)
        }
    }

    private func deleteBackward(_ n: Int = 1) {
        guard n > 0 else { return }
        if isComposing {
            model.deleteBeforeCursor(n)
            if isTranslating { scheduleTranslate() }
            if model.mode == .composing(.gif) { scheduleGIFSearch() }
        } else {
            for _ in 0..<n { proxy.deleteBackward() }
        }
    }

    private func currentWord() -> String {
        String(contextBefore.reversed().prefix { $0.isLetter || $0 == "'" || $0 == "’" }.reversed())
    }

    private func insertLeadingSpaceIfNeeded() {
        guard let last = contextBefore.last else { return }
        if !last.isWhitespace && !"([{\"“‘/@#-_".contains(last) { insert(" ") }
    }

    // MARK: KeyboardViewDelegate

    func keyboardView(_ view: KeyboardView, didTrigger action: KeyAction) {
        switch action {
        case .char(let c): typeChar(c)
        case .space: typeSpace()
        case .backspace: backspace()
        case .ret: typeReturn()
        case .shift:
            shift = shift == .off ? .on : .off
            keyboard.shift = shift
        case .page(let p):
            page = p
            keyboard.page = p
        case .globe:
            advanceToNextInputMode()
        case .emoji:
            openEmoji()
        case .split:
            BloopSettings.splitKeyboard.toggle()
            keyboard.split = BloopSettings.splitKeyboard
        }
    }

    func keyboardViewDidDoubleTapShift(_ view: KeyboardView) {
        shift = .locked
        keyboard.shift = shift
    }

    func keyboardViewDeleteWord(_ view: KeyboardView) {
        let ctx = contextBefore
        guard !ctx.isEmpty else { return }
        let trailingSpaces = ctx.reversed().prefix { $0.isWhitespace }.count
        let rest = ctx.dropLast(trailingSpaces)
        let word = rest.reversed().prefix { !$0.isWhitespace }.count
        deleteBackward(max(1, trailingSpaces + word))
        resetTransientState()
        refreshAfterEdit()
    }

    func keyboardViewBeginGestureDelete(_ view: KeyboardView) {
        if let d = lastBackspaceDeleted { insert(d) }
        lastBackspaceDeleted = nil
        resetTransientState()
    }

    func keyboardViewGestureDeleteWord(_ view: KeyboardView) -> String? {
        let ctx = contextBefore
        guard !ctx.isEmpty else { return nil }
        let trailingSpaces = ctx.reversed().prefix { $0.isWhitespace }.count
        let word = ctx.dropLast(trailingSpaces).reversed().prefix { !$0.isWhitespace }.count
        let n = max(1, trailingSpaces + word)
        let removed = String(ctx.suffix(n))
        deleteBackward(n)
        refreshAfterEdit()
        return removed
    }

    func keyboardView(_ view: KeyboardView, restore text: String) {
        insert(text)
        refreshAfterEdit()
    }

    func keyboardView(_ view: KeyboardView, moveCursorBy offset: Int) {
        if isComposing {
            // Space-bar slide moves the cursor in Bloop's own field too.
            model.moveCursor(by: offset)
            resetTransientState()
            refreshAfterEdit()
            return
        }
        proxy.adjustTextPosition(byCharacterOffset: offset)
        resetTransientState()
        // The context updates a beat after the move.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in self?.refreshAfterEdit() }
    }

    func keyboardView(_ view: KeyboardView, didSwipe path: [CGPoint]) {
        guard page == .letters, Lexicon.shared.isLoaded else { return }
        dismissPasteOffer()
        let decoder = SwipeDecoder(keyCenters: keyboard.letterCenters, keyWidth: keyboard.letterKeyWidth)
        // The words the suggestion engine expects next break ties between same-shaped words
        // ("the"/"there", "he"/"her"). Wikipedia pairs help here whichever engine is picked.
        let expected = NextWordPredictor.shared.predictions(after: contextBefore, limit: 10, engine: .wikipedia)
        let words = decoder.decode(path, lexicon: .shared, limit: 4, expected: expected).map(applyShiftCase)
        guard let best = words.first else {
            Haptics.shared.failure()
            return
        }
        lastCorrection = nil
        insertLeadingSpaceIfNeeded()
        insert(best)
        learnLastWord()
        SwipeSamples.shared.swiped(best, path: path, keyCenters: keyboard.letterCenters, keyWidth: keyboard.letterKeyWidth)
        lastSwipe = (best, words)
        pendingAutoSpace = true
        autoSpaceInserted = false
        showSwipeSuggestions(primary: best, all: words)
        updateShift(afterEdit: true)
        model.fieldHasText = true
    }

    // MARK: Typing

    private func typeChar(_ c: String) {
        guard let ch = c.first else { return }
        SwipeSamples.shared.commit()
        dismissPasteOffer()
        let isWordChar = ch.isLetter || ch.isNumber
        let sentencePunct = ".,!?;:".contains(ch)
        if isWordChar, pendingAutoSpace { insertLeadingSpaceIfNeeded() }
        if sentencePunct, autoSpaceInserted, contextBefore.hasSuffix(" ") { deleteBackward() }
        pendingAutoSpace = false
        autoSpaceInserted = false
        lastSwipe = nil
        lastCorrection = nil

        let prevIsLetter = contextBefore.last?.isLetter == true
        if sentencePunct || "\"')]}".contains(ch) {
            commitWord(trailing: c)
            if sentencePunct, prevIsLetter, autoSpaceAfterPunctuationAllowed {
                insert(" ")
                autoSpaceInserted = true
            }
        } else {
            insert(c)
        }
        if page != .letters, c == "'" { setPage(.letters) }
        refreshAfterEdit()
    }

    private var autoSpaceAfterPunctuationAllowed: Bool {
        guard BloopSettings.autoSpaceAfterPunctuation, !isComposing else { return false }
        switch proxy.keyboardType ?? .default {
        case .URL, .emailAddress, .webSearch, .numbersAndPunctuation, .decimalPad, .numberPad, .twitter: return false
        default: return true
        }
    }

    /// Suggestion-strip chips for next-word guesses (best first in `next`).
    private func nextWordSuggestions(_ next: [String]) -> [Suggestion] {
        let cased = next.map { shouldAutoCapitalize() ? $0.prefix(1).uppercased() + $0.dropFirst() : $0 }
        // Most likely word in the middle, like the typing suggestions.
        let ordered = cased.count == 3 ? [cased[1], cased[0], cased[2]] : cased
        // After a space, still offer an emoji for the word you just finished.
        return withEmoji(ordered.map { Suggestion(text: $0, isPrimary: $0 == cased.first) },
                         for: NextWordPredictor.words(in: contextBefore).last ?? "")
    }

    /// Teaches the keyboard the word just finished: that you use it, and what it followed
    /// (host field only). Completions rely on this too, so it doesn't depend on next-word
    /// suggestions being shown; "Learn new words" is the switch.
    private func learnLastWord() {
        guard !isComposing, fieldHoldsProse else { return }
        NextWordPredictor.shared.learn(context: contextBefore)
    }

    /// False for web addresses, emails and numbers: what's typed there isn't how you write.
    private var fieldHoldsProse: Bool {
        switch proxy.keyboardType ?? .default {
        case .URL, .emailAddress, .numbersAndPunctuation, .decimalPad, .numberPad, .phonePad, .namePhonePad: false
        default: true
        }
    }

    private func typeSpace() {
        SwipeSamples.shared.commit()
        let now = CACurrentMediaTime()
        defer { if page != .letters { setPage(.letters) } }
        // Double-space → ". "
        if BloopSettings.doubleSpacePeriod, now - lastSpaceTime < 0.45,
           contextBefore.hasSuffix(" "), let prev = contextBefore.dropLast().last, prev.isLetter || prev.isNumber {
            deleteBackward()
            insert(". ")
            lastSpaceTime = 0
            resetTransientState()
            refreshAfterEdit()
            return
        }
        lastSpaceTime = now
        if autoSpaceInserted {
            // A suggestion already added the space.
            autoSpaceInserted = false
        } else if pendingAutoSpace {
            insert(" ")
        } else {
            commitWord(trailing: " ")
        }
        pendingAutoSpace = false
        lastSwipe = nil
        refreshAfterEdit()
    }

    /// Ends the current word with `trailing`, autocorrecting it if needed, and learns from it
    /// whatever ended it (space, punctuation or return).
    private func commitWord(trailing: String) {
        let word = currentWord()
        if BloopSettings.autocorrect, !word.isEmpty, let fix = suggester.autocorrection(for: word), fix != word {
            deleteBackward(word.count)
            insert(fix + trailing)
            lastCorrection = (word, fix, trailing)
        } else {
            noteTypedWord(word)
            insert(trailing)
            lastCorrection = nil
        }
        // An apostrophe may be the middle of the word ("don" + "'"): wait for its real end.
        if !word.isEmpty, trailing != "'" { learnLastWord() }
    }

    /// Gboard-style learning: a word typed and left as it is, that neither the dictionary nor
    /// the spell checker knows and autocorrect has no fix for, is learned once typed twice.
    /// (Picking the quoted word in the bar or undoing a correction still learns it at once.)
    private func noteTypedWord(_ word: String) {
        guard BloopSettings.learnNewWords, word.count >= 2, fieldHoldsProse,
              word.allSatisfy({ $0.isASCII && ($0.isLetter || $0 == "'") }) else { return }
        // A capital at the start of a sentence came from auto-capitalisation: it doesn't say
        // how the word is normally written, so wait for a use that does.
        let before = contextBefore.dropLast(word.count).trimmingCharacters(in: .whitespaces)
        let startsSentence = before.isEmpty || ".!?\n".contains(before.last!)
        if startsSentence, word.first!.isUppercase, String(word.dropFirst()) == word.dropFirst().lowercased() { return }
        guard !suggester.isKnown(word), suggester.autocorrection(for: word) == nil else { return }
        Lexicon.shared.noteTyped(word)
    }

    private func backspace() {
        if let c = lastCorrection, contextBefore.hasSuffix(c.corrected + c.trailing) {
            deleteBackward(c.corrected.count + c.trailing.count)
            insert(c.original)
            if BloopSettings.learnNewWords { Lexicon.shared.learn(c.original) }  // don't "fix" this word again
            lastCorrection = nil
            refreshAfterEdit()
            return
        }
        lastBackspaceDeleted = nil
        if let s = lastSwipe, contextBefore.hasSuffix(s.word) {
            deleteBackward(s.word.count)          // one backspace removes a whole swiped word
            SwipeSamples.shared.discard()
        } else if isComposing {
            deleteBackward()
        } else if let sel = proxy.selectedText, !sel.isEmpty {
            proxy.deleteBackward()
        } else {
            lastBackspaceDeleted = contextBefore.last.map(String.init)
            proxy.deleteBackward()
        }
        resetTransientState()
        refreshAfterEdit()
    }

    private func typeReturn() {
        SwipeSamples.shared.commit()
        if isComposing {
            submit()
            return
        }
        resetTransientState()
        commitWord(trailing: "\n")
        refreshAfterEdit()
    }

    private func resetTransientState() {
        pendingAutoSpace = false
        autoSpaceInserted = false
        lastSwipe = nil
        lastCorrection = nil
    }

    private func setPage(_ p: KeyPage) {
        page = p
        keyboard.page = p
    }

    private func applyShiftCase(_ w: String) -> String {
        switch shift {
        case .locked: w.uppercased()
        case .on: w.prefix(1).uppercased() + w.dropFirst()
        case .off: w
        }
    }

    // MARK: Suggestions

    private func pick(_ s: Suggestion) {
        Haptics.shared.key()
        if s.isEmoji {
            // Keep the word and add the emoji after it: "laugh 😂".
            if let last = contextBefore.last, !last.isWhitespace { insert(" ") }
            insert(s.text + " ")
            EmojiStore.shared.noteUsed(s.text)
            lastSwipe = nil
            lastCorrection = nil
            pendingAutoSpace = false
            autoSpaceInserted = true
            refreshAfterEdit()
            return
        }
        if let swipe = lastSwipe, contextBefore.hasSuffix(swipe.word) {
            deleteBackward(swipe.word.count)
            insert(s.text)
            SwipeSamples.shared.corrected(to: s.text)
            lastSwipe = (s.text, swipe.alternatives)
            pendingAutoSpace = true
            showSwipeSuggestions(primary: s.text, all: swipe.alternatives)
            return
        }
        let word = currentWord()
        deleteBackward(word.count)
        if word.isEmpty, let last = contextBefore.last, !last.isWhitespace { insert(" ") }
        insert(s.text + " ")
        if s.isLiteral, BloopSettings.learnNewWords { Lexicon.shared.learn(s.text) }
        learnLastWord()
        autoSpaceInserted = true
        pendingAutoSpace = false
        lastCorrection = nil
        refreshAfterEdit()
    }

    private func showSwipeSuggestions(primary: String, all: [String]) {
        let others = all.filter { $0 != primary }
        var list: [Suggestion] = []
        if let a = others.first { list.append(Suggestion(text: a)) }
        list.append(Suggestion(text: primary, isPrimary: true))
        if others.count > 1 { list.append(Suggestion(text: others[1])) }
        model.suggestions = withEmoji(list, for: primary)
    }

    /// Puts a matching emoji ("laugh" → 😂) in the right-hand slot, like Gboard.
    private func withEmoji(_ list: [Suggestion], for word: String) -> [Suggestion] {
        guard BloopSettings.emojiSuggestions, !isComposing, !word.isEmpty,
              let emoji = EmojiStore.shared.suggestion(for: word) else { return list }
        var out = list
        let chip = Suggestion(text: emoji, isEmoji: true)
        if out.count >= 3 { out[2] = chip } else { out.append(chip) }
        return out
    }

    private func refreshAfterEdit() {
        model.toolbarExpanded = false   // typing brings the suggestions back
        suggester.cancel()              // a result for an earlier word must not land now
        // Cursor in the middle of a word ("i|s"): suggestions would only see half of it.
        let charAfterCursor: Character? = isComposing
            ? model.query.dropFirst(min(model.queryCursor, model.query.count)).first
            : proxy.documentContextAfterInput?.first
        let insideWord = charAfterCursor.map { $0.isLetter || $0 == "'" } ?? false
        if model.mode == .composing(.ask) {
            // No suggestion strip in AI mode (space still autocorrects).
            model.suggestions = []
        } else if lastSwipe == nil, insideWord {
            model.suggestions = []
        } else if lastSwipe == nil {
            let word = currentWord()
            if !word.isEmpty {
                AIPredictor.shared.cancel()
                // Worked out in the background so the next tap isn't held up.
                let before = String(contextBefore.dropLast(word.count))
                suggester.suggestions(for: word, after: before) { [weak self] list in
                    guard let self, self.lastSwipe == nil, self.currentWord() == word else { return }
                    self.model.suggestions = self.withEmoji(list, for: word)
                }
            } else if BloopSettings.nextWordSuggestions, !isComposing,
                      // Nothing typed yet → show the toolbar, not guesses.
                      !contextBefore.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                      contextBefore.last.map({ $0.isWhitespace }) ?? true {
                let table = NextWordPredictor.shared.predictions(after: contextBefore)
                model.suggestions = nextWordSuggestions(table)
                // Apple Intelligence engine: blend in the model's guess when it arrives, if the
                // text hasn't changed meanwhile.
                if BloopSettings.suggestionEngine == .ai {
                    let asked = contextBefore
                    AIPredictor.shared.predict(after: asked) { [weak self] words in
                        guard let self, self.contextBefore == asked, self.currentWord().isEmpty,
                              !self.isComposing, self.lastSwipe == nil else { return }
                        self.model.suggestions = self.nextWordSuggestions(AIPredictor.blend(ai: words, table: table))
                    }
                }
            } else {
                model.suggestions = []
            }
        }
        if !isComposing {
            model.fieldHasText = !(proxy.documentContextBeforeInput ?? "").isEmpty
                || !(proxy.selectedText ?? "").isEmpty
                || !(proxy.documentContextAfterInput ?? "").isEmpty
        }
        updateShift(afterEdit: true)
    }

    private func updateShift(afterEdit: Bool) {
        guard shift != .locked else { return }
        shift = shouldAutoCapitalize() ? .on : .off
        keyboard.shift = shift
    }

    private func shouldAutoCapitalize() -> Bool {
        guard BloopSettings.autoCapitalize else { return false }
        if case .composing(.emoji) = model.mode { return false }
        if case .composing(.language) = model.mode { return false }
        if case .composing(.gif) = model.mode { return false }
        let ctx = contextBefore
        if !isComposing {
            switch proxy.autocapitalizationType ?? .sentences {
            case .none: return false
            case .allCharacters: return true
            case .words: return ctx.isEmpty || ctx.last!.isWhitespace
            default: break
            }
        }
        if ctx.isEmpty { return true }
        guard let last = ctx.last, last.isWhitespace else { return false }
        if last.isNewline { return true }
        let trimmed = ctx.trimmingCharacters(in: .whitespaces)
        guard let end = trimmed.last else { return true }
        return ".!?\n".contains(end)
    }

    // MARK: Appearance & layout

    /// The lightest background that still receives touches (see `refreshAppearance`).
    static let touchableClear = UIColor(white: 0.5, alpha: 0.01)

    private func refreshAppearance() {
        let dark = proxy.keyboardAppearance == .dark || traitCollection.userInterfaceStyle == .dark
        var seamless = BloopSettings.seamlessBackground
        var theme = KeyboardTheme.resolve(BloopSettings.themeID, systemDark: dark,
                                          accentHex: BloopSettings.accentHex, seamless: seamless)
        // iOS's panel follows the host app, not our theme: in a light app (Amazon) it stays
        // light, so a dark theme's white text and icons would sit on a light panel (and a light
        // theme's dark ones on a dark panel). Seamless only where the two match; otherwise the
        // theme paints its own background, as with Seamless off.
        if seamless, theme.isDark != dark {
            seamless = false
            theme = KeyboardTheme.resolve(BloopSettings.themeID, systemDark: dark,
                                          accentHex: BloopSettings.accentHex, seamless: false)
        }
        if keyboard.theme.id != theme.id || model.theme.id != theme.id {
            keyboard.theme = theme
            model.theme = theme
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            backgroundLayer.colors = (theme.backgroundColors.count > 1 ? theme.backgroundColors
                                      : theme.backgroundColors + theme.backgroundColors).map(\.cgColor)
            CATransaction.commit()
        }
        // iOS 26 draws its own keyboard panel around third-party keyboards (including a strip
        // above them we can't paint). Seamless: sit directly on that panel like Apple's keyboard.
        // Off: paint the theme's background (iOS's strip then shows above it).
        backgroundLayer.isHidden = seamless
        // Never fully clear: iOS doesn't deliver touches that land on fully transparent pixels of
        // a keyboard extension, so with the seamless background every tap in the gaps between
        // keys (a fifth of the keyboard) silently vanished. This is invisible but still counts.
        view.backgroundColor = Self.touchableClear
        // Bar size follows the same setting at the same moment (it can change while we're loaded).
        // Seamless: 32 pt, centred, tuned for the ~16 pt of panel iOS often adds above us.
        // Off: our painted area starts at our top edge; 38 pt with icons 9.5 pt lower gives
        // ~16 pt above and below inside it (measured on device).
        let (barHeight, barLift): (CGFloat, CGFloat) = seamless ? (32, 0) : (38, 9.5)
        if model.barHeight != barHeight || model.barLift != barLift {
            model.barHeight = barHeight
            model.barLift = barLift
            if heightConstraint != nil { updateLayout() }
        }
        keyboard.keyBorders = BloopSettings.keyBorders
        keyboard.needsGlobe = needsInputModeSwitchKey
        if let kind = model.kind, isComposing {
            keyboard.returnLabel = kind == .ask ? "Ask" : (kind == .search || kind == .gif) ? "Search" : "Done"
            keyboard.returnIsPrimary = true
        } else {
            let (label, primary) = returnKeyStyle(proxy.returnKeyType ?? .default)
            keyboard.returnLabel = label
            keyboard.returnIsPrimary = primary
        }
    }

    private func returnKeyStyle(_ t: UIReturnKeyType) -> (String?, Bool) {
        switch t {
        case .go: ("go", true)
        case .google, .yahoo, .search: ("search", true)
        case .join: ("join", true)
        case .next: ("next", false)
        case .route: ("route", true)
        case .send: ("send", true)
        case .done: ("done", true)
        case .continue: ("continue", true)
        default: (nil, false)
        }
    }

    private func updateLayout() {
        let landscape = traitCollection.verticalSizeClass == .compact
        keyboard.rowHeight = (landscape ? 40 : 54) * BloopSettings.keyboardHeight.scale
        // Under the field: quick actions for AI (when there's text to act on), suggestions
        // for web search.
        let chips: CGFloat = model.mode == .composing(.ask) ? (model.showsQuickActions ? 38 : 0)
            : model.mode == .composing(.search) ? 38
            : (model.mode == .composing(.emoji) || model.mode == .composing(.language)) ? 46
            : model.mode == .composing(.gif) ? 96
            : isTranslating ? 38 + (model.translateError == nil ? 0 : 28) + (model.downloadOffer == nil ? 0 : 40) : 0
        // A row under the field gets a gap between the two.
        let under = chips > 0 ? chips + AssistantModel.fieldGap : 0
        topBarHeight.constant = model.rowHeight + under
        heightConstraint.constant = model.rowHeight + under + keyboard.preferredHeight
        panel.view.isHidden = !isPanel
        keyboard.isHidden = isPanel
        keyboard.setNeedsLayout()
    }

    // MARK: Assistant

    private func wireModel() {
        model.onSuggestion = { [weak self] in self?.pick($0) }
        model.onOpen = { [weak self] in self?.openAssistant($0) }
        model.onClose = { [weak self] in self?.closeAssistant() }
        model.onSubmit = { [weak self] in self?.submit() }
        model.onEditQuery = { [weak self] in
            guard let self, let kind = model.kind else { return }
            model.mode = .composing(kind)
            refreshAppearance()
            updateLayout()
        }
        model.onQuickAction = { [weak self] in self?.runQuickAction($0) }
        model.onOpenSettings = { [weak self] in
            guard let self else { return }
            Haptics.shared.modifier()
            aiTask?.cancel()
            model.mode = .settings
            updateLayout()
        }
        model.onInsertEmoji = { [weak self] in self?.insertEmoji($0) }
        model.onOpenClipboard = { [weak self] in self?.openClipboard() }
        model.onOpenTranslate = { [weak self] in self?.openTranslate() }
        model.onSearchTab = { [weak self] tab in
            guard let self else { return }
            Haptics.shared.selectionTick()
            model.searchTab = tab
            if tab == .images, model.imageResults.isEmpty, !model.imagesLoading { loadImages() }
        }
        model.onCopyImage = { [weak self] img in self?.copyImage(img, thenShowKeys: false) }
        model.onSendImage = { [weak self] img in self?.copyImage(img, thenShowKeys: true) }
        model.onRetryImages = { [weak self] in
            Haptics.shared.modifier()
            self?.loadImages()
        }
        model.onOpenGIF = { [weak self] in self?.openGIFs() }
        model.onGIFTab = { [weak self] tab in
            guard let self else { return }
            Haptics.shared.selectionTick()
            model.gifTab = tab
            loadGIFs()
        }
        model.onSendGIF = { [weak self] item in self?.sendGIF(item, thenShowKeys: true) }
        model.onCopyGIF = { [weak self] item in self?.sendGIF(item, thenShowKeys: false) }
        model.onGIFSearch = { [weak self] in
            guard let self else { return }
            Haptics.shared.modifier()
            model.query = model.gifQuery
            model.gifLiveResults = []
            model.mode = .composing(.gif)
            setPage(.letters)
            refreshAppearance()
            updateShift(afterEdit: true)
            updateLayout()
            if !model.query.isEmpty { scheduleGIFSearch() }
        }
        model.onClearGIFSearch = { [weak self] in
            guard let self else { return }
            Haptics.shared.selectionTick()
            model.gifQuery = ""
            loadGIFs()
        }
        model.onPickLanguage = { [weak self] source in
            guard let self else { return }
            Haptics.shared.modifier()
            model.languagePickSource = source
            model.mode = .languages(source: source)
            updateLayout()
        }
        model.onDeclineDownload = { [weak self] in
            guard let self, let offer = model.downloadOffer else { return }
            Haptics.shared.selectionTick()
            TranslateService.declineDownload(offer.from, offer.to)
            model.downloadOffer = nil
            updateLayout()
            scheduleTranslate()   // now uses Apple Intelligence for this pair
        }
        model.onDownloadLanguage = { [weak self] in
            guard let self, let offer = model.downloadOffer else { return }
            Haptics.shared.modifier()
            model.isDownloading = true
            model.downloadConfig = .init(source: Locale.Language(identifier: offer.from),
                                         target: Locale.Language(identifier: offer.to))
        }
        model.onDownloadFinished = { [weak self] ok in
            guard let self else { return }
            model.isDownloading = false
            model.downloadConfig = nil
            if ok {
                Haptics.shared.success()
                model.downloadOffer = nil
                scheduleTranslate()
            } else {
                model.translateError = "Couldn't download here. Open the Bloop app → Translate → Download."
            }
            updateLayout()
        }
        model.onLanguageSearch = { [weak self] in
            guard let self else { return }
            Haptics.shared.modifier()
            savedTranslateQuery = model.query   // the search box reuses the field; keep the sentence
            model.query = ""
            model.mode = .composing(.language)
            setPage(.letters)
            refreshAppearance()
            updateShift(afterEdit: true)
            updateLayout()
        }
        model.onSelectLanguage = { [weak self] code in
            guard let self else { return }
            let source: Bool
            if case .languages(let s) = model.mode { source = s }
            else if model.mode == .composing(.language) { source = model.languagePickSource }
            else { return }
            if model.mode == .composing(.language) { model.query = savedTranslateQuery }
            Haptics.shared.selectionTick()
            if source {
                model.translateSource = code
                BloopSettings.translateSource = code
            } else if !code.isEmpty {
                model.translateTarget = code
                BloopSettings.translateTarget = code
            }
            model.downloadOffer = nil
            guard !model.translateTarget.isEmpty else { return }   // still need a target
            model.mode = .composing(.translate)
            refreshAppearance()
            updateLayout()
            scheduleTranslate()
        }
        model.onSwapLanguages = { [weak self] in
            guard let self else { return }
            Haptics.shared.selectionTick()
            let newSource = model.translateTarget
            let oldSource = model.translateSource.isEmpty ? model.detectedSource : model.translateSource
            let newTarget = oldSource.isEmpty ? "en" : oldSource
            model.translateSource = newSource
            model.translateTarget = newTarget
            BloopSettings.translateSource = newSource
            BloopSettings.translateTarget = newTarget
            scheduleTranslate()
        }
        model.onPasteFresh = { [weak self] in self?.pasteFreshClipboard() }
        model.onPasteClip = { [weak self] item in
            guard let self else { return }
            if item.isImage {
                // Keyboards can only type text, so an image goes back on the clipboard for a normal paste.
                guard let data = ClipboardStore.shared.imageData(for: item) else { return }
                UIPasteboard.general.setData(data, forPasteboardType: UTType.jpeg.identifier)
                capturedChangeCount = UIPasteboard.general.changeCount
                markClipboardSeen()
                Haptics.shared.success()
                showKeysForPasting("Image")
                return
            }
            Haptics.shared.key()
            model.mode = .typing
            proxy.insertText(item.text)
            resetTransientState()
            refreshAppearance()
            refreshAfterEdit()
            updateLayout()
        }
        model.onPinClip = { [weak self] id in
            Haptics.shared.selectionTick()
            ClipboardStore.shared.togglePin(id)
            self?.model.clipItems = ClipboardStore.shared.items
        }
        model.onDeleteClip = { [weak self] id in
            Haptics.shared.selectionTick()
            ClipboardStore.shared.remove(id)
            self?.model.clipItems = ClipboardStore.shared.items
        }
        model.onClearClips = { [weak self] in
            Haptics.shared.modifier()
            ClipboardStore.shared.clearUnpinned()
            self?.model.clipItems = ClipboardStore.shared.items
        }
        model.onEmojiBackspace = { [weak self] in
            guard let self else { return }
            Haptics.shared.modifier()
            proxy.deleteBackward()
            resetTransientState()
        }
        model.onEmojiSearch = { [weak self] in
            guard let self else { return }
            Haptics.shared.modifier()
            model.query = ""
            model.mode = .composing(.emoji)
            setPage(.letters)
            refreshAppearance()
            updateShift(afterEdit: true)
            updateLayout()
        }
        model.onSkinTone = { [weak self] tone in
            self?.model.skinTone = tone
            BloopSettings.emojiSkinTone = tone
        }
        model.onSettingsChanged = { [weak self] in
            guard let self else { return }
            applySettings()
            refreshAppearance()
            updateLayout()
        }
        model.onInsert = { [weak self] in self?.insertAnswer($0, replacing: false) }
        model.onReplace = { [weak self] in self?.insertAnswer($0, replacing: true) }
        model.onCopy = { [weak self] text in
            guard let self else { return }
            if hasFullAccess {
                UIPasteboard.general.string = text
                rememberOwnCopy(text)
                Haptics.shared.success()
                model.flash("Copied")
            } else {
                model.flash("Turn on Full Access to copy")
            }
        }
        model.onOpenURL = { [weak self] in self?.open($0) }
    }

    // MARK: GIFs

    private var gifTask: Task<Void, Never>?
    private var gifLiveTask: Task<Void, Never>?

    private func openGIFs() {
        Haptics.shared.modifier()
        aiTask?.cancel()
        resetTransientState()
        model.query = ""
        model.mode = .gif
        refreshAppearance()
        updateLayout()
        if model.gifResults.isEmpty || model.gifTab == .recent { loadGIFs() }
    }

    private func backToGIFPanel() {
        Haptics.shared.modifier()
        gifLiveTask?.cancel()
        model.query = ""
        model.mode = .gif
        refreshAppearance()
        updateLayout()
    }

    /// Fills the panel: recents, trending, or the current search.
    private func loadGIFs() {
        gifTask?.cancel()
        model.gifError = nil
        if model.gifTab == .recent {
            model.gifResults = BloopSettings.recentGIFs
            model.gifLoading = false
            return
        }
        guard hasFullAccess, GiphyService.hasKey else { model.gifResults = []; return }
        model.gifLoading = true
        model.gifResults = []
        let stickers = model.gifTab == .stickers, q = model.gifQuery
        gifTask = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let items = q.isEmpty ? try await GiphyService.trending(stickers: stickers)
                                      : try await GiphyService.search(q, stickers: stickers)
                guard !Task.isCancelled else { return }
                model.gifResults = items
            } catch is CancellationError {
            } catch {
                model.gifError = error.localizedDescription
            }
            model.gifLoading = false
        }
    }

    /// Live results while typing a search (waits for a pause in typing).
    private func scheduleGIFSearch() {
        gifLiveTask?.cancel()
        let q = model.query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty, hasFullAccess, GiphyService.hasKey else { model.gifLiveResults = []; return }
        let stickers = model.gifTab == .stickers
        gifLiveTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(380))
            guard let self, !Task.isCancelled else { return }
            if let items = try? await GiphyService.search(q, stickers: stickers), !Task.isCancelled {
                model.gifLiveResults = items
            }
        }
    }

    /// Keyboards can only type text, so a GIF goes on the clipboard (still animated) for pasting.
    /// iOS gives keyboards no way to insert images or GIFs into the text field (text only), so
    /// "adding" one means copying it and returning to the keys, ready for Paste in the chat.
    private func showKeysForPasting(_ what: String) {
        model.previewImage = nil
        model.gifOptions = nil
        closeAssistant()
        model.flash("\(what) copied. Touch and hold the message box, then tap Paste.")
    }

    private func sendGIF(_ item: GIFItem, thenShowKeys: Bool) {
        guard hasFullAccess else {
            model.flash("Turn on Full Access to copy GIFs")
            return
        }
        Haptics.shared.key()
        model.flash("Copying GIF…")
        Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let data = try await GiphyService.data(for: item)
                UIPasteboard.general.setData(data, forPasteboardType: UTType.gif.identifier)
                capturedChangeCount = UIPasteboard.general.changeCount
                markClipboardSeen()
                var recents = BloopSettings.recentGIFs.filter { $0.id != item.id }
                recents.insert(item, at: 0)
                BloopSettings.recentGIFs = recents
                Haptics.shared.success()
                if thenShowKeys {
                    showKeysForPasting(item.isSticker ? "Sticker" : "GIF")
                } else {
                    model.flash(item.isSticker ? "Sticker copied" : "GIF copied")
                }
            } catch {
                Haptics.shared.failure()
                model.flash("Couldn't copy that GIF")
            }
        }
    }

    // MARK: Image search

    private var imageTask: Task<Void, Never>?

    /// Images load only when you open the Images tab (saves data and keyboard memory).
    private func loadImages() {
        let q = model.query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard hasFullAccess, !q.isEmpty else { return }
        imageTask?.cancel()
        model.imagesLoading = true
        model.imagesError = nil
        imageTask = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let outcome = try await ImageSearch.searchDetailed(q)
                guard !Task.isCancelled else { return }
                model.imageResults = outcome.results
                model.imagesProvider = outcome.provider
                model.imagesNote = outcome.note
            } catch is CancellationError {
            } catch WebSearchError.noResults {
                model.imagesError = "No images found for “\(q)”."
            } catch {
                // Say what actually went wrong (bad key, monthly limit, timeout, offline…).
                model.imagesError = (error as? LocalizedError)?.errorDescription
                    ?? "Couldn't load images: \(ImageSearch.describe(error))."
            }
            model.imagesLoading = false
        }
    }

    /// Long-press / "Copy image": puts the picture on the clipboard (keyboards can't insert
    /// images directly) and adds it to the clipboard history.
    private func copyImage(_ img: ImageResult, thenShowKeys: Bool) {
        guard hasFullAccess else {
            model.flash("Turn on Full Access to copy images")
            return
        }
        Haptics.shared.longPress()
        model.flash("Copying image…")
        Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let (data, uti) = try await ImageSearch.clipboardData(for: img)
                UIPasteboard.general.setData(data, forPasteboardType: uti)
                capturedChangeCount = UIPasteboard.general.changeCount
                markClipboardSeen()
                ClipboardStore.shared.addImage(data: data)
                Haptics.shared.success()
                if thenShowKeys {
                    showKeysForPasting("Image")
                } else {
                    model.flash("Image copied")
                }
            } catch {
                Haptics.shared.failure()
                model.flash("Couldn't copy that image")
            }
        }
    }

    // MARK: Translate

    private func openTranslate() {
        Haptics.shared.modifier()
        aiTask?.cancel()
        resetTransientState()
        // A saved language that's no longer offered (e.g. Google-only without a key) is cleared.
        let offered = Set(TranslateService.available.map(\.id))
        model.translateSource = offered.contains(BloopSettings.translateSource) ? BloopSettings.translateSource : ""
        model.translateTarget = offered.contains(BloopSettings.translateTarget) ? BloopSettings.translateTarget : ""
        model.detectedSource = ""
        model.translateError = nil
        model.isTranslating = false
        model.downloadOffer = nil
        model.query = ""
        translationMarked = false
        setPage(.letters)
        // First time: pick the language to translate into.
        model.mode = model.translateTarget.isEmpty ? .languages(source: false) : .composing(.translate)
        refreshAppearance()
        updateShift(afterEdit: true)
        updateLayout()
    }

    private func scheduleTranslate() {
        translateTask?.cancel()
        let text = model.query
        guard !model.translateTarget.isEmpty else { return }
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            showTranslation("")
            model.isTranslating = false
            model.translateError = nil
            updateLayout()
            return
        }
        model.isTranslating = true
        let source = model.translateSource, target = model.translateTarget, access = hasFullAccess
        translateTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(280))   // wait for a pause in typing
            guard let self, !Task.isCancelled else { return }
            do {
                let r = try await TranslateService.translate(text, from: source, to: target, hasFullAccess: access)
                guard !Task.isCancelled else { return }
                model.detectedSource = r.detectedSource
                model.translateError = nil
                showTranslation(r.text)
            } catch TranslateError.needsDownload(let from, let to) {
                guard !Task.isCancelled else { return }
                // Ask; never download without a tap.
                model.translateError = nil
                model.downloadOffer = .init(from: from, to: to)
            } catch {
                guard !Task.isCancelled else { return }
                model.translateError = error.localizedDescription
            }
            model.isTranslating = false
            updateLayout()
        }
    }

    /// Shows the live translation in the text field as marked (composing) text, the way
    /// CJK keyboards do: the host replaces it atomically, so nothing else gets deleted.
    private func showTranslation(_ text: String) {
        if text.isEmpty {
            if translationMarked { proxy.setMarkedText("", selectedRange: NSRange(location: 0, length: 0)) }
            return
        }
        if !translationMarked, let last = proxy.documentContextBeforeInput?.last, !last.isWhitespace {
            proxy.insertText(" ")
        }
        proxy.setMarkedText(text, selectedRange: NSRange(location: (text as NSString).length, length: 0))
        translationMarked = true
    }

    /// Done: keep the translation, clear the field for the next sentence.
    private func commitTranslation() {
        Haptics.shared.modifier()
        let pending = translateTask
        Task { @MainActor [weak self] in
            await pending?.value
            guard let self else { return }
            if translationMarked {
                proxy.unmarkText()
                translationMarked = false
            }
            model.query = ""
            model.translateError = nil
            updateShift(afterEdit: true)
            updateLayout()
        }
    }

    // MARK: Clipboard
    //
    // The clipboard's *contents* are read only after the user taps 📋 or Paste. Checking
    // `changeCount` / `hasStrings` doesn't read anything and doesn't trigger iOS's paste prompt.

    private func checkClipboardFreshness() {
        guard hasFullAccess else { model.clipboardFresh = false; return }
        let pb = UIPasteboard.general
        if BloopSettings.clipboardSeenChangeCount == 0 {
            // First run: don't offer whatever was copied long ago.
            BloopSettings.clipboardSeenChangeCount = pb.changeCount
        }
        model.clipboardFresh = pb.changeCount != BloopSettings.clipboardSeenChangeCount && pb.hasStrings
    }

    /// The Paste chip is an offer for an empty moment: once you start typing instead, it steps
    /// aside so the bar has room for all three suggestions. What you copied is still in the
    /// clipboard panel.
    private func dismissPasteOffer() {
        if model.clipboardFresh { markClipboardSeen() }
    }

    private func markClipboardSeen() {
        BloopSettings.clipboardSeenChangeCount = UIPasteboard.general.changeCount
        model.clipboardFresh = false
    }

    /// Text Bloop itself copied (answers, links) goes straight into the history.
    private func rememberOwnCopy(_ text: String) {
        ClipboardStore.shared.add(text)
        markClipboardSeen()
    }

    private func pasteFreshClipboard() {
        guard hasFullAccess, let text = UIPasteboard.general.string, !text.isEmpty else {
            markClipboardSeen()
            return
        }
        Haptics.shared.key()
        if pendingAutoSpace, let last = proxy.documentContextBeforeInput?.last, !last.isWhitespace {
            proxy.insertText(" ")
        }
        proxy.insertText(text)
        ClipboardStore.shared.add(text)
        markClipboardSeen()
        resetTransientState()
        refreshAfterEdit()
    }

    /// Clipboard change count already copied into the history (this keyboard session).
    private var capturedChangeCount = -1

    /// Raw image bytes from the clipboard without decoding a full-size UIImage.
    private static func imageData(from pb: UIPasteboard) -> Data? {
        for type in [UTType.png, .jpeg, .heic, .tiff, .gif, .webP] {
            if let d = pb.data(forPasteboardType: type.identifier) { return d }
        }
        return pb.image?.jpegData(compressionQuality: 0.85)
    }

    private func openClipboard() {
        Haptics.shared.modifier()
        aiTask?.cancel()
        resetTransientState()
        let store = ClipboardStore.shared
        store.reload()
        // You asked to see the clipboard, so this is when we read what's currently copied
        // (only if it changed since we last looked, so the list doesn't reshuffle).
        let pb = UIPasteboard.general
        if hasFullAccess, BloopSettings.clipboardHistory, pb.changeCount != capturedChangeCount {
            capturedChangeCount = pb.changeCount
            if pb.hasImages, let data = Self.imageData(from: pb) {
                store.addImage(data: data)
            }
            if pb.hasStrings, let current = pb.string {
                store.add(current)
            }
        }
        markClipboardSeen()
        model.clipItems = store.items
        model.mode = .clipboard
        refreshAppearance()
        updateLayout()
    }

    // MARK: Emoji

    private func openEmoji() {
        aiTask?.cancel()
        resetTransientState()
        model.recentEmoji = EmojiStore.shared.mostUsed
        model.skinTone = BloopSettings.emojiSkinTone
        model.query = ""
        model.mode = .emoji
        refreshAppearance()
        updateLayout()
    }

    private func backToEmojiPanel() {
        Haptics.shared.modifier()
        model.query = ""
        model.mode = .emoji
        refreshAppearance()
        updateLayout()
    }

    /// Emoji always go into the host text field, even while typing an emoji search.
    private func insertEmoji(_ emoji: String) {
        Haptics.shared.key()
        if pendingAutoSpace, let last = proxy.documentContextBeforeInput?.last, !last.isWhitespace {
            proxy.insertText(" ")
        }
        proxy.insertText(emoji)
        resetTransientState()
        EmojiStore.shared.noteUsed(emoji)
        // Don't reshuffle the grid under the finger; recents refresh next time the panel opens.
        if model.mode != .emoji { model.recentEmoji = EmojiStore.shared.mostUsed }
        model.fieldHasText = true
    }

    private func openAssistant(_ kind: AssistantKind) {
        if kind == .ask {
            switch AIService.support {
            case .available: break
            case .needsSetup(let reason):
                model.aiSupport = .needsSetup(reason)
                Haptics.shared.failure()
                model.flash(reason)   // e.g. "Turn on Apple Intelligence in Settings…"
                return
            case .unsupported:
                model.aiSupport = .unsupported
                return
            }
        }
        Haptics.shared.modifier()
        aiTask?.cancel()
        model.resetAnswer()
        model.query = ""
        model.mode = .composing(kind)
        model.aiUnavailableReason = AIService.onDeviceUnavailableReason
        resetTransientState()
        setPage(.letters)
        refreshAppearance()
        refreshAfterEdit()
        updateLayout()
        AIService.prewarm()
    }

    /// The sentence being translated, set aside while you search for a language.
    private var savedTranslateQuery = ""

    private func backToLanguageList() {
        Haptics.shared.modifier()
        model.query = savedTranslateQuery
        model.mode = .languages(source: model.languagePickSource)
        refreshAppearance()
        updateLayout()
    }

    private func closeAssistant() {
        if case .composing(.emoji) = model.mode {
            backToEmojiPanel()
            return
        }
        if model.mode == .composing(.language) {
            backToLanguageList()
            return
        }
        if model.mode == .composing(.gif) {
            backToGIFPanel()
            return
        }
        if isTranslating || { if case .languages = model.mode { return true } else { return false } }() {
            translateTask?.cancel()
            if translationMarked { proxy.unmarkText(); translationMarked = false }  // keep what was translated
            model.isTranslating = false
            model.translateError = nil
        }
        Haptics.shared.modifier()
        aiTask?.cancel()
        model.mode = .typing
        model.query = ""
        model.resetAnswer()
        refreshAppearance()
        refreshAfterEdit()
        updateLayout()
    }

    private func submit() {
        if case .composing(.emoji) = model.mode {
            backToEmojiPanel()
            return
        }
        if isTranslating {
            commitTranslation()
            return
        }
        if model.mode == .composing(.language) {
            backToLanguageList()
            return
        }
        if model.mode == .composing(.gif) {
            // Show the full grid for this search.
            model.gifQuery = model.query.trimmingCharacters(in: .whitespacesAndNewlines)
            if model.gifTab == .recent { model.gifTab = .gifs }
            backToGIFPanel()
            loadGIFs()
            return
        }
        let q = model.query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let kind = model.kind, !q.isEmpty else { return }
        Haptics.shared.modifier()
        model.resetAnswer()
        model.mode = .showing(kind)
        resetTransientState()
        refreshAppearance()
        updateLayout()
        switch kind {
        case .ask: stream(.ask(q))
        case .search: search(q)
        case .emoji, .translate, .language, .gif: break
        }
    }

    private func runQuickAction(_ action: QuickAction) {
        let selected = proxy.selectedText ?? ""
        let text = selected.isEmpty ? (proxy.documentContextBeforeInput ?? "") : selected
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        Haptics.shared.modifier()
        model.resetAnswer()
        model.query = action.title
        model.transformedText = selected.isEmpty ? text : ""
        model.mode = .showing(.ask)
        refreshAppearance()
        updateLayout()
        stream(.transform(instruction: action.instruction, text: text))
    }

    private func stream(_ task: AITask) {
        aiTask?.cancel()
        model.isWorking = true
        aiTask = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                for try await partial in AIService.stream(task) {
                    self.model.answer = partial
                }
                self.model.isWorking = false
                Haptics.shared.success()
            } catch is CancellationError {
            } catch {
                self.model.isWorking = false
                self.model.error = error.localizedDescription
            }
        }
    }

    private func search(_ q: String) {
        aiTask?.cancel()
        guard hasFullAccess else {
            model.error = WebSearchError.noFullAccess.localizedDescription
            return
        }
        model.isWorking = true
        aiTask = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let results = try await WebSearch.search(q)
                guard !Task.isCancelled else { return }
                self.model.results = results
                self.model.isWorking = false
                Haptics.shared.success()
            } catch is CancellationError {
            } catch {
                self.model.isWorking = false
                if self.model.results.isEmpty { self.model.error = error.localizedDescription }
            }
        }
    }

    private func insertAnswer(_ text: String, replacing: Bool) {
        let original = model.transformedText
        aiTask?.cancel()
        model.mode = .typing
        model.query = ""
        model.resetAnswer()
        if replacing, let original, !original.isEmpty {
            for _ in 0..<original.count { proxy.deleteBackward() }
        } else if !replacing {
            let before = proxy.documentContextBeforeInput ?? ""
            if let last = before.last, !last.isWhitespace { proxy.insertText(" ") }
        }
        // With a selection, insertText replaces it.
        proxy.insertText(text)
        Haptics.shared.success()
        refreshAppearance()
        refreshAfterEdit()
        updateLayout()
    }

    /// Keyboards can't open Safari (extension-safe APIs only), so links are copied instead.
    private func open(_ url: URL) {
        guard hasFullAccess else {
            model.flash("Turn on Full Access to copy links")
            return
        }
        UIPasteboard.general.string = url.absoluteString
        rememberOwnCopy(url.absoluteString)
        Haptics.shared.success()
        model.flash("Link copied, paste it in Safari")
    }
}
