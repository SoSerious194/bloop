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
    var label: String {
        switch self {
        case .onDevice: "On-device"
        case .privateCloud: "Private Cloud"
        }
    }
}

/// Settings shared between the app and the keyboard through the App Group.
enum TactileSettings {
    static let appGroup = "group.com.tactilekb2q.Tactile"
    nonisolated(unsafe) static let defaults: UserDefaults = UserDefaults(suiteName: appGroup) ?? .standard

    private enum Key {
        static let haptics = "hapticStrength"
        static let swipe = "swipeTyping"
        static let autocorrect = "autocorrect"
        static let autocap = "autoCapitalize"
        static let doubleSpace = "doubleSpacePeriod"
        static let popups = "keyPopups"
        static let swipeTicks = "swipeHapticTicks"
        static let model = "aiModel"
        static let braveKey = "braveSearchKey"
        static let learned = "learnedWords"
    }

    static var hapticStrength: HapticStrength {
        get { HapticStrength(rawValue: defaults.string(forKey: Key.haptics) ?? "") ?? .medium }
        set { defaults.set(newValue.rawValue, forKey: Key.haptics) }
    }
    static var swipeTyping: Bool {
        get { defaults.object(forKey: Key.swipe) as? Bool ?? true }
        set { defaults.set(newValue, forKey: Key.swipe) }
    }
    /// Light haptic "ticks" as your finger glides across keys while swiping.
    static var swipeHapticTicks: Bool {
        get { defaults.object(forKey: Key.swipeTicks) as? Bool ?? true }
        set { defaults.set(newValue, forKey: Key.swipeTicks) }
    }
    static var autocorrect: Bool {
        get { defaults.object(forKey: Key.autocorrect) as? Bool ?? true }
        set { defaults.set(newValue, forKey: Key.autocorrect) }
    }
    static var autoCapitalize: Bool {
        get { defaults.object(forKey: Key.autocap) as? Bool ?? true }
        set { defaults.set(newValue, forKey: Key.autocap) }
    }
    static var doubleSpacePeriod: Bool {
        get { defaults.object(forKey: Key.doubleSpace) as? Bool ?? true }
        set { defaults.set(newValue, forKey: Key.doubleSpace) }
    }
    static var keyPopups: Bool {
        get { defaults.object(forKey: Key.popups) as? Bool ?? true }
        set { defaults.set(newValue, forKey: Key.popups) }
    }
    static var aiModel: AIModelChoice {
        get { AIModelChoice(rawValue: defaults.string(forKey: Key.model) ?? "") ?? .onDevice }
        set { defaults.set(newValue.rawValue, forKey: Key.model) }
    }
    /// Optional Brave Search API key (free tier available) for full web results.
    static var braveSearchKey: String {
        get { defaults.string(forKey: Key.braveKey) ?? "" }
        set { defaults.set(newValue.trimmingCharacters(in: .whitespacesAndNewlines), forKey: Key.braveKey) }
    }
    /// Words the user typed that weren't in the dictionary, with use counts.
    static var learnedWords: [String: Int] {
        get { defaults.dictionary(forKey: Key.learned) as? [String: Int] ?? [:] }
        set { defaults.set(newValue, forKey: Key.learned) }
    }
}
