import SwiftUI
import UIKit

/// A keyboard look. Shared so the app can draw theme previews.
struct KeyboardTheme: Identifiable {
    let id: String
    let name: String
    /// One color = solid background; two or more = top-left → bottom-right gradient.
    let backgroundColors: [UIColor]
    let key: UIColor
    let keyPressed: UIColor
    let special: UIColor
    let specialPressed: UIColor
    let text: UIColor
    let secondaryText: UIColor
    let shadow: UIColor
    let accent: UIColor
    let trail: UIColor
    let popup: UIColor
    let isDark: Bool

    var background: UIColor { backgroundColors.first ?? .black }
    /// The theme as it looks with its own background painted (Seamless background off):
    /// the original key colours, tuned for that background.
    var classic: KeyboardTheme {
        switch id {
        case "obsidian":
            return KeyboardTheme(id: "obsidian~bg", name: name, backgroundColors: backgroundColors,
                                 key: UIColor(hex: 0x232327), keyPressed: UIColor(hex: 0x3A3A40),
                                 special: UIColor(hex: 0x17171A), specialPressed: UIColor(hex: 0x2E2E33),
                                 text: UIColor(hex: 0xEDEDF0), secondaryText: secondaryText, shadow: shadow,
                                 accent: accent, trail: trail, popup: UIColor(hex: 0x2A2A2F), isDark: true)
        case "black":
            return KeyboardTheme(id: "black~bg", name: name, backgroundColors: backgroundColors,
                                 key: UIColor(hex: 0x1C1C1E), keyPressed: UIColor(hex: 0x3A3A3C),
                                 special: UIColor(hex: 0x111113), specialPressed: UIColor(hex: 0x2C2C2E),
                                 text: text, secondaryText: secondaryText, shadow: shadow,
                                 accent: accent, trail: trail, popup: popup, isDark: true)
        case "bloop", "ocean", "midnight", "sunset", "forest":
            return KeyboardTheme(id: "\(id)~bg", name: name, backgroundColors: backgroundColors,
                                 key: UIColor(white: 1, alpha: 0.2), keyPressed: UIColor(white: 1, alpha: 0.36),
                                 special: UIColor(white: 1, alpha: 0.1), specialPressed: UIColor(white: 1, alpha: 0.28),
                                 text: text, secondaryText: secondaryText, shadow: shadow,
                                 accent: accent, trail: trail, popup: popup, isDark: true)
        default:
            return KeyboardTheme(id: "\(id)~bg", name: name, backgroundColors: backgroundColors,
                                 key: key, keyPressed: keyPressed, special: special, specialPressed: specialPressed,
                                 text: text, secondaryText: secondaryText, shadow: shadow,
                                 accent: accent, trail: trail, popup: popup, isDark: isDark)
        }
    }

    /// Approximation of iOS's keyboard panel, for previews (the real one is drawn by iOS).
    var panelPreview: UIColor { isDark ? UIColor(hex: 0x2C2C2E) : UIColor(hex: 0xD1D4DA) }
}

// MARK: - Catalog

extension KeyboardTheme {
    /// "Auto" follows the app's light/dark appearance.
    static let systemID = "system"

    static func resolve(_ id: String, systemDark: Bool, accentHex: String = "", seamless: Bool = true) -> KeyboardTheme {
        var base = id == systemID ? (systemDark ? dark : light)
            : all.first { $0.id == id } ?? (systemDark ? dark : light)
        if !seamless { base = base.classic }
        guard let hex = UInt32(accentHex, radix: 16) else { return base }
        return base.withAccent(UIColor(hex: hex), tag: accentHex)
    }

    /// The same theme with a different accent (return key, trail, icons, buttons).
    func withAccent(_ color: UIColor, tag: String) -> KeyboardTheme {
        KeyboardTheme(id: "\(id)+\(tag)", name: name, backgroundColors: backgroundColors,
                      key: key, keyPressed: keyPressed, special: special, specialPressed: specialPressed,
                      text: text, secondaryText: secondaryText, shadow: shadow,
                      accent: color, trail: color.withAlphaComponent(0.8), popup: popup, isDark: isDark)
    }

    /// Accent swatches offered in settings (name, RRGGBB).
    static let accentPalette: [(name: String, hex: String)] = [
        ("Blue", "3D7BFF"), ("Indigo", "5856D6"), ("Purple", "AF52DE"), ("Pink", "FF2D7A"),
        ("Red", "FF3B30"), ("Orange", "FF9500"), ("Yellow", "FFC300"), ("Green", "34C759"),
        ("Mint", "00C7BE"), ("Teal", "30B0C7"),
    ]

    /// Everything the picker shows, in order.
    static var gallery: [KeyboardTheme] { [auto] + all }

    static let all: [KeyboardTheme] = [
        light, dark, obsidian, black,
        bloop, ocean, midnight, sunset, forest, neon,
        lavender, rose, mint, sand,
    ]

