import CoreGraphics
import Foundation

/// How strong key haptics feel. `.off` disables all haptics.
enum HapticStrength: String, CaseIterable, Identifiable, Sendable {
    case off, light, medium, strong, max
    var id: String { rawValue }
    var label: String {
        switch self {
        case .off: "Off"
        case .light: "Light"
        case .medium: "Medium"
        case .strong: "Strong"
        case .max: "Max"
        }
    }
}

/// Which model answers AI questions.
enum AIModelChoice: String, CaseIterable, Identifiable, Sendable {
    /// Apple Intelligence on-device model. Free, private, works offline.
    case onDevice
    /// Apple's larger Private Cloud Compute model (iOS 27+). Free with a quota,
    /// but your app needs Apple's managed PCC entitlement. Falls back to on-device.
    case privateCloud
    var id: String { rawValue }

    /// True only in builds signed with the Private Cloud Compute entitlement.
    static var privateCloudSupported: Bool {
        #if BLOOP_PCC
        true
        #else
        false
        #endif
    }

    var label: String {
        switch self {
        case .onDevice: "On-device"
        case .privateCloud: "Private Cloud"
        }
    }
}

/// What each key press feels like (Strength sets how hard). See Shared/HapticFeel.swift.
enum HapticStyle: String, CaseIterable, Identifiable, Sendable {
    /// A short, sharp tick (Bloop's original feel).
    case crisp
    /// A gentle, cushioned tap.
    case soft
    /// A heavier, thocky press.
    case deep
    /// A sharp click with a quick light echo, like a key going down and up.
    case clicky
    /// A soft tap followed by a lighter "bloop".
    case bubbly

    var id: String { rawValue }
    var label: String { rawValue.capitalized }
    var detail: String {
        switch self {
        case .crisp: "A short, sharp tick"
        case .soft: "A gentle, cushioned tap"
        case .deep: "A heavier, thocky press"
        case .clicky: "A click with a quick echo"
        case .bubbly: "A soft tap followed by a light bloop"
        }
    }
}

/// What powers next-word suggestions. Your own typing is learned and used in every mode.
enum SuggestionSource: String, CaseIterable, Identifiable, Sendable {
    /// Bloop's own engine: a built-in table of everyday phrases. The default.
    case bloop
    /// Adds a word model built from Simple English Wikipedia (Resources/ngrams.txt).
    case wikipedia
    /// Apple Intelligence (on-device) reads what you've written and adds its best guess.
    case ai

    var id: String { rawValue }
    var label: String {
        switch self {
        case .bloop: "Bloop"
        case .wikipedia: "Wikipedia"
        case .ai: "Apple Intelligence"
        }
    }
    /// The label in the picker, which marks the recommended choice.
    var menuLabel: String { self == .bloop ? "Bloop (Recommended)" : label }
}

/// The gap between keys. Narrow gaps make wider keys; taps in a gap still go to the nearest key.
enum KeySpacing: String, CaseIterable, Identifiable, Sendable {
    case tight, standard, roomy

    var id: String { rawValue }
    var label: String {
        switch self {
        case .tight: "Tight"
        case .standard: "Default"
        case .roomy: "Roomy"
        }
    }
    /// Horizontal gap in points. Default matches Gboard (about 37 pt keys on a 402 pt iPhone).
    var gap: CGFloat {
        switch self {
        case .tight: 2
        case .standard: 3.5
        case .roomy: 6
        }
    }
}

enum KeyboardHeight: String, CaseIterable, Identifiable, Sendable {
    case short, normal, tall
    var id: String { rawValue }
    var label: String { rawValue.capitalized }
    var scale: CGFloat {
        switch self {
        case .short: 0.88
        case .normal: 1.0
        case .tall: 1.12
        }
    }
}

/// Settings shared between the app and the keyboard through the App Group.
/// Key names are public so the app can bind to them with `@AppStorage`.
enum BloopSettings {
    static let appGroup = "group.com.tactilekb2q.Tactile"
    nonisolated(unsafe) static let defaults: UserDefaults = UserDefaults(suiteName: appGroup) ?? .standard

