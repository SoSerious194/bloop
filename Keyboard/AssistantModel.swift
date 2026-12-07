import Foundation
import Translation
import Observation

enum AssistantKind: Equatable {
    case ask, search, emoji, translate
    /// Searching GIPHY.
    case gif
    /// Searching the translate language list.
    case language
}

enum SearchTab: Equatable { case all, images }

/// State shared by the keyboard controller and its SwiftUI top bar / panel.
@MainActor
@Observable
final class AssistantModel {
    enum Mode: Equatable {
        case typing
        /// Typing a question/search into the keyboard's own field.
        case composing(AssistantKind)
        /// Showing an answer / results in place of the keys.
        case showing(AssistantKind)
        /// Keyboard settings in place of the keys.
        case settings
        /// The emoji picker in place of the keys.
        case emoji
        /// Clipboard history in place of the keys.
        case clipboard
        /// Picking the translate source (true) or target (false) language.
        case languages(source: Bool)
        /// The GIF / sticker picker in place of the keys.
        case gif
    }

    var mode: Mode = .typing
    /// Text in the keyboard's own field (AI, search, translate…). Setting it from outside puts
    /// the cursor at the end; typing goes through the cursor-aware helpers below.
    var query = "" {
        didSet { if !editingAtCursor { queryCursor = query.count } }
    }
    /// Cursor position in `query`, in characters.
    var queryCursor = 0
    @ObservationIgnored private var editingAtCursor = false

    var queryBeforeCursor: String { String(query.prefix(min(queryCursor, query.count))) }

    func insertAtCursor(_ text: String) {
        let at = min(queryCursor, query.count)
        editingAtCursor = true
        query.insert(contentsOf: text, at: query.index(query.startIndex, offsetBy: at))
        queryCursor = at + text.count
        editingAtCursor = false
    }

    func deleteBeforeCursor(_ n: Int) {
        let at = min(queryCursor, query.count), count = min(n, at)
        guard count > 0 else { return }
        let end = query.index(query.startIndex, offsetBy: at)
        editingAtCursor = true
        query.removeSubrange(query.index(end, offsetBy: -count)..<end)
        queryCursor = at - count
        editingAtCursor = false
    }

    func moveCursor(by offset: Int) {
        queryCursor = max(0, min(query.count, queryCursor + offset))
    }
    var suggestions: [Suggestion] = []

    // Answer state
    var answer = ""
    var isWorking = false
    var error: String?
    var results: [SearchResult] = []
    var searchTab: SearchTab = .all
    var imageResults: [ImageResult] = []
    var imagesLoading = false
    var imagesError: String?
    var imagesProvider: String?
    var imagesNote: String?
    /// Image shown large after a tap (long-press copies straight away).
    var previewImage: ImageResult?
    var summary = ""
    var isSummarizing = false
    /// Set when the answer came from a quick action on the field's text (so "Replace" makes sense).
    var transformedText: String?

    var fieldHasText = false
    /// The quick-action chips to show, in the user's order (Shared/QuickActions.swift).
    var quickActions: [QuickAction] = QuickAction.enabled
    var showSuggestionStrip = true
    /// Height of the main top-bar row. Shorter when Seamless background is on: iOS's own
    /// panel already adds ~17 pt above the keyboard, so less of our own space is needed.
    var barHeight: CGFloat = 46
    /// Extra space above the row's content, to even out the gap above the icons with the gap
    /// between them and the first row of keys (which starts ~9.5 pt below the bar).
    var barLift: CGFloat = 0
    /// The row for the AI/search field and the tool headers (settings, clipboard, GIFs…).
    /// Their pills and buttons are up to 38 pt tall, more than the toolbar's row, and in apps
    /// where iOS adds no panel above the keyboard (Safari's address bar, plain text boxes)
    /// the top of the row is the top of the keyboard: anything taller was cut off there. So
    /// this row fits its content and keeps it clear of the edge.
    static let headerHeight: CGFloat = 44
    static let headerLift: CGFloat = 6
    /// The AI field has one row under it, and only when there is text to act on: the quick
    /// actions (Fix grammar, Rewrite…). They stay while you type a question, so nothing moves;
    /// word suggestions aren't shown in AI mode.
    var showsQuickActions: Bool { mode == .composing(.ask) && fieldHasText && !quickActions.isEmpty }
    /// Height of the top row in the current mode, and how far down its content starts.
    var rowHeight: CGFloat { mode == .typing ? barHeight : Self.headerHeight }
    var rowLift: CGFloat { mode == .typing ? barLift : Self.headerLift }
    /// Space between the AI/search field and the row under it (quick actions, suggestions,
    /// languages, emoji, GIFs). The field is taller than its row, so without this the chips
    /// sat right against it.
    static let fieldGap: CGFloat = 8
    /// The arrow in the top bar was tapped: show the tools instead of suggestions.
    var toolbarExpanded = false