    static let light = KeyboardTheme(
        id: "light", name: "Light",
        backgroundColors: [UIColor(hex: 0xE3E5EA)],
        key: .white, keyPressed: UIColor(hex: 0xCCD1D9),
        special: UIColor(hex: 0xB0B8C4), specialPressed: UIColor(hex: 0xF5F5F7),
        text: UIColor(white: 0.08, alpha: 1), secondaryText: UIColor(white: 0.45, alpha: 1),
        shadow: UIColor(hex: 0x878A8F), accent: UIColor(hex: 0x4561F2),
        trail: UIColor(hex: 0x4561F2, alpha: 0.75), popup: .white, isDark: false)

    static let dark = KeyboardTheme(
        id: "dark", name: "Dark",
        backgroundColors: [UIColor(hex: 0x1C1C1F)],
        key: UIColor(hex: 0x45454A), keyPressed: UIColor(hex: 0x66666E),
        special: UIColor(hex: 0x2E2E33), specialPressed: UIColor(hex: 0x55555C),
        text: .white, secondaryText: UIColor(white: 0.65, alpha: 1),
        shadow: .black, accent: UIColor(hex: 0x738CFF),
        trail: UIColor(hex: 0x8099FF, alpha: 0.8), popup: UIColor(hex: 0x5C5C63), isDark: true)

    /// Preview tile for "Auto": light fading into dark.
    static let auto = KeyboardTheme(
        id: systemID, name: "Auto",
        backgroundColors: [light.background, dark.background],
        key: UIColor(white: 1, alpha: 0.55), keyPressed: light.keyPressed,
        special: UIColor(white: 0.5, alpha: 0.4), specialPressed: light.specialPressed,
        text: light.text, secondaryText: light.secondaryText, shadow: .clear,
        accent: light.accent, trail: light.trail, popup: light.popup, isDark: false)

    /// Between Dark and Black: deep charcoal with dim, low-contrast keys.
    /// Deeper, low-contrast keys.
    static let obsidian = KeyboardTheme(
        id: "obsidian", name: "Obsidian",
        backgroundColors: [UIColor(hex: 0x0E0E10)],
        key: UIColor(hex: 0x34343A), keyPressed: UIColor(hex: 0x4A4A51),
        special: UIColor(hex: 0x222226), specialPressed: UIColor(hex: 0x34343A),
        text: UIColor(hex: 0xE6E6EA), secondaryText: UIColor(white: 0.55, alpha: 1),
        shadow: .black, accent: UIColor(hex: 0x6E86FF),
        trail: UIColor(hex: 0x6E86FF, alpha: 0.85), popup: UIColor(hex: 0x3A3A40), isDark: true)

    /// Near-black keys on the panel.
    static let black = KeyboardTheme(
        id: "black", name: "Black",
        backgroundColors: [.black],
        key: UIColor(hex: 0x111113), keyPressed: UIColor(hex: 0x2A2A2D),
        special: UIColor(hex: 0x0A0A0B), specialPressed: UIColor(hex: 0x1E1E21),
        text: .white, secondaryText: UIColor(white: 0.6, alpha: 1),
        shadow: .black, accent: UIColor(hex: 0x4F8BFF),
        trail: UIColor(hex: 0x4F8BFF, alpha: 0.85), popup: UIColor(hex: 0x2C2C2E), isDark: true)

    // Gradients with frosted keys.
    static let bloop = frosted("bloop", "Bloop", [0x6A5AE0, 0xB06AB3], accent: 0xFFD6FF, popup: 0x8A5FCB)
    static let ocean = frosted("ocean", "Ocean", [0x0B3D91, 0x1E88E5], accent: 0x7FD3FF, popup: 0x1565C0)
    static let midnight = frosted("midnight", "Midnight", [0x141E30, 0x243B55], accent: 0x9DB4FF, popup: 0x2B3F5C)
    static let sunset = frosted("sunset", "Sunset", [0xFF7E5F, 0xFEB47B], accent: 0xFFF3B0, popup: 0xFF8A65)
    static let forest = frosted("forest", "Forest", [0x134E5E, 0x71B280], accent: 0xC6FFDD, popup: 0x2E7D6B)

    static let neon = KeyboardTheme(
        id: "neon", name: "Neon",
        backgroundColors: [UIColor(hex: 0x0A0A12), UIColor(hex: 0x1A0B2E)],
        key: UIColor(hex: 0x17172B), keyPressed: UIColor(hex: 0x2A2A4A),
        special: UIColor(hex: 0x10101E), specialPressed: UIColor(hex: 0x24243E),
        text: UIColor(hex: 0xE6E6FF), secondaryText: UIColor(hex: 0x8F8FB8),
        shadow: UIColor(hex: 0x00F0FF, alpha: 0.35), accent: UIColor(hex: 0x00F0FF),
        trail: UIColor(hex: 0xFF2BD6, alpha: 0.9), popup: UIColor(hex: 0x1E1E38), isDark: true)