    enum Key {
        // Text correction
        static let suggestionStrip = "showSuggestionStrip"
        static let nextWord = "nextWordSuggestions"
        static let suggestionEngine = "suggestionEngine"
        static let keySpacing = "keySpacing"
        static let autocorrect = "autocorrect"
        static let autocap = "autoCapitalize"
        static let doubleSpace = "doubleSpacePeriod"
        static let autoSpacePunct = "autoSpaceAfterPunctuation"
        static let learnWords = "learnNewWords"
        static let emojiSuggestions = "emojiSuggestions"
        // Glide typing
        static let swipe = "swipeTyping"
        static let trail = "showGestureTrail"
        static let gestureDelete = "gestureDelete"
        static let gestureCursor = "gestureCursor"
        static let swipeTicks = "swipeHapticTicks"
        // Preferences
        static let numberRow = "numberRow"
        static let emojiKey = "showEmojiKey"
        static let splitKeyboard = "splitKeyboard"
        static let popups = "keyPopups"
        static let longPressSymbols = "longPressSymbols"
        static let height = "keyboardHeight"
        static let theme = "themeID"
        static let keyBorders = "keyBorders"
        static let seamless = "seamlessBackground"
        static let accent = "accentHex"
        static let haptics = "hapticStrength"
        static let hapticStyle = "hapticStyle"
        // AI & search
        static let model = "aiModel"
        static let braveKey = "braveSearchKey"
        static let giphyKey = "giphyKey"
        static let serpApiKey = "serpApiKey"
        static let recentGIFs = "recentGIFs"
        static let translateSource = "translateSource"
        static let translateTarget = "translateTarget"
        static let googleTranslateKey = "googleTranslateKey"
        static let declinedDownloads = "declinedTranslationDownloads"
        // Data
        static let learned = "learnedWords"
        static let typed = "typedWords"
        static let bigrams = "learnedBigrams"
        static let wordUsage = "wordUsage"
        static let recentEmoji = "recentEmoji"
        static let emojiUsage = "emojiUsage"
        static let clipboard = "clipboardHistoryItems"
        static let clipboardHistory = "clipboardHistory"
        static let clipboardSeen = "clipboardSeenChangeCount"
        static let skinTone = "emojiSkinTone"
    }

    private static func bool(_ key: String, _ fallback: Bool) -> Bool {
        defaults.object(forKey: key) as? Bool ?? fallback
    }

    static var showSuggestionStrip: Bool { get { bool(Key.suggestionStrip, true) } set { defaults.set(newValue, forKey: Key.suggestionStrip) } }
    static var nextWordSuggestions: Bool { get { bool(Key.nextWord, true) } set { defaults.set(newValue, forKey: Key.nextWord) } }
    static var autocorrect: Bool { get { bool(Key.autocorrect, true) } set { defaults.set(newValue, forKey: Key.autocorrect) } }
    static var autoCapitalize: Bool { get { bool(Key.autocap, true) } set { defaults.set(newValue, forKey: Key.autocap) } }
    static var doubleSpacePeriod: Bool { get { bool(Key.doubleSpace, true) } set { defaults.set(newValue, forKey: Key.doubleSpace) } }
    static var autoSpaceAfterPunctuation: Bool { get { bool(Key.autoSpacePunct, false) } set { defaults.set(newValue, forKey: Key.autoSpacePunct) } }
    static var emojiSuggestions: Bool { get { bool(Key.emojiSuggestions, true) } set { defaults.set(newValue, forKey: Key.emojiSuggestions) } }
    static var learnNewWords: Bool { get { bool(Key.learnWords, true) } set { defaults.set(newValue, forKey: Key.learnWords) } }

    static var swipeTyping: Bool { get { bool(Key.swipe, true) } set { defaults.set(newValue, forKey: Key.swipe) } }
    static var showGestureTrail: Bool { get { bool(Key.trail, true) } set { defaults.set(newValue, forKey: Key.trail) } }
    static var gestureDelete: Bool { get { bool(Key.gestureDelete, true) } set { defaults.set(newValue, forKey: Key.gestureDelete) } }
    static var gestureCursor: Bool { get { bool(Key.gestureCursor, true) } set { defaults.set(newValue, forKey: Key.gestureCursor) } }
    /// Light haptic "ticks" as your finger glides across keys while swiping.
    static var swipeHapticTicks: Bool { get { bool(Key.swipeTicks, true) } set { defaults.set(newValue, forKey: Key.swipeTicks) } }

