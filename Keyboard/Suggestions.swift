import UIKit

struct Suggestion: Identifiable, Hashable {
    var id: String { text + (isLiteral ? "\u{1}" : "") + (isEmoji ? "\u{2}" : "") }
    let text: String
    /// The middle, bold slot (what space will commit).
    var isPrimary = false
    /// The user's own typed word, shown in quotes when autocorrect would change it.
    var isLiteral = false
    /// An emoji for the word (tapping adds it after the word).
    var isEmoji = false
}

/// Keeps the spell checker from holding up the next tap.
///
/// UIKit's spell checker only runs on the main thread and takes up to 20 ms per keystroke on
/// an iPhone (far longer the first time). Instead of running inside every key press,
/// suggestions are worked out just after it; a key pressed before then cancels the work.
@MainActor
final class SuggestionWorker {
    private let engine = SuggestionEngine()
    private var pending: DispatchWorkItem?
    /// How long typing has to pause before the suggestion bar catches up. Short enough to
    /// feel instant, long enough that a burst of keys works out suggestions once, not per key.
    static let delay: TimeInterval = 0.04

    /// Loads the spell checker's data before the first keystroke needs it.
    func warmUp() {
        DispatchQueue.main.async { _ = self.engine.suggestions(for: "th") }
    }

    /// Works out suggestions for `word` after a short pause; `done` isn't called if another
    /// request or `cancel()` comes first.
    func suggestions(for word: String, done: @escaping ([Suggestion]) -> Void) {
        pending?.cancel()
        let item = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.pending = nil
            done(self.engine.suggestions(for: word))
        }
        pending = item
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.delay, execute: item)
    }

    /// Drops pending work: something else owns the suggestion bar now.
    func cancel() {
        pending?.cancel()
        pending = nil
    }

    /// What space should turn `word` into (usually remembered from the suggestion bar).
    func autocorrection(for word: String) -> String? { engine.autocorrection(for: word) }
}

/// Word completions and autocorrect, using iOS's spell checker plus our frequency lexicon.
@MainActor
final class SuggestionEngine {
    private let checker = UITextChecker()
    private let language = "en_US"
    /// Contractions people type without the apostrophe.
    private let contractions: [String: String] = [
        "im": "I'm", "ive": "I've", "ill": "I'll", "id": "I'd", "i": "I",
        "dont": "don't", "cant": "can't", "wont": "won't", "didnt": "didn't", "doesnt": "doesn't",
        "isnt": "isn't", "wasnt": "wasn't", "arent": "aren't", "werent": "weren't", "couldnt": "couldn't",
        "shouldnt": "shouldn't", "wouldnt": "wouldn't", "thats": "that's", "whats": "what's",
        "theres": "there's", "lets": "let's", "youre": "you're", "theyre": "they're", "hes": "he's",
        "shes": "she's", "itll": "it'll", "youll": "you'll", "weve": "we've", "youve": "you've",
        "havent": "haven't", "hasnt": "hasn't", "hadnt": "hadn't", "theyve": "they've", "wouldve": "would've",
        "couldve": "could've", "shouldve": "should've", "yall": "y'all", "aint": "ain't",
    ]
    /// Words that "ill", "id", "lets", "hes", "shes", "wont", "well", "were" collide with; only correct when unambiguous.
    private let ambiguous: Set<String> = ["ill", "id", "lets", "hes", "shes", "wont", "its"]

    /// Spell-checker answers for recent words: each keystroke asks about the same word several
    /// times, and space asks again.
    private var knownMemo: [String: Bool] = [:]
    private var correctionMemo: [String: String?] = [:]

    func isKnown(_ word: String) -> Bool {
        if Lexicon.shared.score(of: word) != nil { return true }
        if let k = knownMemo[word] { return k }
        let known = checkerKnows(word)
        if knownMemo.count > 300 { knownMemo.removeAll() }
        knownMemo[word] = known
        return known
    }

    private func checkerKnows(_ word: String) -> Bool {
        let ns = word as NSString
        let r = checker.rangeOfMisspelledWord(in: word, range: NSRange(location: 0, length: ns.length),
                                              startingAt: 0, wrap: false, language: language)
        return r.location == NSNotFound
    }

