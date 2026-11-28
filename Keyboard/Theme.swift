import SwiftUI
import UIKit

struct KeyboardTheme {
    let background: UIColor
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

    static let light = KeyboardTheme(
        background: UIColor(red: 0.89, green: 0.90, blue: 0.92, alpha: 1),
        key: .white,
        keyPressed: UIColor(red: 0.80, green: 0.82, blue: 0.85, alpha: 1),
        special: UIColor(red: 0.69, green: 0.72, blue: 0.77, alpha: 1),
        specialPressed: UIColor(red: 0.96, green: 0.96, blue: 0.97, alpha: 1),
        text: UIColor(white: 0.08, alpha: 1),
        secondaryText: UIColor(white: 0.45, alpha: 1),
        shadow: UIColor(red: 0.53, green: 0.54, blue: 0.56, alpha: 1),
        accent: UIColor(red: 0.27, green: 0.38, blue: 0.95, alpha: 1),
        trail: UIColor(red: 0.27, green: 0.38, blue: 0.95, alpha: 0.75),
        popup: .white,
        isDark: false)

    static let dark = KeyboardTheme(
        background: UIColor(red: 0.11, green: 0.11, blue: 0.12, alpha: 1),
        key: UIColor(red: 0.27, green: 0.27, blue: 0.29, alpha: 1),
        keyPressed: UIColor(red: 0.40, green: 0.40, blue: 0.43, alpha: 1),
        special: UIColor(red: 0.18, green: 0.18, blue: 0.20, alpha: 1),
        specialPressed: UIColor(red: 0.33, green: 0.33, blue: 0.36, alpha: 1),
        text: .white,
        secondaryText: UIColor(white: 0.65, alpha: 1),
        shadow: UIColor.black,
        accent: UIColor(red: 0.45, green: 0.55, blue: 1.0, alpha: 1),
        trail: UIColor(red: 0.50, green: 0.60, blue: 1.0, alpha: 0.8),
        popup: UIColor(red: 0.36, green: 0.36, blue: 0.39, alpha: 1),
        isDark: true)
}

extension KeyboardTheme {
    var swiftUIAccent: Color { Color(accent) }
    var swiftUIText: Color { Color(text) }
    var swiftUISecondary: Color { Color(secondaryText) }
    var swiftUIKey: Color { Color(key) }
    var swiftUIBackground: Color { Color(background) }
}
