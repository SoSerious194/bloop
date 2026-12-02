import SwiftUI

/// The groups of keyboard settings. The app shows each on its own page; the keyboard's ⚙︎
/// panel shows them all in one list.
enum SettingsTopic: CaseIterable {
    case appearance, suggestions, textCorrection, glideTyping, keys, clipboard, haptics
}

/// Gboard-style settings, shared by the companion app and the keyboard's ⚙︎ panel.
/// Values live in the App Group so both sides see the same thing.
struct BloopSettingsSections: View {
    typealias K = BloopSettings.Key
    /// Which groups to show (all of them by default).
    var topics: [SettingsTopic] = SettingsTopic.allCases
    var onChange: () -> Void = {}
    /// Plays a sample after the haptic feel or strength changes (the new values are saved first).
    var onHapticChange: () -> Void = {}
    /// The system colour wheel only works in the app, not inside the keyboard.
    var allowsCustomColor = false

    @AppStorage(K.haptics, store: BloopSettings.defaults) private var haptics = HapticStrength.medium.rawValue
    @AppStorage(K.hapticStyle, store: BloopSettings.defaults) private var hapticStyle = HapticStyle.crisp.rawValue
    @AppStorage(K.height, store: BloopSettings.defaults) private var height = KeyboardHeight.normal.rawValue
    @AppStorage(K.keySpacing, store: BloopSettings.defaults) private var keySpacing = KeySpacing.standard.rawValue
    @AppStorage(K.suggestionEngine, store: BloopSettings.defaults) private var suggestionEngine = SuggestionSource.bloop.rawValue

    /// Apple Intelligence is offered only where this device can run it.
    private var engines: [SuggestionSource] {
        SuggestionSource.allCases.filter { $0 != .ai || AIService.support == .available }
    }

    private var engineFooter: String {
        switch SuggestionSource(rawValue: suggestionEngine) ?? .bloop {
        case .bloop: "Bloop: everyday phrases built into Bloop. Lightest and fastest."
        case .wikipedia: "Wikipedia: adds a word model built from Simple English Wikipedia, on this device. Better for longer, formal writing."
        case .ai: "Apple Intelligence: reads your whole sentence and adds its best guess, on this device. Takes a moment, so the instant guesses show first."
        }
    }

    var body: some View {
        ForEach(topics, id: \.self) { topic in
            switch topic {
            case .appearance: appearance
            case .suggestions: suggestions
            case .textCorrection: textCorrection
            case .glideTyping: glideTyping
            case .keys: keys
            case .clipboard: clipboard
            case .haptics: hapticsSection
            }
        }
    }

