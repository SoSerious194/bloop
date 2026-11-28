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
    private var style: HapticStyle = .crisp
    private var keyFeel = HapticFeel.key(.crisp, strength: .medium)
    private var modifierFeel = HapticFeel.modifier(.crisp, strength: .medium)
    private var swipeTicksEnabled = true
    private weak var view: UIView?

    private var keyGen: UIImpactFeedbackGenerator?
    private var modifierGen: UIImpactFeedbackGenerator?
    private var keyEchoGen: UIImpactFeedbackGenerator?
    private var modifierEchoGen: UIImpactFeedbackGenerator?
    private var tickGen: UIImpactFeedbackGenerator?
    private var selectionGen: UISelectionFeedbackGenerator?
    private var notifyGen: UINotificationFeedbackGenerator?

    private var lastTick: CFTimeInterval = 0

    /// Re-reads settings and rebuilds the generators for `view`.
    func configure(for view: UIView) {
        self.view = view
        strength = BloopSettings.hapticStrength
        swipeTicksEnabled = BloopSettings.swipeHapticTicks
        style = BloopSettings.hapticStyle
        keyFeel = HapticFeel.key(style, strength: strength)
        modifierFeel = HapticFeel.modifier(style, strength: strength)
        keyGen = UIImpactFeedbackGenerator(style: keyFeel.style, view: view)
        modifierGen = UIImpactFeedbackGenerator(style: modifierFeel.style, view: view)
        keyEchoGen = keyFeel.echo.map { UIImpactFeedbackGenerator(style: $0.style, view: view) }
        modifierEchoGen = modifierFeel.echo.map { UIImpactFeedbackGenerator(style: $0.style, view: view) }
        tickGen = UIImpactFeedbackGenerator(style: .soft, view: view)
        selectionGen = UISelectionFeedbackGenerator(view: view)
        notifyGen = UINotificationFeedbackGenerator(view: view)
        prepare()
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
        // Picked up live, so changes on the app's Haptics page apply while you type there.
        if let view, BloopSettings.hapticStrength != strength || BloopSettings.hapticStyle != style {
            configure(for: view)
        }
        guard strength != .off else { return }
        keyGen?.prepare()
        modifierGen?.prepare()
        keyEchoGen?.prepare()
        modifierEchoGen?.prepare()
    }

    private func at(_ p: CGPoint?) -> CGPoint { p ?? view.map { CGPoint(x: $0.bounds.midX, y: $0.bounds.midY) } ?? .zero }

    /// Letter / number / symbol key pressed.
    func key(at p: CGPoint? = nil) {
        guard strength != .off else { return }
        play(keyFeel, intensities.0, keyGen, keyEchoGen, at: at(p))
    }

    /// Shift, backspace, space, return, page switch.
    func modifier(at p: CGPoint? = nil) {
        guard strength != .off else { return }
        play(modifierFeel, intensities.1, modifierGen, modifierEchoGen, at: at(p))
    }

    /// The main tap now, then the style's echo (if any) a few milliseconds later.
    private func play(_ feel: HapticFeel, _ intensity: CGFloat, _ gen: UIImpactFeedbackGenerator?,
                      _ echoGen: UIImpactFeedbackGenerator?, at point: CGPoint) {
        let main = min(1, intensity * feel.scale)
        gen?.impactOccurred(intensity: main, at: point)
        gen?.prepare()
        if let echo = feel.echo, let echoGen {
            DispatchQueue.main.asyncAfter(deadline: .now() + echo.delay) {
                echoGen.impactOccurred(intensity: main * echo.scale, at: point)
                echoGen.prepare()
            }
        }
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
