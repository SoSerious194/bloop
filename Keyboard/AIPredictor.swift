import Foundation
import FoundationModels

/// The model's answer: the next few words someone is likely to type.
@Generable
struct NextWordGuess {
    @Guide(description: "The three most likely next words, most likely first. Each is one single word with no punctuation.",
           .count(3))
    var words: [String]
}

/// Next-word suggestions from Apple Intelligence (the "Apple Intelligence" suggestion engine).
///
/// The model reads what you've written so far, so it follows the topic and tone of the whole
/// sentence, unlike the word tables. It takes a moment, so the keyboard shows the instant
/// suggestions first and swaps these in when they arrive, if nothing was typed meanwhile.
@MainActor
final class AIPredictor {
    static let shared = AIPredictor()

    static let instructions = """
    You predict the next word a person will type on a phone keyboard. Given the text they \
    have typed so far, give the three words most likely to come next, most likely first. \
    Each must be a single real word that fits right after the text. Use lower case unless \
    the word is a name or "I". Do not repeat the last word.
    """

    private var task: Task<Void, Never>?
    private var cache: [String: [String]] = [:]
    private var warmed = false

    var isAvailable: Bool { AIService.support == .available }

    /// Loads the model ahead of time so the first guess is quick.
    func prewarm() {
        guard isAvailable, !warmed else { return }
        warmed = true
        LanguageModelSession(instructions: Self.instructions).prewarm()
    }

    /// Asks for next words after `context`; `completion` runs on the main actor, and only for
    /// the latest request (earlier ones are cancelled).
    func predict(after context: String, completion: @escaping @MainActor ([String]) -> Void) {
        task?.cancel()
        let text = String(context.suffix(300)).trimmingCharacters(in: .whitespacesAndNewlines)
        guard isAvailable, !text.isEmpty else { return }
        if let hit = cache[text] {
            completion(hit)
            return
        }
        task = Task { [weak self] in
            // A short pause so fast typing doesn't queue a request per word.
            try? await Task.sleep(for: .milliseconds(120))
            guard !Task.isCancelled else { return }
            do {
                let session = LanguageModelSession(instructions: Self.instructions)
                let response = try await session.respond(
                    to: "Text so far: \(text)",
                    generating: NextWordGuess.self,
                    options: GenerationOptions(temperature: 0.2, maximumResponseTokens: 40))
                guard !Task.isCancelled else { return }
                let words = Self.clean(response.content.words, after: text)
                guard !words.isEmpty, let self else { return }
                if self.cache.count > 200 { self.cache.removeAll() }
                self.cache[text] = words
                completion(words)
            } catch {
                // Busy, cancelled or unavailable: keep the instant suggestions.
            }
        }
    }

    /// What the strip shows in the Apple Intelligence engine: the model's top guess, then the
    /// word tables' two best. Tools/PredictBench measured this blend at 38.7% top-3 on everyday
    /// messages, against 36.8% for the tables alone and 20.6% for the model alone.
    static func blend(ai: [String], table: [String]) -> [String] {
        var out: [String] = []
        func add(_ w: String) {
            if !out.contains(where: { $0.lowercased() == w.lowercased() }) { out.append(w) }
        }
        if let first = ai.first { add(first) }
        for w in table where out.count < 3 { add(w) }
        for w in ai.dropFirst() where out.count < 3 { add(w) }
        return out
    }

    func cancel() {
        task?.cancel()
        task = nil
    }

    /// Single words only, no duplicates, not just the last word again.
    private static func clean(_ words: [String], after text: String) -> [String] {
        let last = NextWordPredictor.words(in: text).last?.lowercased()
        var seen = Set<String>()
        return words.compactMap { raw -> String? in
            let w = raw.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
            guard !w.isEmpty, !w.contains(" "), w.count < 25,
                  w.lowercased() != last, seen.insert(w.lowercased()).inserted else { return nil }
            return w
        }
        .prefix(3)
        .map { $0 }
    }
}
