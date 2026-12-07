import UIKit

struct Suggestion: Identifiable, Hashable {
    var id: String { text + (isLiteral ? "\u{1}" : "") + (isEmoji ? "\u{2}" : "") }
    let text: String
    /// The bold one: the word space will leave you with.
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

    /// Works out suggestions for `word` (typed after `context`) after a short pause; `done`
    /// isn't called if another request or `cancel()` comes first.
    func suggestions(for word: String, after context: String, done: @escaping ([Suggestion]) -> Void) {
        pending?.cancel()
        let item = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.pending = nil
            done(self.engine.suggestions(for: word, after: context))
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

    /// True when the dictionary or the spell checker has `word`.
    func isKnown(_ word: String) -> Bool { engine.isKnown(word) }
}

/// Word completions and autocorrect, using iOS's spell checker plus our frequency lexicon.
@MainActor
final class SuggestionEngine {
    private let checker = UITextChecker()
    private let language = "en_US"
    /// Contractions people type without the apostrophe.
    private let contractions: [String: String] = [
        "i": "I", "im": "I'm", "ive": "I've", "ill": "I'll", "id": "I'd",
        "youre": "you're", "youve": "you've", "youll": "you'll", "youd": "you'd",
        "hes": "he's", "hell": "he'll", "hed": "he'd", "shes": "she's", "shell": "she'll", "shed": "she'd",
        "its": "it's", "itll": "it'll", "itd": "it'd",
        "were": "we're", "weve": "we've", "well": "we'll", "wed": "we'd",
        "theyre": "they're", "theyve": "they've", "theyll": "they'll", "theyd": "they'd",
        "thats": "that's", "thatll": "that'll", "thatd": "that'd", "theres": "there's", "therell": "there'll",
        "heres": "here's", "whats": "what's", "whatll": "what'll", "wheres": "where's", "hows": "how's",
        "whos": "who's", "wholl": "who'll", "whod": "who'd", "whove": "who've",
        "dont": "don't", "cant": "can't", "wont": "won't", "didnt": "didn't", "doesnt": "doesn't",
        "isnt": "isn't", "wasnt": "wasn't", "arent": "aren't", "werent": "weren't", "aint": "ain't",
        "couldnt": "couldn't", "shouldnt": "shouldn't", "wouldnt": "wouldn't", "mustnt": "mustn't",
        "neednt": "needn't", "mightnt": "mightn't", "shant": "shan't",
        "havent": "haven't", "hasnt": "hasn't", "hadnt": "hadn't",
        "wouldve": "would've", "couldve": "could've", "shouldve": "should've", "mustve": "must've",
        "mightve": "might've", "lets": "let's", "yall": "y'all", "oclock": "o'clock", "maam": "ma'am",
        "cmon": "c'mon",
    ]
    /// Spellings that are words in their own right ("well", "its"): the contraction is offered
    /// in the bar, but space leaves the word alone.
    private let ambiguous: Set<String> = ["ill", "id", "its", "lets", "well", "were", "wed", "hell", "shell", "shed"]

    /// The contraction `word` spells without its apostrophe ("wont" → "won't", "well" → "we'll").
    private func contraction(for word: String) -> String? {
        contractions[word.lowercased()].map { matchCase($0, like: word, isContraction: true) }
    }

    /// A contraction that `word` can only be: "wont", or one stopped a letter short ("wouldn").
    private func sureContraction(for word: String) -> String? {
        let lower = word.lowercased()
        if !ambiguous.contains(lower), let c = contraction(for: word) { return c }
        if let c = contractions[lower + "t"], c.hasSuffix("n't"), !isKnown(word) {
            return matchCase(c, like: word, isContraction: true)
        }
        return nil
    }

    /// Spell-checker answers for recent words: each keystroke asks about the same word several
    /// times, and space asks again.
    private var knownMemo: [String: Bool] = [:]
    private var correctionMemo: [String: String?] = [:]
    private var properMemo: [String: String?] = [:]
    private var guessMemo: [String: [String]] = [:]
    private var completionMemo: [String: [Completion]] = [:]
    private var learnedVersion = 0

