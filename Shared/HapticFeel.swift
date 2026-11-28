import UIKit

/// How a haptic style feels, shared by the keyboard and the app's preview so they match:
/// a main tap, optionally followed by a short, lighter echo.
struct HapticFeel {
    struct Echo {
        let style: UIImpactFeedbackGenerator.FeedbackStyle
        /// Seconds after the main tap.
        let delay: TimeInterval
        /// Fraction of the main tap's intensity.
        let scale: CGFloat
    }

    let style: UIImpactFeedbackGenerator.FeedbackStyle
    /// Multiplies the strength setting's intensity (capped at 1).
    let scale: CGFloat
    let echo: Echo?

    /// Letter keys. Crisp keeps Bloop's original strength-dependent tick.
    static func key(_ style: HapticStyle, strength: HapticStrength) -> HapticFeel {
        switch style {
        case .crisp:
            let s: UIImpactFeedbackGenerator.FeedbackStyle = switch strength {
            case .off, .light: .light
            case .medium, .strong: .rigid
            case .max: .heavy
            }
            return HapticFeel(style: s, scale: 1, echo: nil)
        case .soft: return HapticFeel(style: .soft, scale: 1.15, echo: nil)
        case .deep: return HapticFeel(style: .heavy, scale: 0.9, echo: nil)
        case .clicky: return HapticFeel(style: .rigid, scale: 1, echo: Echo(style: .light, delay: 0.028, scale: 0.55))
        case .bubbly: return HapticFeel(style: .soft, scale: 1, echo: Echo(style: .rigid, delay: 0.055, scale: 0.4))
        }
    }

    /// Shift, delete, space, return: a little heavier than letters in every style.
    static func modifier(_ style: HapticStyle, strength: HapticStrength) -> HapticFeel {
        switch style {
        case .crisp:
            return HapticFeel(style: strength == .max ? .heavy : (strength == .light ? .light : .medium), scale: 1, echo: nil)
        case .soft: return HapticFeel(style: .soft, scale: 1.2, echo: nil)
        case .deep: return HapticFeel(style: .heavy, scale: 1, echo: nil)
        case .clicky: return HapticFeel(style: .medium, scale: 1, echo: Echo(style: .light, delay: 0.028, scale: 0.55))
        case .bubbly: return HapticFeel(style: .soft, scale: 1.1, echo: Echo(style: .rigid, delay: 0.055, scale: 0.4))
        }
    }
}
