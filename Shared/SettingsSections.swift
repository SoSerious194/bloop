import SwiftUI

/// Gboard-style settings, shared by the companion app and the keyboard's ⚙︎ panel.
/// Values live in the App Group so both sides see the same thing.
struct BloopSettingsSections: View {
    typealias K = BloopSettings.Key
    var onChange: () -> Void = {}
    var onHapticChange: (HapticStrength) -> Void = { _ in }

    @AppStorage(K.haptics, store: BloopSettings.defaults) private var haptics = HapticStrength.medium.rawValue
    @AppStorage(K.height, store: BloopSettings.defaults) private var height = KeyboardHeight.normal.rawValue

    var body: some View {
        Section {
            ThemeGallery(onChange: onChange)
                .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 8, trailing: 0))
            SettingToggle("Key borders", key: K.keyBorders, default: true, onChange: onChange)
        } header: {
            Text("Theme")
        }

        Section {
            SettingToggle("Show suggestion strip", key: K.suggestionStrip, default: true, onChange: onChange)
            SettingToggle("Next-word suggestions", key: K.nextWord, default: true, onChange: onChange)
            SettingToggle("Auto-correction", key: K.autocorrect, default: true, onChange: onChange)
            SettingToggle("Auto-capitalization", key: K.autocap, default: true, onChange: onChange)
            SettingToggle("Double-space period", key: K.doubleSpace, default: true, onChange: onChange)
            SettingToggle("Auto-space after punctuation", key: K.autoSpacePunct, default: false, onChange: onChange)
            SettingToggle("Learn new words", key: K.learnWords, default: true, onChange: onChange)
        } header: {
            Text("Text correction")
        }

        Section {
            SettingToggle("Enable glide typing", key: K.swipe, default: true, onChange: onChange)
            SettingToggle("Show gesture trail", key: K.trail, default: true, onChange: onChange)
            SettingToggle("Gesture delete", subtitle: "Slide left from ⌫ to delete words",
                          key: K.gestureDelete, default: true, onChange: onChange)
            SettingToggle("Gesture cursor control", subtitle: "Slide on the space bar to move the cursor",
                          key: K.gestureCursor, default: true, onChange: onChange)
            SettingToggle("Haptic ticks while gliding", key: K.swipeTicks, default: true, onChange: onChange)
        } header: {
            Text("Glide typing")
        }

        Section {
            SettingToggle("Number row", key: K.numberRow, default: false, onChange: onChange)
            SettingToggle("Show emoji key", key: K.emojiKey, default: true, onChange: onChange)
            SettingToggle("Long-press for symbols", key: K.longPressSymbols, default: true, onChange: onChange)
            SettingToggle("Popup on keypress", key: K.popups, default: true, onChange: onChange)
            Picker("Keyboard height", selection: $height) {
                ForEach(KeyboardHeight.allCases) { Text($0.label).tag($0.rawValue) }
            }
            .onChange(of: height) { _, _ in onChange() }
        } header: {
            Text("Preferences")
        }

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
            Text("Bloop only reads what you've copied when you tap 📋 or Paste, and keeps it on this iPhone.")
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
            .onChange(of: haptics) { _, new in
                onChange()
                onHapticChange(HapticStrength(rawValue: new) ?? .medium)
            }
        } header: {
            Text("Haptic feedback")
        } footer: {
            Text("Key sounds are always off.")
        }
    }
}

/// Horizontal strip of Gboard-style theme previews.
private struct ThemeGallery: View {
    let onChange: () -> Void
    @AppStorage(TactileKeys.theme, store: BloopSettings.defaults) private var themeID = KeyboardTheme.systemID
    @AppStorage(TactileKeys.keyBorders, store: BloopSettings.defaults) private var keyBorders = true

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(KeyboardTheme.gallery) { theme in
                        ThemeTile(theme: theme, selected: theme.id == themeID, keyBorders: keyBorders)
                            .id(theme.id)
                            .onTapGesture {
                                guard themeID != theme.id else { return }
                                themeID = theme.id
                                UISelectionFeedbackGenerator().selectionChanged()
                                onChange()
                            }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 4)
            }
            .onAppear { proxy.scrollTo(themeID, anchor: .center) }
        }
    }
}

private typealias TactileKeys = BloopSettings.Key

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