    /// A newly learned word changes completions and corrections: it belongs in the bar
    /// straight away, and words near it are no longer "fixed" the old way.
    private func dropStaleAnswers() {
        let version = Lexicon.shared.learnedVersion
        guard version != learnedVersion else { return }
        learnedVersion = version
        completionMemo.removeAll()
        correctionMemo.removeAll()
    }

    private struct Completion {
        let text: String
        /// Lexicon-style score (higher = more common).
        let score: Float
    }
    /// Score for a name the spell checker completes to that our lexicon doesn't list
    /// ("January", "Paris"): it only offers fairly common ones, so count it as a common word.
    private static let nameScore: Float = 4

    func isKnown(_ word: String) -> Bool {
        Lexicon.shared.score(of: word) != nil || checkerKnows(word)
    }

    /// The spell checker's own verdict, exactly as typed: it accepts "Ferrari" but not "ferrari".
    private func checkerKnows(_ word: String) -> Bool {
        if let k = knownMemo[word] { return k }
        let ns = word as NSString
        let r = checker.rangeOfMisspelledWord(in: word, range: NSRange(location: 0, length: ns.length),
                                              startingAt: 0, wrap: false, language: language)
        if knownMemo.count > 300 { knownMemo.removeAll() }
        knownMemo[word] = r.location == NSNotFound
        return r.location == NSNotFound
    }

    private func guesses(for word: String) -> [String] {
        if let hit = guessMemo[word] { return hit }
        let ns = word as NSString
        let found = checker.guesses(forWordRange: NSRange(location: 0, length: ns.length), in: word, language: language) ?? []
        if guessMemo.count > 300 { guessMemo.removeAll() }
        guessMemo[word] = found
        return found
    }

    /// Another likely word for a slot the completions left empty, so the bar keeps three
    /// suggestions: the spell checker's next guess that is a common word or a name.
    private func filler(for word: String, besides used: [String]) -> [Suggestion] {
        let taken = Set(used.map { $0.lowercased() })
        let guess = guesses(for: word).first { g in
            guard g.allSatisfy({ $0.isLetter || $0 == "'" }), !taken.contains(g.lowercased()) else { return false }
            return Lexicon.shared.score(of: g).map { $0 > -2 } ?? (g != g.lowercased())
        }
        return guess.map { [Suggestion(text: matchCase($0, like: word, isContraction: false))] } ?? []
    }

    private func checkerCompletions(for word: String) -> [String] {
        let ns = word as NSString
        return checker.completions(forPartialWordRange: NSRange(location: 0, length: ns.length),
                                   in: word, language: language) ?? []
    }

    /// The capitalised spelling of a name typed in lower case ("ferrari" → "Ferrari",
    /// "iphone" → "iPhone"), or nil when `word` is fine as typed.
    private func properForm(of word: String) -> String? {
        guard word.count >= 2, word.count <= 30, word == word.lowercased(),
              word.allSatisfy({ $0.isLetter || $0 == "'" }) else { return nil }
        // An ordinary lower-case word, or a spelling the person chose to keep: leave it.
        if Lexicon.shared.canonical(word) == word || Lexicon.shared.hasLearned(word) { return nil }
        if let hit = properMemo[word] { return hit }
        // The spell checker rejects the lower-case spelling and offers the same letters capitalised.
        let proper = checkerKnows(word) ? nil : guesses(for: word).first { $0 != word && $0.lowercased() == word }
        if properMemo.count > 300 { properMemo.removeAll() }
        properMemo[word] = .some(proper)
        return proper
    }

    /// `properForm`, unless a short word is more likely the start of a common one
    /// ("jan" → January, not the name Jan).
    private func nameCorrection(for word: String) -> String? {
        guard let proper = properForm(of: word) else { return nil }
        return word.count <= 3 && looksUnfinished(word) ? nil : proper
    }

