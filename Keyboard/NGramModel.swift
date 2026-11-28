import Foundation

/// The bundled next-word model built from Wikipedia (Resources/ngrams.txt, made by
/// Tools/gen_ngrams.py). Each line is `context<TAB>word word word…`, sorted by byte order.
///
/// The file is memory-mapped and binary-searched, so it costs almost no RAM: keyboards
/// have a tight memory limit and the table is several megabytes.
final class NGramModel: @unchecked Sendable {
    static let shared = NGramModel()

    private let lock = NSLock()
    private var data: Data?
    private var loaded = false

    private func loadIfNeeded() {
        guard !loaded else { return }
        loaded = true
        if let url = Bundle.main.url(forResource: "ngrams", withExtension: "txt") {
            data = try? Data(contentsOf: url, options: .alwaysMapped)
        }
    }

    /// Lets tools and tests point the model at a file outside the app bundle.
    func load(fileAt url: URL) {
        lock.lock(); defer { lock.unlock() }
        loaded = true
        data = try? Data(contentsOf: url, options: .alwaysMapped)
    }

    var isAvailable: Bool {
        lock.lock(); defer { lock.unlock() }
        loadIfNeeded()
        return data != nil
    }

    /// Most likely next words after `context` ("<s>", "of" or "one of"), best first.
    func next(after context: String) -> [String] {
        lock.lock(); defer { lock.unlock() }
        loadIfNeeded()
        guard let data, !context.isEmpty else { return [] }
        let key = Array(context.utf8)
        return data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) -> [String] in
            guard let base = raw.bindMemory(to: UInt8.self).baseAddress else { return [] }
            let count = raw.count
            var lo = 0, hi = count
            while lo < hi {
                let mid = (lo + hi) / 2
                // Back up to the start of the line containing `mid`.
                var start = mid
                while start > 0 && base[start - 1] != 0x0A { start -= 1 }
                var tab = start
                while tab < count && base[tab] != 0x09 && base[tab] != 0x0A { tab += 1 }
                let cmp = Self.compare(base + start, tab - start, key)
                if cmp == 0 {
                    var end = tab
                    while end < count && base[end] != 0x0A { end += 1 }
                    guard tab < end else { return [] }
                    let line = String(decoding: UnsafeBufferPointer(start: base + tab + 1, count: end - tab - 1),
                                      as: UTF8.self)
                    return line.split(separator: " ").map(String.init)
                } else if cmp < 0 {
                    // The key is after this line: continue past its end.
                    var end = tab
                    while end < count && base[end] != 0x0A { end += 1 }
                    lo = end + 1
                } else {
                    hi = start
                }
            }
            return []
        }
    }

    /// Byte-order comparison of a line's key with `key` (negative: line < key).
    private static func compare(_ p: UnsafePointer<UInt8>, _ n: Int, _ key: [UInt8]) -> Int {
        let m = min(n, key.count)
        for i in 0..<m where p[i] != key[i] {
            return Int(p[i]) - Int(key[i])
        }
        return n - key.count
    }
}