    // Translate
    var translateSource = ""        // "" = detect
    var translateTarget = ""
    var detectedSource = ""
    var isTranslating = false
    var translateError: String?
    /// An offline language pair that needs downloading; we ask before downloading anything.
    struct DownloadOffer: Equatable { let from: String; let to: String }
    var downloadOffer: DownloadOffer?
    /// Set only after you tap Download: starts Apple's download for that pair.
    var downloadConfig: TranslationSession.Configuration?
    var isDownloading = false
    /// Whether the language list / search is picking the source (true) or target language.
    var languagePickSource = false

    // GIFs
    enum GIFTab: Equatable { case gifs, stickers, recent }
    var gifTab: GIFTab = .gifs
    /// The search shown in the panel ("" = trending).
    var gifQuery = ""
    var gifResults: [GIFItem] = []
    var gifLoading = false
    var gifError: String?
    /// Results that update while you type a GIF search.
    var gifLiveResults: [GIFItem] = []

    // Clipboard
    var clipItems: [ClipItem] = []
    /// Something new was copied since the keyboard last offered it → show the Paste chip.
    var clipboardFresh = false

    // Emoji
    var recentEmoji: [String] = []
    var skinTone = 0
    var hasFullAccess = true
    var aiUnavailableReason: String?
    /// Whether this iPhone can run Apple Intelligence (AI features hide when it can't).
    var aiSupport: AIService.Support = .available
    var theme: KeyboardTheme = .light
    /// Short confirmation toast ("Copied").
    var flashMessage: String?

    func flash(_ text: String) {
        flashMessage = text
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(max(1.6, Double(text.count) / 16)))
            if self.flashMessage == text { self.flashMessage = nil }
        }
    }

    // Callbacks wired by the controller.
    var onSuggestion: (Suggestion) -> Void = { _ in }
    var onOpen: (AssistantKind) -> Void = { _ in }
    var onClose: () -> Void = {}
    var onSubmit: () -> Void = {}
    var onEditQuery: () -> Void = {}
    var onQuickAction: (QuickAction) -> Void = { _ in }
    var onInsert: (String) -> Void = { _ in }
    var onReplace: (String) -> Void = { _ in }
    var onCopy: (String) -> Void = { _ in }
    var onOpenURL: (URL) -> Void = { _ in }
    var onOpenSettings: () -> Void = {}
    var onSettingsChanged: () -> Void = {}
    var onInsertEmoji: (String) -> Void = { _ in }
    var onEmojiBackspace: () -> Void = {}
    var onEmojiSearch: () -> Void = {}
    var onSkinTone: (Int) -> Void = { _ in }
    var onOpenClipboard: () -> Void = {}
    var onOpenTranslate: () -> Void = {}
    var onOpenGIF: () -> Void = {}
    var onGIFTab: (GIFTab) -> Void = { _ in }
    /// Tap: copy and switch back to the keys so you can paste into the chat.
    var onSendGIF: (GIFItem) -> Void = { _ in }
    /// Copy only (from the options sheet).
    var onCopyGIF: (GIFItem) -> Void = { _ in }
    /// GIF whose options are showing after a long press.
    var gifOptions: GIFItem?
    var onGIFSearch: () -> Void = {}
    var onClearGIFSearch: () -> Void = {}
    var onSearchTab: (SearchTab) -> Void = { _ in }
    /// Copy only (from the options sheet).
    var onCopyImage: (ImageResult) -> Void = { _ in }
    /// Tap: copy and switch back to the keys so you can paste into the chat.
    var onSendImage: (ImageResult) -> Void = { _ in }
    var onRetryImages: () -> Void = {}
    var onPickLanguage: (_ source: Bool) -> Void = { _ in }
    var onSelectLanguage: (String) -> Void = { _ in }
    var onSwapLanguages: () -> Void = {}
    var onLanguageSearch: () -> Void = {}
    var onDownloadLanguage: () -> Void = {}
    var onDeclineDownload: () -> Void = {}
    var onDownloadFinished: (Bool) -> Void = { _ in }
    var onPasteFresh: () -> Void = {}
    var onPasteClip: (ClipItem) -> Void = { _ in }
    var onPinClip: (UUID) -> Void = { _ in }
    var onDeleteClip: (UUID) -> Void = { _ in }
    var onClearClips: () -> Void = {}

    var kind: AssistantKind? {
        switch mode {
        case .typing, .settings, .emoji, .clipboard, .languages, .gif: nil
        case .composing(let k), .showing(let k): k
        }
    }

    func resetAnswer() {
        answer = ""
        error = nil
        results = []
        searchTab = .all
        imageResults = []
        imagesLoading = false
        imagesError = nil
        imagesProvider = nil
        imagesNote = nil
        previewImage = nil
        summary = ""
        isWorking = false
        isSummarizing = false
        transformedText = nil
    }
}
