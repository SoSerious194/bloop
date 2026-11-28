import CoreGraphics
import Foundation

/// Debug builds only: saves glide swipes together with the word you ended up keeping, so the
/// decoder can be tuned on real swipes without typing test words on purpose.
///
/// A swipe counts once you carry on typing after it (the word stayed) or pick another word
/// from the suggestion strip (that word is the answer, and the most useful kind of sample).
/// A swipe you delete is dropped: there's no telling what it should have been.
///
/// Stored on this device only, in the App Group (`swipes.txt`, capped at 1 MB), in the
/// same `kw=… keys=… path=…` format as the touch log, so `Tools/SwipeBench --samples` can
/// replay it. Read it with the app's `-dumpSwipeSamples` launch argument.
@MainActor
final class SwipeSamples {
    static let shared = SwipeSamples()

    private var pending: (word: String, corrected: Bool, geometry: String)?

    #if DEBUG
    private static let url: URL? = FileManager.default
        .containerURL(forSecurityApplicationGroupIdentifier: BloopSettings.appGroup)?
        .appendingPathComponent("swipes.txt")
    #endif

    /// A swipe was just typed as `word`. Saves the previous one, which was kept.
    func swiped(_ word: String, path: [CGPoint], keyCenters: [CGPoint], keyWidth: CGFloat) {
        #if DEBUG
        commit()
        func pts(_ p: [CGPoint]) -> String { p.map { "\(Int($0.x.rounded())),\(Int($0.y.rounded()))" }.joined(separator: " ") }
        pending = (word, false, "kw=\(Int(keyWidth.rounded())) keys=\(pts(keyCenters)) path=\(pts(path))")
        #endif
    }

    /// The swiped word was swapped for a suggestion.
    func corrected(to word: String) {
        guard pending != nil else { return }
        pending?.word = word
        pending?.corrected = true
    }

    /// The swiped word was deleted.
    func discard() { pending = nil }

    /// Typing carried on after the swipe, so the word stayed.
    func commit() {
        #if DEBUG
        guard let p = pending, let url = Self.url else { return }
        pending = nil
        let line = "SAMPLE word=\(p.word.lowercased()) corrected=\(p.corrected ? 1 : 0) \(p.geometry)\n"
        DispatchQueue.global(qos: .utility).async {
            guard let data = line.data(using: .utf8) else { return }
            if let h = try? FileHandle(forWritingTo: url) {
                h.seekToEndOfFile()
                h.write(data)
                try? h.close()
                if let size = try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int,
                   size > 1_000_000 {
                    // Keep the newer half.
                    if let text = try? String(contentsOf: url, encoding: .utf8) {
                        let lines = text.split(separator: "\n")
                        try? (lines.suffix(lines.count / 2).joined(separator: "\n") + "\n")
                            .write(to: url, atomically: true, encoding: .utf8)
                    }
                }
            } else {
                try? data.write(to: url)
            }
        }
        #endif
    }
}