    /// Common words that start with `word`, most frequent first (the word itself excluded).
    private func completions(for word: String, limit: Int = 3) -> [String] {
        let ns = word as NSString
        let raw = checker.completions(forPartialWordRange: NSRange(location: 0, length: ns.length),
                                      in: word, language: language) ?? []
        let lower = word.lowercased()
        var seen = Set<String>()
        // The spell checker's order is already frequency-based; keep only real, common-ish words.
        return raw.filter { c in
            let k = c.lowercased()
            guard k != lower, !c.contains(" "), seen.insert(k).inserted else { return false }
            return (Lexicon.shared.score(of: c) ?? -9) > -2
        }
        .prefix(limit)
        .map { matchCase($0, like: word, isContraction: false) }
    }

    /// True when `word` is most likely the start of a longer common word ("hel" → hello/help).
    private func looksUnfinished(_ word: String) -> Bool {
        guard !isKnown(word), let best = completions(for: word, limit: 1).first else { return false }
        return (Lexicon.shared.score(of: best) ?? -9) >= 4
    }

    /// What space/punctuation should turn `word` into, or nil to leave it alone.
    func autocorrection(for word: String) -> String? {
        // A remembered fix no longer applies once the word is learned (backspace undid it).
        if let hit = correctionMemo[word], hit == nil || Lexicon.shared.score(of: word) == nil { return hit }
        let fix = workOutCorrection(for: word)
        if correctionMemo.count > 300 { correctionMemo.removeAll() }
        correctionMemo[word] = .some(fix)
        return fix
    }

    private func workOutCorrection(for word: String) -> String? {
        guard !word.isEmpty, word.count <= 30 else { return nil }
        let lower = word.lowercased()
        if let c = contractions[lower], !ambiguous.contains(lower) {
            return matchCase(c, like: word, isContraction: true)
        }
        guard word.count >= 2, !isKnown(word), word.allSatisfy({ $0.isLetter || $0 == "'" }) else { return nil }
        let ns = word as NSString
        let guesses = checker.guesses(forWordRange: NSRange(location: 0, length: ns.length), in: word, language: language) ?? []
        // Prefer the most common of the spell checker's top guesses.
        let ranked = guesses.prefix(4).compactMap { g -> (String, Float)? in
            guard !g.contains(" "), let s = Lexicon.shared.score(of: g) else { return nil }
            return (g, s)
        }.sorted { $0.1 > $1.1 }
        guard let best = ranked.first, best.1 > -1 else { return nil }
        // A half-typed common word isn't a typo: don't turn "hel" into "gel".
        if looksUnfinished(word), !best.0.lowercased().hasPrefix(lower) { return nil }
        return matchCase(best.0, like: word, isContraction: false)
    }

    /// Up to three suggestions for the word being typed, primary in the middle.
    func suggestions(for word: String) -> [Suggestion] {
        guard !word.isEmpty else { return [] }
        let known = isKnown(word)
        let done = completions(for: word)

        // Still typing a word: finish it (Gboard-style) — best completion in the middle.
        if !known, looksUnfinished(word) {
            return [Suggestion(text: word, isLiteral: true), Suggestion(text: done[0], isPrimary: true)]
                + done.dropFirst().prefix(1).map { Suggestion(text: $0) }
        }

        if let correction = autocorrection(for: word) {
            let extra = done.first { $0.lowercased() != correction.lowercased() }
            return [Suggestion(text: word, isLiteral: true), Suggestion(text: correction, isPrimary: true)]
                + (extra.map { [Suggestion(text: $0)] } ?? [])
        }

        var pool = done
        if pool.count < 2 {
            let ns = word as NSString
            let guesses = checker.guesses(forWordRange: NSRange(location: 0, length: ns.length), in: word, language: language) ?? []
            for g in guesses where !g.contains(" ") && g.lowercased() != word.lowercased()
                && !pool.contains(where: { $0.lowercased() == g.lowercased() }) {
                pool.append(matchCase(g, like: word, isContraction: false))
                if pool.count == 2 { break }
            }
        }
        let typed = Suggestion(text: word, isPrimary: true, isLiteral: !known)
        let rest = pool.prefix(2).map { Suggestion(text: $0) }
        switch rest.count {
        case 0: return [typed]
        case 1: return [typed, rest[0]]
        default: return [rest[0], typed, rest[1]]
        }
    }

    private func matchCase(_ s: String, like typed: String, isContraction: Bool) -> String {
        if isContraction && s.hasPrefix("I") { return s }
        if typed.count > 1, typed == typed.uppercased(), typed.contains(where: \.isLetter) { return s.uppercased() }
        if let f = typed.first, f.isUppercase { return s.prefix(1).uppercased() + s.dropFirst() }
        return s
    }
}
