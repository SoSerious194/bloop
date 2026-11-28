import Foundation

/// Next-word suggestions shown after you finish a word.
///
/// Combines a small built-in table of common English word pairs, the Wikipedia word model
/// (unless the Bloop engine is chosen) and pairs learned from what you type (stored on-device
/// in the App Group). Learned pairs win as soon as you've used them.
@MainActor
final class NextWordPredictor {
    static let shared = NextWordPredictor()

    private var learned: [String: [String: Int]] = BloopSettings.learnedBigrams
    private var pendingWrites = 0

    /// "<s>" is the start of a sentence.
    private static let seed: [String: [String]] = [
        "<s>": ["I", "The", "Thanks", "Hi", "Yes", "Can", "What", "How", "It", "We"],
        "i": ["am", "will", "think", "have", "was", "can", "just", "don't", "love", "know"],
        "i'm": ["going", "not", "so", "sure", "on", "in", "at", "just", "good", "here"],
        "i'll": ["be", "send", "let", "check", "call", "see", "get", "try"],
        "i've": ["been", "got", "never", "seen", "had"],
        "i'd": ["like", "love", "be", "say"],
        "you": ["are", "can", "have", "know", "for", "too", "guys", "want", "should", "need"],
        "you're": ["welcome", "right", "the", "so", "not", "going"],
        "we": ["are", "can", "have", "will", "should", "need", "were", "could"],
        "they": ["are", "were", "have", "will", "said", "can"],
        "he": ["is", "was", "said", "has", "will", "can"],
        "she": ["is", "was", "said", "has", "will", "can"],
        "it": ["is", "was", "will", "would", "has", "to", "out", "up"],
        "it's": ["a", "not", "the", "so", "fine", "okay", "been", "going"],
        "that": ["is", "was", "would", "the", "you", "sounds", "makes", "I"],
        "that's": ["a", "great", "the", "so", "fine", "why", "what", "right"],
        "this": ["is", "was", "week", "morning", "weekend", "one", "time", "afternoon"],
        "there": ["is", "are", "was", "were", "will"],
        "what": ["is", "are", "do", "time", "about", "did", "you", "the"],
        "what's": ["up", "the", "your", "going", "that", "new"],
        "how": ["are", "is", "about", "do", "much", "was", "many", "long"],
        "when": ["is", "are", "you", "I", "will", "do", "did", "the"],
        "where": ["are", "is", "do", "did", "you", "the"],
        "why": ["not", "is", "are", "did", "do", "would"],
        "can": ["you", "I", "we", "be", "not", "help"],
        "could": ["you", "be", "I", "we", "not", "have"],
        "would": ["be", "you", "like", "love", "have", "not"],
        "will": ["be", "you", "do", "have", "send", "let"],
        "should": ["be", "I", "we", "have", "work", "not"],
        "do": ["you", "it", "not", "we", "I", "that", "the"],
        "don't": ["know", "have", "worry", "think", "want", "forget", "need"],
        "can't": ["wait", "believe", "make", "find", "do", "get"],
        "is": ["it", "the", "a", "that", "there", "not", "this", "going"],
        "are": ["you", "we", "the", "they", "not", "there", "going"],
        "was": ["a", "the", "it", "great", "just", "so", "not"],
        "have": ["a", "to", "you", "been", "the", "fun", "any", "time"],
        "has": ["been", "a", "to", "the", "anyone"],
        "had": ["a", "to", "been", "the", "fun", "no"],
        "be": ["there", "a", "able", "home", "back", "the", "late", "good"],
        "been": ["a", "busy", "there", "working", "thinking", "so"],
        "going": ["to", "on", "out", "home", "back", "well"],
        "want": ["to", "a", "me", "you", "the", "some"],
        "need": ["to", "a", "help", "you", "the", "some", "it"],
        "like": ["to", "a", "the", "it", "that", "this", "you"],
        "love": ["you", "it", "the", "that", "this", "to"],
        "thank": ["you", "god"],
        "thanks": ["for", "so", "again", "a", "!"],
        "please": ["let", "send", "call", "find", "see", "check"],
        "let": ["me", "us", "you", "know", "it"],
        "let's": ["go", "do", "get", "meet", "see", "talk"],
        "let me": ["know"],
        "me": ["know", "a", "and", "to", "too", "if", "when"],
        "know": ["what", "if", "how", "that", "the", "when", "you"],
        "see": ["you", "the", "if", "what", "it", "how"],
        "get": ["the", "a", "it", "back", "there", "home", "to"],
        "got": ["it", "a", "the", "to", "home", "back"],
        "go": ["to", "home", "out", "back", "ahead", "for"],
        "make": ["sure", "it", "a", "the", "sense"],
        "sounds": ["good", "great", "like", "fun", "perfect"],
        "good": ["morning", "night", "luck", "to", "idea", "job", "time"],
        "great": ["job", "idea", "to", "day", "time", "news"],
        "have a": ["great", "good", "nice"],
        "on": ["the", "my", "it", "your", "a", "our", "time"],
        "in": ["the", "a", "my", "your", "an", "time", "town"],
        "at": ["the", "home", "work", "a", "least", "all"],
        "to": ["the", "be", "do", "get", "go", "see", "make", "have"],
        "for": ["the", "a", "you", "me", "your", "sure", "now"],
        "of": ["the", "a", "my", "your", "it", "course", "them"],
        "with": ["the", "you", "me", "a", "my", "your", "it"],
        "about": ["the", "it", "that", "to", "you", "this"],
        "and": ["I", "the", "then", "you", "we", "it", "a"],
        "but": ["I", "the", "it", "not", "you", "we", "also"],
        "or": ["not", "the", "something", "a", "so"],
        "so": ["much", "I", "we", "it", "good", "excited", "sorry"],
        "my": ["phone", "friend", "mom", "home", "car", "way", "work"],
        "your": ["phone", "help", "time", "place", "message", "email"],
        "our": ["meeting", "team", "next", "place", "call"],
        "the": ["same", "best", "first", "other", "meeting", "way", "time"],
        "a": ["lot", "good", "great", "few", "little", "bit", "new"],
        "no": ["problem", "worries", "one", "way", "I", "it's"],
        "yes": ["I", "please", "it", "we", "that's"],
        "ok": ["I", "sounds", "thanks", "see", "cool"],
        "okay": ["I", "sounds", "thanks", "see", "cool"],
        "see you": ["soon", "later", "tomorrow", "then", "there"],
        "talk": ["to", "soon", "later", "about"],
        "call": ["you", "me", "back", "later", "now"],
        "on my": ["way"],
        "just": ["a", "got", "wanted", "the", "now", "saw"],
        "really": ["good", "nice", "want", "need", "appreciate"],
        "very": ["much", "good", "well", "nice", "happy"],
        "happy": ["birthday", "to", "new", "for", "holidays"],
        "next": ["week", "time", "year", "day", "month"],
        "last": ["night", "week", "time", "year", "day"],
        "this week": ["is", "I"],
        "tomorrow": ["morning", "night", "at", "is", "I"],
        "tonight": ["at", "I", "is", "?"],
        "today": ["is", "I", "at", "was", "?"],
        "sorry": ["for", "I", "about", "to", "I'm"],
        "hope": ["you", "you're", "it", "all", "everything"],
        "looking": ["forward", "for", "at", "good"],
        "forward": ["to"],
        "as": ["well", "soon", "much", "a", "possible"],
        "if": ["you", "I", "it", "we", "the", "there"],
        "all": ["the", "good", "right", "of", "day", "set"],
        "at the": ["moment", "end", "same"],
        "by": ["the", "tomorrow", "the way"],
        "out": ["of", "for", "the", "now", "there"],
        "up": ["to", "for", "with", "the", "now"],
        "time": ["to", "for", "is", "I"],
        "work": ["on", "today", "tomorrow", "out", "?"],
    ]