    static var numberRow: Bool { get { bool(Key.numberRow, false) } set { defaults.set(newValue, forKey: Key.numberRow) } }
    static var themeID: String {
        get { defaults.string(forKey: Key.theme) ?? "system" }
        set { defaults.set(newValue, forKey: Key.theme) }
    }
    /// Accent colour override as "RRGGBB"; empty = use the theme's own accent.
    static var accentHex: String {
        get { defaults.string(forKey: Key.accent) ?? "" }
        set { defaults.set(newValue, forKey: Key.accent) }
    }
    /// On: the keyboard sits on iOS's own panel (no visible strip). Off: themes paint their
    /// own background colour, and iOS's panel shows as a strip above it.
    static var seamlessBackground: Bool { get { bool(Key.seamless, true) } set { defaults.set(newValue, forKey: Key.seamless) } }
    /// Gboard's "Key borders": off draws flat keys with no background.
    static var keyBorders: Bool { get { bool(Key.keyBorders, true) } set { defaults.set(newValue, forKey: Key.keyBorders) } }
    static var showEmojiKey: Bool { get { bool(Key.emojiKey, true) } set { defaults.set(newValue, forKey: Key.emojiKey) } }
    /// Split letters into two halves on wide keyboards (iPad, iPhone Duo unfolded).
    static var splitKeyboard: Bool { get { bool(Key.splitKeyboard, false) } set { defaults.set(newValue, forKey: Key.splitKeyboard) } }
    static var keyPopups: Bool { get { bool(Key.popups, true) } set { defaults.set(newValue, forKey: Key.popups) } }
    static var longPressSymbols: Bool { get { bool(Key.longPressSymbols, true) } set { defaults.set(newValue, forKey: Key.longPressSymbols) } }
    /// Bloop's own engine unless the user picks another.
    static var suggestionEngine: SuggestionSource {
        get { SuggestionSource(rawValue: defaults.string(forKey: Key.suggestionEngine) ?? "") ?? .bloop }
        set { defaults.set(newValue.rawValue, forKey: Key.suggestionEngine) }
    }
    /// Posted (system-wide) when the app changes a keyboard setting, so an open keyboard can
    /// refresh right away; the app and keyboard run in separate processes.
    static let changedNotification = "com.tactilekb2q.Tactile.settingsChanged"

