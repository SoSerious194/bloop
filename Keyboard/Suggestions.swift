import UIKit

struct Suggestion: Identifiable, Hashable {
    var id: String { text + (isLiteral ? "\u{1}" : "") }
    let text: String
    /// The middle, bold slot (what space will commit).
    var isPrimary = false
    /// The user's own typed word, shown in quotes when autocorrect would change it.
    var isLiteral = false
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

    func isKnown(_ word: String) -> Bool {
        if Lexicon.shared.score(of: word) != nil { return true }
        let ns = word as NSString
        let r = checker.rangeOfMisspelledWord(in: word, range: NSRange(location: 0, length: ns.length),
                                              startingAt: 0, wrap: false, language: language)
        return r.location == NSNotFound
    }

    /// What space/punctuation should turn `word` into, or nil to leave it alone.
    func autocorrection(for word: String) -> String? {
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
        return matchCase(best.0, like: word, isContraction: false)
    }

    /// Up to three suggestions for the word being typed, primary in the middle.
    func suggestions(for word: String) -> [Suggestion] {
        guard !word.isEmpty else { return [] }
        let correction = autocorrection(for: word)
        let ns = word as NSString
        let range = NSRange(location: 0, length: ns.length)
        var completions = checker.completions(forPartialWordRange: range, in: word, language: language) ?? []
        if completions.isEmpty || !isKnown(word) {
            completions += checker.guesses(forWordRange: range, in: word, language: language) ?? []
        }
        var seen = Set<String>([word.lowercased()])
        var pool: [String] = []
        if let correction { seen.insert(correction.lowercased()) }
        for c in completions where seen.insert(c.lowercased()).inserted {
            pool.append(matchCase(c, like: word, isContraction: false))
            if pool.count == 3 { break }
        }

        if let correction {
            return [Suggestion(text: word, isLiteral: true),
                    Suggestion(text: correction, isPrimary: true)]
                + pool.prefix(1).map { Suggestion(text: $0) }
        }
        let typed = Suggestion(text: word, isPrimary: true, isLiteral: false)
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