    /// How many dictionary completions are kept for the person's own habits to reorder.
    private static let poolSize = 8

    /// Common words and names that start with `word`, most frequent first (the word itself
    /// excluded), in the case they should be inserted in. The same for everyone: see
    /// `completions(for:after:)` for the order the bar shows.
    private func rankedCompletions(for word: String) -> [Completion] {
        dropStaleAnswers()
        if let hit = completionMemo[word] { return hit }
        let lower = word.lowercased()
        let typedLower = word.first?.isLowercase == true
        let plain = checkerCompletions(for: word)
        // The spell checker only completes to names ("lon" → London) from a capitalised
        // prefix; that list has the ordinary words too, in the same frequency order.
        let capitalised = typedLower ? checkerCompletions(for: word.prefix(1).uppercased() + word.dropFirst()) : []
        var plainForm: [String: String] = [:]
        for c in plain where plainForm[c.lowercased()] == nil { plainForm[c.lowercased()] = c }

        var seen = Set<String>()
        var out: [Completion] = []
        // The person's own words (Gboard-style): names and slang no dictionary has.
        var own: [Completion] = []
        if word.count >= 2 {
            for w in Lexicon.shared.learnedWords(startingWith: word) where seen.insert(w.lowercased()).inserted {
                own.append(Completion(text: matchCase(w, like: word, isContraction: false),
                                      score: Lexicon.shared.score(of: w) ?? Self.nameScore))
            }
        }
        // The spell checker's order is already frequency-based; keep only real, common-ish words.
        for c in capitalised + plain {
            let k = c.lowercased()
            guard k != lower, !c.contains(" "), seen.insert(k).inserted else { continue }
            let score = Lexicon.shared.score(of: k)
            // A name: only ever offered with a capital, and not a word in lower case.
            let isName = c != k && plainForm[k] != k && Lexicon.shared.canonical(k) != k && !checkerKnows(k)
            if isName {
                guard score ?? Self.nameScore > -2 else { continue }
                out.append(Completion(text: matchCase(c, like: word, isContraction: false), score: score ?? Self.nameScore))
            } else {
                guard let score, score > -2 else { continue }
                let text = plainForm[k] ?? (typedLower ? k : c)
                out.append(Completion(text: matchCase(text, like: word, isContraction: false), score: score))
            }
            if out.count == Self.poolSize { break }
        }
        // They come first once three letters narrow it down; after two letters the most
        // common word still leads ("hu" → hurry, then your Huzefa).
        out.insert(contentsOf: own, at: word.count >= 3 ? 0 : min(1, out.count))
        if completionMemo.count > 300 { completionMemo.removeAll() }
        completionMemo[word] = out
        return out
    }

    /// The completions the bar offers, best first: the dictionary's, reordered (and joined)
    /// by what fits the text before the word and by the words this person actually uses.
    /// "suggest" leads with "suggestion" for most people, with "suggestions" after "a few"
    /// or for someone who mostly types the plural.
    private func completions(for word: String, after context: String?, limit: Int = 3) -> [String] {
        let pool = rankedCompletions(for: word)
        guard let context else { return pool.prefix(limit).map(\.text) }
        var found: [String: (text: String, score: Double, order: Int)] = [:]
        for (i, c) in pool.enumerated() { found[c.text.lowercased()] = (c.text, 1 / Double(i + 1), i) }
        let lower = word.lowercased()
        for (k, boost) in NextWordPredictor.shared.completionBoosts(prefix: lower, after: context) {
            if let hit = found[k] {
                found[k] = (hit.text, hit.score + boost, hit.order)
                continue
            }
            // Only real words: what was typed before includes typos that were left in.
            guard let canonical = Lexicon.shared.canonical(k) else { continue }
            // "we'll" and "well" share a dictionary entry: keep the spelling that was meant.
            let text = canonical.lowercased() == k ? canonical : k
            found[k] = (matchCase(text, like: word, isContraction: text.contains("'")), boost, pool.count)
        }
        return found.values
            .sorted { a, b in
                if a.score != b.score { return a.score > b.score }
                return a.order != b.order ? a.order < b.order : a.text < b.text
            }
            .prefix(limit).map(\.text)
    }