    /// Suggestions for the word after `context` (text before the cursor).
    func predictions(after context: String, limit: Int = 3,
                     engine: SuggestionSource = BloopSettings.suggestionEngine) -> [String] {
        let words = Self.words(in: context)
        let wiki = engine != .bloop ? NGramModel.shared : nil
        let w = Self.weights
        let seedWeight = wiki == nil ? 1.0 : w.seed
        let atSentenceStart = Self.isSentenceStart(context)
        var scores: [String: Double] = [:]

        func add(_ list: [String], weight: Double) {
            for (i, w) in list.enumerated() { scores[w, default: 0] += weight / Double(i + 1) }
        }

        if atSentenceStart {
            add(Self.seed["<s>"] ?? [], weight: seedWeight)
            if let wiki { add(wiki.next(after: "<s>"), weight: w.wikiWord) }
            if let l = learned["<s>"] { add(ranked(l), weight: 3) }
        } else if let last = words.last {
            let pairKey = words.count >= 2 ? words.suffix(2).joined(separator: " ") : nil
            if let pairKey, let pair = Self.seed[pairKey] {
                add(pair, weight: 1.6 * seedWeight)
            }
            add(Self.seed[last] ?? [], weight: seedWeight)
            if let wiki {
                // Two words of context beat one; the model keeps a two-word line only when it
                // predicts something different from the last word alone.
                // `words` are already lower case except "I", matching the model's keys.
                if let pairKey { add(wiki.next(after: pairKey), weight: w.wikiPair) }
                add(wiki.next(after: last), weight: w.wikiWord)
            }
            if let l = learned[last] { add(ranked(l), weight: 3) }
        }
        // Ties broken alphabetically so the strip doesn't shuffle between identical contexts.
        return scores.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }
            .prefix(limit).map(\.key)
    }

    /// How much each source counts when blending (learned pairs always count 3). Tuned with
    /// Tools/PredictBench --sweep: the built-in chat phrases lead when they have an answer
    /// (36.8% top-3 on everyday messages vs 35.5% for Bloop alone), Wikipedia fills in the rest
    /// (35.0% on held-out Wikipedia text vs 7.9%).
    static var weights = (seed: 1.6, wikiPair: 1.0, wikiWord: 0.5)

    /// Records the word just committed after its previous word.
    func learn(context: String) {
        guard BloopSettings.learnNewWords else { return }
        let words = Self.words(in: context)
        guard let word = words.last, word.count < 30 else { return }
        let normalized = context.replacingOccurrences(of: "’", with: "'")
        let before = normalized.range(of: word, options: [.backwards, .caseInsensitive])
            .map { String(normalized[..<$0.lowerBound]) } ?? ""
        let prev = Self.isSentenceStart(before) ? "<s>" : (words.dropLast().last ?? "<s>")
        // Keep sentence starts capitalised as typed; key everything else in lower case.
        let next = prev == "<s>" ? word : (word == "I" || word.hasPrefix("I'") ? word : word.lowercased())
        learned[prev, default: [:]][next, default: 0] += 1
        pendingWrites += 1
        if pendingWrites >= 8 { flush() }
    }

    func flush() {
        guard pendingWrites > 0 else { return }
        if learned.count > 3000 {   // keep the store small
            learned = learned.filter { $0.value.values.reduce(0, +) > 1 }
        }
        BloopSettings.learnedBigrams = learned
        pendingWrites = 0
    }

    func reset() { learned = [:]; pendingWrites = 0 }

    private func ranked(_ d: [String: Int]) -> [String] {
        d.sorted { $0.value > $1.value }.map(\.key)
    }

    static func words(in s: String) -> [String] {
        let tail = s.suffix(120)
        return tail.split(whereSeparator: { !($0.isLetter || $0 == "'" || $0 == "’") })
            .map { $0.replacingOccurrences(of: "’", with: "'") }
            .map { $0 == "I" || $0.hasPrefix("I'") ? $0 : $0.lowercased() }
    }

    static func isSentenceStart(_ s: String) -> Bool {
        let t = s.trimmingCharacters(in: .whitespaces)
        guard let last = t.last else { return true }
        return ".!?\n".contains(last)
    }
}