    private var appearance: some View {
        Section {
            ThemeGallery(onChange: onChange)
                .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 8, trailing: 0))
            AccentPicker(allowsCustom: allowsCustomColor, onChange: onChange)
                .listRowInsets(EdgeInsets(top: 8, leading: 0, bottom: 10, trailing: 0))
            SettingToggle("Seamless background",
                          subtitle: "Sit on iOS's keyboard panel where it matches the theme (a dark theme in a light app keeps its own colour). Off shows each theme's colour behind the keys, with iOS's strip above it",
                          key: K.seamless, default: true, onChange: onChange)
            SettingToggle("Key borders", key: K.keyBorders, default: true, onChange: onChange)
            Picker("Key spacing", selection: $keySpacing) {
                ForEach(KeySpacing.allCases) { Text($0.label).tag($0.rawValue) }
            }
            .onChange(of: keySpacing) { _, _ in onChange() }
            Picker("Keyboard height", selection: $height) {
                ForEach(KeyboardHeight.allCases) { Text($0.label).tag($0.rawValue) }
            }
            .onChange(of: height) { _, _ in onChange() }
        } header: {
            Text("Theme")
        } footer: {
            Text("Tighter spacing makes wider keys.")
        }
    }

    private var suggestions: some View {
        Section {
            SettingToggle("Show suggestion strip", key: K.suggestionStrip, default: true, onChange: onChange)
            SettingToggle("Next-word suggestions", key: K.nextWord, default: true, onChange: onChange)
            // The row shows the short name so it stays on one line; the menu shows the full
            // choices, with "(Recommended)" on Bloop.
            LabeledContent("Engine") {
                Menu {
                    Picker("Engine", selection: $suggestionEngine) {
                        ForEach(engines) { Text($0.menuLabel).tag($0.rawValue) }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text((SuggestionSource(rawValue: suggestionEngine) ?? .bloop).label)
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.footnote.weight(.semibold))
                    }
                    .foregroundStyle(.secondary)
                }
            }
            .onChange(of: suggestionEngine) { _, _ in onChange() }
            SettingToggle("Emoji suggestions", subtitle: "Shows an emoji for words like “laugh” or “pizza”",
                          key: K.emojiSuggestions, default: true, onChange: onChange)
        } header: {
            Text("Suggestions")
        } footer: {
            Text("\(engineFooter) Words you type are learned and suggested in every mode.")
        }
    }

    private var textCorrection: some View {
        Section {
            SettingToggle("Auto-correction", key: K.autocorrect, default: true, onChange: onChange)
            SettingToggle("Auto-capitalization", key: K.autocap, default: true, onChange: onChange)
            SettingToggle("Double-space period", key: K.doubleSpace, default: true, onChange: onChange)
            SettingToggle("Auto-space after punctuation", key: K.autoSpacePunct, default: false, onChange: onChange)
            SettingToggle("Learn new words", key: K.learnWords, default: true, onChange: onChange)
        } header: {
            Text("Text correction")
        }
    }

    private var glideTyping: some View {
        Section {
            SettingToggle("Enable glide typing", key: K.swipe, default: true, onChange: onChange)
            SettingToggle("Show gesture trail", key: K.trail, default: true, onChange: onChange)
            SettingToggle("Gesture delete", subtitle: "Slide left from the delete key to remove words",
                          key: K.gestureDelete, default: true, onChange: onChange)
            SettingToggle("Gesture cursor control", subtitle: "Slide on the space bar to move the cursor",
                          key: K.gestureCursor, default: true, onChange: onChange)
            SettingToggle("Haptic ticks while gliding", key: K.swipeTicks, default: true, onChange: onChange)
        } header: {
            Text("Glide typing")
        }
    }

    private var keys: some View {
        Section {
            SettingToggle("Number row", key: K.numberRow, default: false, onChange: onChange)
            SettingToggle("Show emoji key", key: K.emojiKey, default: true, onChange: onChange)
            SettingToggle("Long-press for symbols", key: K.longPressSymbols, default: true, onChange: onChange)
            SettingToggle("Popup on keypress", key: K.popups, default: true, onChange: onChange)
        } header: {
            Text("Keys")
        }
    }

    private var clipboard: some View {
        Section {
            SettingToggle("Clipboard history", subtitle: "Unpinned clips are removed after 1 hour",
                          key: K.clipboardHistory, default: true, onChange: onChange)
            Button("Clear clipboard history", role: .destructive) {
                ClipboardStore.shared.clearAll()
                onChange()
            }
        } header: {
            Text("Clipboard")
        } footer: {
            Text("Bloop only reads what you've copied when you tap \(Image(systemName: "doc.on.clipboard")) or Paste, and keeps it on this iPhone.")
        }
    }

    private var hapticsSection: some View {
        Group {
            Section {
                ForEach(HapticStyle.allCases) { style in
                    Button {
                        // Tapping the current feel plays it again.
                        if hapticStyle == style.rawValue { onHapticChange() } else { hapticStyle = style.rawValue }
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(style.label)
                                Text(style.detail)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            // Always laid out (just hidden when not chosen) so picking a feel
                            // never re-wraps its text.
                            Image(systemName: "checkmark")
                                .fontWeight(.semibold)
                                .opacity(hapticStyle == style.rawValue ? 1 : 0)
                                .accessibilityHidden(true)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(hapticStyle == style.rawValue ? .isSelected : [])
                }
            } header: {
                Text("Feel")
            } footer: {
                Text("Tap a feel to try it.")
            }
            .onChange(of: hapticStyle) { _, _ in
                onChange()
                onHapticChange()
            }

            Section {
                Picker("Haptic strength", selection: $haptics) {
                    ForEach(HapticStrength.allCases) { Text($0.label).tag($0.rawValue) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                // The segmented control is the row: no card behind it, no extra insets.
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
                .onChange(of: haptics) { _, _ in
                    onChange()
                    onHapticChange()
                }
            } header: {
                Text("Strength")
            } footer: {
                Text("Key sounds are always off.")
            }
        }
    }
}

/// Horizontal strip of Gboard-style theme previews.
private struct ThemeGallery: View {
    let onChange: () -> Void
    @AppStorage(TactileKeys.theme, store: BloopSettings.defaults) private var themeID = KeyboardTheme.systemID
    @AppStorage(TactileKeys.keyBorders, store: BloopSettings.defaults) private var keyBorders = true
    @AppStorage(TactileKeys.seamless, store: BloopSettings.defaults) private var seamless = true

    /// Starts on the chosen theme. `scrollPosition(id:)` only moves this strip; the old
    /// `ScrollViewReader.scrollTo` also scrolled the whole settings page back up to this row
    /// whenever the row reappeared, which made the page jitter and snap back.
    @State private var scrolledID: String? =
        BloopSettings.defaults.string(forKey: TactileKeys.theme) ?? KeyboardTheme.systemID

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 12) {
                ForEach(KeyboardTheme.gallery) { theme in
                    ThemeTile(theme: theme, selected: theme.id == themeID, keyBorders: keyBorders, seamless: seamless)
                        .id(theme.id)
                        .onTapGesture {
                            guard themeID != theme.id else { return }
                            themeID = theme.id
                            UISelectionFeedbackGenerator().selectionChanged()
                            onChange()
                        }
                }
            }
            .scrollTargetLayout()
            .padding(.horizontal, 16)
            .padding(.vertical, 4)
        }
        .scrollPosition(id: $scrolledID, anchor: .center)
    }
}

