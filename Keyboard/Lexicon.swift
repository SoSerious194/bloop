import Foundation

/// Frequency-ranked English vocabulary used for swipe decoding and autocorrect.
/// `score` is roughly log2 of word frequency (higher = more common).
final class Lexicon: @unchecked Sendable {
    struct Entry {
        let word: String
        /// Letter indices a=0…z=25, apostrophes removed, consecutive duplicates collapsed.
        let path: [UInt8]
        var score: Float
    }

    static let shared = Lexicon()

    private let lock = NSLock()
    private var entries: [Entry] = []
    private var index: [String: Int] = [:]          // letters-only lowercase key → entry
    private var buckets: [Int: [Int32]] = [:]        // first*26+last → entries
    private(set) var isLoaded = false
    /// Exact spellings the person typed and kept ("ferrari" stays lower case if they chose that).
    private var learned: Set<String> = []
    private var learnedChanges = 0
    /// Goes up whenever a word is learned, so cached suggestions can be dropped.
    var learnedVersion: Int { lock.lock(); defer { lock.unlock() }; return learnedChanges }

    /// Loads the bundled lexicon once (safe to call repeatedly / from any thread).
    func loadIfNeeded(bundle: Bundle = .main) {
        lock.lock(); defer { lock.unlock() }
        guard !isLoaded else { return }
        if let url = bundle.url(forResource: "lexicon", withExtension: "txt"),
           let text = try? String(contentsOf: url, encoding: .utf8) {
            load(text: text)
        }
        for (word, count) in BloopSettings.learnedWords {
            insert(word: word, score: Self.learnedScore(count))
            learned.insert(word)
        }
        isLoaded = true
    }

    func load(text: String) {
        entries.reserveCapacity(72_000)
        for line in text.split(separator: "\n") {
            guard let tab = line.firstIndex(of: "\t"),
                  let s = Float(line[line.index(after: tab)...]) else { continue }
            insert(word: String(line[..<tab]), score: s)
        }
    }

    static func learnedScore(_ count: Int) -> Float { 4 + 2 * log2(Float(max(count, 1)) + 1) }

    /// Letters-only lowercase form used as the lookup key ("Don't" → "dont").
    static func key(_ word: String) -> String {
        String(word.lowercased().unicodeScalars.filter { $0.value >= 97 && $0.value <= 122 }.map(Character.init))
    }

    private func insert(word: String, score: Float) {
        let k = Self.key(word)
        guard !k.isEmpty,
              word.lowercased().allSatisfy({ ("a"..."z").contains($0) || $0 == "'" }) else { return }
        if let existing = index[k] {
            if score > entries[existing].score { entries[existing].score = score }
            return
        }
        var path: [UInt8] = []
        for u in k.utf8 {
            let c = u - 97
            if path.last != c { path.append(c) }
        }
        let i = entries.count
        entries.append(Entry(word: word, path: path, score: score))
        index[k] = i
        let first = Int(k.utf8.first! - 97), last = Int(k.utf8.last! - 97)
        buckets[first * 26 + last, default: []].append(Int32(i))
    }

    // MARK: Queries

    func score(of word: String) -> Float? {
        lock.lock(); defer { lock.unlock() }
        return index[Self.key(word)].map { entries[$0].score }
    }

    /// Canonical spelling for a word typed in any case ("dont" → "don't", "google" → "Google").
    func canonical(_ word: String) -> String? {
        lock.lock(); defer { lock.unlock() }
        return index[Self.key(word)].map { entries[$0].word }
    }

    func forEachCandidate(first: [UInt8], last: [UInt8], _ body: (Entry) -> Void) {
        lock.lock(); defer { lock.unlock() }
        for f in first {
            for l in last {
                guard let ids = buckets[Int(f) * 26 + Int(l)] else { continue }
                for id in ids { body(entries[Int(id)]) }
            }
        }
    }

    /// Remembers a word the user typed, so it's suggested and swipeable later.
    func learn(_ word: String) {
        let w = word.trimmingCharacters(in: .punctuationCharacters)
        guard w.count >= 2, w.count <= 24 else { return }
        var learned = BloopSettings.learnedWords
        let k = w
        learned[k, default: 0] += 1
        if learned.count > 2000 {             // keep the store small
            learned = learned.filter { $0.value > 1 }
        }
        BloopSettings.learnedWords = learned
        lock.lock()
        insert(word: k, score: Self.learnedScore(learned[k] ?? 1))
        self.learned.insert(k)
        learnedChanges += 1
        lock.unlock()
    }

    /// How many times a new word has to be typed before it's learned: once is often a typo.
    static let usesToLearn = 2

    /// Gboard-style learning while typing: counts a word that was typed and left as it was,
    /// and learns it from the second time on.
    func noteTyped(_ word: String) {
        guard word.count >= 2, word.count <= 24 else { return }
        var seen = BloopSettings.typedWords
        let uses = (seen[word] ?? 0) + 1
        if uses >= Self.usesToLearn {
            seen[word] = nil
            BloopSettings.typedWords = seen
            learn(word)
            return
        }
        if seen.count >= 500 { seen.removeAll() }   // one-off words, mostly typos
        seen[word] = uses
        BloopSettings.typedWords = seen
    }

    /// Learned words that start with `prefix` (any case), most used first.
    func learnedWords(startingWith prefix: String, limit: Int = 2) -> [String] {
        let p = prefix.lowercased()
        lock.lock(); defer { lock.unlock() }
        var found: [(word: String, score: Float)] = []
        for w in learned where w.count > p.count && w.lowercased().hasPrefix(p) {
            if let i = index[Self.key(w)] { found.append((w, entries[i].score)) }
        }
        found.sort { a, b in a.score != b.score ? a.score > b.score : a.word < b.word }
        return found.prefix(limit).map(\.word)
    }

    /// True when the person has typed and kept exactly this spelling before.
    func hasLearned(_ word: String) -> Bool {
        lock.lock(); defer { lock.unlock() }
        return learned.contains(word)
    }
}
