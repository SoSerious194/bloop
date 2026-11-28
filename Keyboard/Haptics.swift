import UIKit

/// All keyboard haptics live here. Tuned for short, crisp "ticks" rather than buzzes.
///
/// Notes:
/// • iOS only delivers haptics from a keyboard extension when Full Access is on.
/// • The keyboard never plays click sounds — we don't adopt `UIInputViewAudioFeedback`
///   and never call `UIDevice.playInputClick()`.
@MainActor
final class Haptics {
    static let shared = Haptics()

    private var strength: HapticStrength = .medium
    private var swipeTicksEnabled = true
    private weak var view: UIView?

    private var keyGen: UIImpactFeedbackGenerator?
    private var modifierGen: UIImpactFeedbackGenerator?
    private var tickGen: UIImpactFeedbackGenerator?
    private var selectionGen: UISelectionFeedbackGenerator?
    private var notifyGen: UINotificationFeedbackGenerator?

    private var lastTick: CFTimeInterval = 0

    /// Re-reads settings and rebuilds the generators for `view`.
    func configure(for view: UIView) {
        self.view = view
        strength = TactileSettings.hapticStrength
        swipeTicksEnabled = TactileSettings.swipeHapticTicks
        let (keyStyle, modStyle) = styles
        keyGen = UIImpactFeedbackGenerator(style: keyStyle, view: view)
        modifierGen = UIImpactFeedbackGenerator(style: modStyle, view: view)
        tickGen = UIImpactFeedbackGenerator(style: .soft, view: view)
        selectionGen = UISelectionFeedbackGenerator(view: view)
        notifyGen = UINotificationFeedbackGenerator(view: view)
        prepare()
    }

    private var styles: (UIImpactFeedbackGenerator.FeedbackStyle, UIImpactFeedbackGenerator.FeedbackStyle) {
        switch strength {
        case .off, .light: (.light, .light)
        case .medium, .strong: (.rigid, .medium)
        case .max: (.heavy, .heavy)
        }
    }

    /// (key, modifier, swipe-tick) intensities 0…1.
    private var intensities: (CGFloat, CGFloat, CGFloat) {
        switch strength {
        case .off: (0, 0, 0)
        case .light: (0.55, 0.7, 0.3)
        case .medium: (0.75, 0.8, 0.45)
        case .strong: (1.0, 1.0, 0.65)
        case .max: (1.0, 1.0, 0.85)
        }
    }

    /// Wakes the Taptic Engine so the next tap has no latency. Call on touch-down.
    func prepare() {
        guard strength != .off else { return }
        keyGen?.prepare()
        modifierGen?.prepare()
    }

    private func at(_ p: CGPoint?) -> CGPoint { p ?? view.map { CGPoint(x: $0.bounds.midX, y: $0.bounds.midY) } ?? .zero }

    /// Letter / number / symbol key pressed.
    func key(at p: CGPoint? = nil) {
        guard strength != .off else { return }
        keyGen?.impactOccurred(intensity: intensities.0, at: at(p))
        keyGen?.prepare()
    }

    /// Shift, backspace, space, return, page switch.
    func modifier(at p: CGPoint? = nil) {
        guard strength != .off else { return }
        modifierGen?.impactOccurred(intensity: intensities.1, at: at(p))
        modifierGen?.prepare()
    }

    /// Finger glided onto a new key during a swipe. Rate-limited so it feels like texture, not buzz.
    func swipeTick(at p: CGPoint? = nil) {
        guard strength != .off, swipeTicksEnabled else { return }
        let now = CACurrentMediaTime()
        guard now - lastTick > 0.035 else { return }
        lastTick = now
        tickGen?.impactOccurred(intensity: intensities.2, at: at(p))
    }

    /// Cursor moved one character (space-bar drag) or a repeat delete.
    func selectionTick(at p: CGPoint? = nil) {
        guard strength != .off else { return }
        selectionGen?.selectionChanged(at: at(p))
    }

    /// Long-press popup appeared.
    func longPress(at p: CGPoint? = nil) {
        guard strength != .off else { return }
        modifierGen?.impactOccurred(intensity: 1.0, at: at(p))
    }

    func success() {
        guard strength != .off else { return }
        notifyGen?.notificationOccurred(.success, at: at(nil))
    }

    func failure() {
        guard strength != .off else { return }
        notifyGen?.notificationOccurred(.error, at: at(nil))
    }
}