    /// True when `word` is most likely the start of a longer common word ("hel" → hello/help).
    private func looksUnfinished(_ word: String) -> Bool {
        guard !isKnown(word), let best = rankedCompletions(for: word).first else { return false }
        return best.score >= 4
    }

    /// What space/punctuation should turn `word` into, or nil to leave it alone.
    func autocorrection(for word: String) -> String? {
        dropStaleAnswers()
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
        if let c = sureContraction(for: word) { return c }
        if let name = nameCorrection(for: word) { return name }
        guard word.count >= 2, !isKnown(word), word.allSatisfy({ $0.isLetter || $0 == "'" }) else { return nil }
        // Prefer the most common of the spell checker's top guesses.
        let ranked = guesses(for: word).prefix(4).compactMap { g -> (String, Float)? in
            guard !g.contains(" "), let s = Lexicon.shared.score(of: g) else { return nil }
            return (g, s)
        }.sorted { $0.1 > $1.1 }
        guard let best = ranked.first, best.1 > -1 else { return nil }
        // A half-typed common word isn't a typo: don't turn "hel" into "gel".
        if looksUnfinished(word), !best.0.lowercased().hasPrefix(lower) { return nil }
        return matchCase(best.0, like: word, isContraction: false)
    }

    /// Up to three suggestions for the word being typed (after `context`, when known), laid
    /// out like Gboard: the word as typed on the left, the best guess in the middle, the
    /// runner-up on the right.
    func suggestions(for word: String, after context: String? = nil) -> [Suggestion] {
        guard !word.isEmpty else { return [] }
        let known = isKnown(word)
        let done = completions(for: word, after: context)

        // Still typing a word: finish it (Gboard-style) — best completion in the middle.
        // A finished name comes first: "paris" is Paris, not the start of "parish".
        if !known, sureContraction(for: word) == nil, nameCorrection(for: word) == nil, looksUnfinished(word),
           !done.isEmpty {
            return [Suggestion(text: word, isLiteral: true), Suggestion(text: done[0], isPrimary: true)]
                + (done.count > 1 ? [Suggestion(text: done[1])] : filler(for: word, besides: [word, done[0]]))
        }

        if let correction = autocorrection(for: word) {
            let extra = done.first { $0.lowercased() != correction.lowercased() }
            return [Suggestion(text: word, isLiteral: true), Suggestion(text: correction, isPrimary: true)]
                + (extra.map { [Suggestion(text: $0)] } ?? filler(for: word, besides: [word, correction]))
        }

        var pool = done
        // A word that is also a contraction without its apostrophe: offer that first
        // ("well" → we'll, "its" → it's).
        if let c = contraction(for: word), c != word {
            pool.removeAll { $0.lowercased() == c.lowercased() }
            pool.insert(c, at: 0)
        }
        if pool.count < 2 {
            // Includes the word itself in another case ("john" → John).
            for g in guesses(for: word) where !g.contains(" ") && g != word
                && !pool.contains(where: { $0.lowercased() == g.lowercased() }) {
                pool.append(matchCase(g, like: word, isContraction: false))
                if pool.count == 2 { break }
            }
        }
        // A finished word stays where the unfinished one was, on the left: the bar doesn't
        // reshuffle on the last letter. It's bold because space keeps it.
        return [Suggestion(text: word, isPrimary: true, isLiteral: !known)] + pool.prefix(2).map { Suggestion(text: $0) }
    }

    private func matchCase(_ s: String, like typed: String, isContraction: Bool) -> String {
        if isContraction && s.hasPrefix("I") { return s }
        if typed.count > 1, typed == typed.uppercased(), typed.contains(where: \.isLetter) { return s.uppercased() }
        if let f = typed.first, f.isUppercase { return s.prefix(1).uppercased() + s.dropFirst() }
        return s
    }
}