private typealias TactileKeys = BloopSettings.Key

/// Accent colour swatches. The first swatch means "use the theme's own accent".
private struct AccentPicker: View {
    let allowsCustom: Bool
    let onChange: () -> Void
    @AppStorage(TactileKeys.accent, store: BloopSettings.defaults) private var accentHex = ""
    @AppStorage(TactileKeys.theme, store: BloopSettings.defaults) private var themeID = KeyboardTheme.systemID
    @Environment(\.colorScheme) private var scheme

    private var themeAccent: Color {
        Color(KeyboardTheme.resolve(themeID, systemDark: scheme == .dark).accent)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Accent colour").padding(.horizontal, 20)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    swatch(themeAccent, selected: accentHex.isEmpty, label: "Theme default") { select("") }
                        .overlay(Image(systemName: "paintpalette.fill").font(.system(size: 12)).foregroundStyle(.white))
                    ForEach(KeyboardTheme.accentPalette, id: \.hex) { item in
                        swatch(Color(UIColor(hex: UInt32(item.hex, radix: 16) ?? 0)),
                               selected: accentHex == item.hex, label: item.name) { select(item.hex) }
                    }
                    if allowsCustom {
                        ColorPicker("Custom", selection: customBinding, supportsOpacity: false)
                            .labelsHidden()
                            .frame(width: 34, height: 34)
                            .accessibilityLabel("Custom accent colour")
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 3)
            }
        }
    }

    private var isCustom: Bool {
        !accentHex.isEmpty && !KeyboardTheme.accentPalette.contains { $0.hex == accentHex }
    }

    private var customBinding: Binding<Color> {
        Binding(
            get: { isCustom ? Color(UIColor(hex: UInt32(accentHex, radix: 16) ?? 0)) : themeAccent },
            set: { select(Self.hex(of: $0)) }
        )
    }

    private func swatch(_ color: Color, selected: Bool, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Circle()
                .fill(color)
                .frame(width: 30, height: 30)
                .padding(3)
                .overlay(Circle().strokeBorder(selected ? Color.primary : .clear, lineWidth: 2))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityAddTraits(selected ? [.isSelected] : [])
    }

    private func select(_ hex: String) {
        guard hex != accentHex else { return }
        accentHex = hex
        UISelectionFeedbackGenerator().selectionChanged()
        onChange()
    }

    static func hex(of color: Color) -> String {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(color).getRed(&r, green: &g, blue: &b, alpha: &a)
        func c(_ v: CGFloat) -> Int { Int((min(max(v, 0), 1) * 255).rounded()) }
        return String(format: "%02X%02X%02X", c(r), c(g), c(b))
    }
}

private struct SettingToggle: View {
    let title: String
    let subtitle: String?
    let onChange: () -> Void
    @AppStorage private var value: Bool

    init(_ title: String, subtitle: String? = nil, key: String, default fallback: Bool, onChange: @escaping () -> Void) {
        self.title = title
        self.subtitle = subtitle
        self.onChange = onChange
        _value = AppStorage(wrappedValue: fallback, key, store: BloopSettings.defaults)
    }

    var body: some View {
        Toggle(isOn: $value) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                if let subtitle {
                    Text(subtitle).font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .onChange(of: value) { _, _ in onChange() }
    }
}