    static func notifyChanged() {
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                             CFNotificationName(changedNotification as CFString),
                                             nil, nil, true)
    }

    static var keySpacing: KeySpacing {
        get { KeySpacing(rawValue: defaults.string(forKey: Key.keySpacing) ?? "") ?? .standard }
        set { defaults.set(newValue.rawValue, forKey: Key.keySpacing) }
    }
    static var keyboardHeight: KeyboardHeight {
        get { KeyboardHeight(rawValue: defaults.string(forKey: Key.height) ?? "") ?? .normal }
        set { defaults.set(newValue.rawValue, forKey: Key.height) }
    }
    static var hapticStyle: HapticStyle {
        get { HapticStyle(rawValue: defaults.string(forKey: Key.hapticStyle) ?? "") ?? .crisp }
        set { defaults.set(newValue.rawValue, forKey: Key.hapticStyle) }
    }
    static var hapticStrength: HapticStrength {
        get { HapticStrength(rawValue: defaults.string(forKey: Key.haptics) ?? "") ?? .medium }
        set { defaults.set(newValue.rawValue, forKey: Key.haptics) }
    }

    /// Private Cloud is only honoured when the build carries Apple's PCC entitlement
    /// (compile with `-D BLOOP_PCC`). Without it FoundationModels traps, so we never use it.
    static var aiModel: AIModelChoice {
        get {
            guard AIModelChoice.privateCloudSupported else { return .onDevice }
            return AIModelChoice(rawValue: defaults.string(forKey: Key.model) ?? "") ?? .onDevice
        }
        set { defaults.set(newValue.rawValue, forKey: Key.model) }
    }
    /// Optional Brave Search API key (free tier available) for full web results.
    static var braveSearchKey: String {
        get { defaults.string(forKey: Key.braveKey) ?? "" }
        set { defaults.set(newValue.trimmingCharacters(in: .whitespacesAndNewlines), forKey: Key.braveKey) }
    }
    /// Translate from this language ("" = detect automatically).
    static var translateSource: String {
        get { defaults.string(forKey: Key.translateSource) ?? "" }
        set { defaults.set(newValue, forKey: Key.translateSource) }
    }
    /// Translate into this language ("" = not chosen yet).
    static var translateTarget: String {
        get { defaults.string(forKey: Key.translateTarget) ?? "" }
        set { defaults.set(newValue, forKey: Key.translateTarget) }
    }
    /// Language pairs you chose not to download ("en>hi").
    static var declinedTranslationDownloads: [String] {
        get { defaults.stringArray(forKey: Key.declinedDownloads) ?? [] }
        set { defaults.set(newValue, forKey: Key.declinedDownloads) }
    }
    /// Optional Google Cloud Translation API key; empty = Apple's on-device translation.
    static var googleTranslateKey: String {
        get { defaults.string(forKey: Key.googleTranslateKey) ?? "" }
        set { defaults.set(newValue.trimmingCharacters(in: .whitespacesAndNewlines), forKey: Key.googleTranslateKey) }
    }
    /// SerpApi key: Google web and image results (250 free searches a month).
    static var serpApiKey: String {
        get { defaults.string(forKey: Key.serpApiKey) ?? "" }
        set { defaults.set(newValue.trimmingCharacters(in: .whitespacesAndNewlines), forKey: Key.serpApiKey) }
    }
    /// GIPHY API key (free from developers.giphy.com).
    static var giphyKey: String {
        get { defaults.string(forKey: Key.giphyKey) ?? "" }
        set { defaults.set(newValue.trimmingCharacters(in: .whitespacesAndNewlines), forKey: Key.giphyKey) }
    }
    /// GIFs and stickers you sent recently, newest first.
    static var recentGIFs: [GIFItem] {
        get { (try? JSONDecoder().decode([GIFItem].self, from: defaults.data(forKey: Key.recentGIFs) ?? Data())) ?? [] }
        set { defaults.set(try? JSONEncoder().encode(Array(newValue.prefix(30))), forKey: Key.recentGIFs) }
    }
    /// Words the user typed that weren't in the dictionary, with use counts.
    static var learnedWords: [String: Int] {
        get { defaults.dictionary(forKey: Key.learned) as? [String: Int] ?? [:] }
        set { defaults.set(newValue, forKey: Key.learned) }
    }
    /// New words typed once so far, waiting for a second use before they're learned.
    static var typedWords: [String: Int] {
        get { defaults.dictionary(forKey: Key.typed) as? [String: Int] ?? [:] }
        set { defaults.set(newValue, forKey: Key.typed) }
    }
    /// Keep a history of copied text (Gboard-style).
    static var clipboardHistory: Bool { get { bool(Key.clipboardHistory, true) } set { defaults.set(newValue, forKey: Key.clipboardHistory) } }
    /// The system clipboard's change count the keyboard has already offered/pasted.
    static var clipboardSeenChangeCount: Int {
        get { defaults.integer(forKey: Key.clipboardSeen) }
        set { defaults.set(newValue, forKey: Key.clipboardSeen) }
    }
    static var recentEmoji: [String] {
        get { defaults.stringArray(forKey: Key.recentEmoji) ?? [] }
        set { defaults.set(newValue, forKey: Key.recentEmoji) }
    }
    /// How often (and when last) each emoji was used: emoji → [count, unix time].
    static var emojiUsage: [String: (count: Double, last: Double)] {
        get {
            if let raw = defaults.dictionary(forKey: Key.emojiUsage) as? [String: [Double]] {
                return raw.compactMapValues { $0.count == 2 ? (count: $0[0], last: $0[1]) : nil }
            }
            // One-time migration from the old "recently used" list.
            let now = Date().timeIntervalSince1970
            return Dictionary(recentEmoji.enumerated().map { ($0.element, (count: 1.0, last: now - Double($0.offset))) },
                              uniquingKeysWith: { a, _ in a })
        }
        set { defaults.set(newValue.mapValues { [$0.count, $0.last] }, forKey: Key.emojiUsage) }
    }
    /// 0 = default yellow, 1…5 = light → dark.
    static var emojiSkinTone: Int {
        get { defaults.integer(forKey: Key.skinTone) }
        set { defaults.set(newValue, forKey: Key.skinTone) }
    }
    /// How often you've typed each word (lower case), so the ones you use lead the suggestions.
    static var wordUsage: [String: Int] {
        get { defaults.dictionary(forKey: Key.wordUsage) as? [String: Int] ?? [:] }
        set { defaults.set(newValue, forKey: Key.wordUsage) }
    }
    /// "previous word" → ("next word" → count), learned from what you type.
    static var learnedBigrams: [String: [String: Int]] {
        get { defaults.dictionary(forKey: Key.bigrams) as? [String: [String: Int]] ?? [:] }
        set { defaults.set(newValue, forKey: Key.bigrams) }
    }
}
