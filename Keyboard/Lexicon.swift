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

    /// Loads the bundled lexicon once (safe to call repeatedly / from any thread).
    func loadIfNeeded(bundle: Bundle = .main) {
        lock.lock(); defer { lock.unlock() }
        guard !isLoaded else { return }
        if let url = bundle.url(forResource: "lexicon", withExtension: "txt"),
           let text = try? String(contentsOf: url, encoding: .utf8) {
            load(text: text)
        }
        for (word, count) in TactileSettings.learnedWords {
            insert(word: word, score: Self.learnedScore(count))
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
        var learned = TactileSettings.learnedWords
        let k = w
        learned[k, default: 0] += 1
        if learned.count > 2000 {             // keep the store small
            learned = learned.filter { $0.value > 1 }
        }
        TactileSettings.learnedWords = learned
        lock.lock(); insert(word: k, score: Self.learnedScore(learned[k] ?? 1)); lock.unlock()
    }
}