    // Soft pastels.
    static let lavender = pastel("lavender", "Lavender", bg: 0xE9E4F7, special: 0xCFC6EA, text: 0x2D2350, accent: 0x7B61FF)
    static let rose = pastel("rose", "Rose", bg: 0xFBE4EC, special: 0xF2C2D2, text: 0x4A1F2E, accent: 0xE0457B)
    static let mint = pastel("mint", "Mint", bg: 0xDFF5EC, special: 0xB9E4D3, text: 0x12392C, accent: 0x1FA67A)
    static let sand = pastel("sand", "Sand", bg: 0xF3EBDD, special: 0xE2D5BD, text: 0x3B2F20, accent: 0xC27C2C)

    private static func frosted(_ id: String, _ name: String, _ bg: [UInt32], accent: UInt32, popup: UInt32) -> KeyboardTheme {
        KeyboardTheme(
            id: id, name: name,
            backgroundColors: bg.map { UIColor(hex: $0) },
            // Keys carry the theme's colours (the panel behind them belongs to iOS).
            key: UIColor(hex: bg[0], alpha: 0.62), keyPressed: UIColor(hex: bg[bg.count - 1], alpha: 0.8),
            special: UIColor(hex: bg[bg.count - 1], alpha: 0.42), specialPressed: UIColor(hex: bg[0], alpha: 0.7),
            text: .white, secondaryText: UIColor(white: 1, alpha: 0.72),
            shadow: UIColor(white: 0, alpha: 0.25), accent: UIColor(hex: accent),
            trail: UIColor(hex: accent, alpha: 0.85), popup: UIColor(hex: popup), isDark: true)
    }

    private static func pastel(_ id: String, _ name: String, bg: UInt32, special: UInt32, text: UInt32, accent: UInt32) -> KeyboardTheme {
        KeyboardTheme(
            id: id, name: name,
            backgroundColors: [UIColor(hex: bg)],
            key: UIColor(white: 1, alpha: 0.92), keyPressed: UIColor(hex: special),
            special: UIColor(hex: special), specialPressed: .white,
            text: UIColor(hex: text), secondaryText: UIColor(hex: text, alpha: 0.6),
            shadow: UIColor(hex: text, alpha: 0.35), accent: UIColor(hex: accent),
            trail: UIColor(hex: accent, alpha: 0.75), popup: .white, isDark: false)
    }
}

// MARK: - SwiftUI helpers

extension KeyboardTheme {
    var swiftUIAccent: Color { Color(accent) }
    var swiftUIText: Color { Color(text) }
    var swiftUISecondary: Color { Color(secondaryText) }
    var swiftUIKey: Color { Color(key) }
    var swiftUIBackground: Color { Color(background) }
    var gradient: LinearGradient {
        let colors = backgroundColors.map(Color.init)
        return LinearGradient(colors: colors.count > 1 ? colors : colors + colors,
                              startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

extension UIColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1) {
        self.init(red: CGFloat((hex >> 16) & 0xFF) / 255,
                  green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255,
                  alpha: alpha)
    }
}

// MARK: - Preview tile (Gboard-style)

/// A tiny keyboard drawn in the theme's colors.
struct ThemeTile: View {
    let theme: KeyboardTheme
    let selected: Bool
    var keyBorders = true
    /// Previews iOS's panel behind the keys (Seamless background) or the theme's own background.
    var seamless = true

    private var shown: KeyboardTheme { seamless ? theme : theme.classic }

    var body: some View {
        VStack(spacing: 6) {
            ZStack {
                if seamless {
                    Color(theme.id == KeyboardTheme.systemID ? UIColor(hex: 0xA9ACB2) : theme.panelPreview)
                } else {
                    theme.gradient
                }
                VStack(spacing: 4) {
                    row(10, inset: 0)
                    row(9, inset: 5)
                    HStack(spacing: 3) {
                        key(shown.special).frame(width: 12)
                        row(7, inset: 0)
                        key(shown.special).frame(width: 12)
                    }
                    HStack(spacing: 3) {
                        key(shown.special).frame(width: 18)
                        key(shown.key)
                        key(shown.accent).frame(width: 18)
                    }
                }
                .padding(7)
            }
            .frame(width: 104, height: 74)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(selected ? Color.primary : Color.primary.opacity(0.12), lineWidth: selected ? 3 : 1)
            )
            .overlay(alignment: .topTrailing) {
                if selected {
                    Image(systemName: "checkmark.circle.fill")
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(Color(uiColor: .systemBackground), Color.primary)
                        .font(.system(size: 18))
                        .offset(x: 6, y: -6)
                }
            }
            Text(theme.name)
                .font(.caption.weight(selected ? .semibold : .regular))
                .foregroundStyle(.primary)
        }
        .padding(.top, 6)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(theme.name) theme")
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }

    private func row(_ n: Int, inset: CGFloat) -> some View {
        HStack(spacing: 3) {
            ForEach(0..<n, id: \.self) { _ in key(shown.key) }
        }
        .padding(.horizontal, inset)
    }

    private func key(_ color: UIColor) -> some View {
        RoundedRectangle(cornerRadius: 2)
            .fill(keyBorders ? Color(color) : Color.clear)
            .overlay(keyBorders ? nil : Circle().fill(Color(shown.text).opacity(0.7)).frame(width: 2.5, height: 2.5))
            .frame(height: 11)
    }
}
