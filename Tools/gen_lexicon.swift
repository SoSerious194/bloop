// Builds Resources/lexicon.txt: "word<TAB>score" sorted by score desc.
// Uses macOS's frequency-ordered spell-checker completions as a frequency proxy.
// Run: swift Tools/gen_lexicon.swift > Resources/lexicon.txt
import AppKit

let sc = NSSpellChecker.shared
let letters = Array("abcdefghijklmnopqrstuvwxyz")
var best: [String: Double] = [:]
// Prefix "mass": share of dictionary words under each prefix. A word at position i of a
// prefix holding fraction f of the vocabulary has an estimated global rank of (i+1)/f.
let dict = (try? String(contentsOfFile: "/usr/share/dict/words", encoding: .utf8))?
    .split(separator: "\n").map { $0.lowercased() } ?? []
var mass: [String: Int] = [:]
for w in dict { for l in 1...min(4, w.count) { mass[String(w.prefix(l)), default: 0] += 1 } }
let total = Double(dict.count)

func complete(_ p: String) -> [String] {
    sc.completions(forPartialWordRange: NSRange(location: 0, length: p.utf16.count),
                   in: p, language: "en", inSpellDocumentWithTag: 0) ?? []
}

func record(_ p: String) -> Int {
    let c = complete(p)
    for (i, w) in c.enumerated() {
        // Shorter prefix + earlier position ⇒ more common word.
        let f = max(Double(mass[p] ?? 1), 1) / total
        let rank = Double(i + 1) / f
        let s = 14.0 - log2(rank)
        let ok = w.allSatisfy { $0.isLetter || $0 == "'" } && w.count <= 18
        guard ok else { continue }
        if s > (best[w] ?? -99) { best[w] = s }
    }
    return c.count
}

for a in letters {
    _ = record(String(a))
    for b in letters {
        guard record("\(a)\(b)") > 0 else { continue }
        for c in letters {
            let p3 = "\(a)\(b)\(c)"
            if record(p3) >= 20 {
                for d in letters { _ = record(p3 + String(d)) }
            }
        }
    }
}
// Single letters that are words.
// Conversational words the spell checker under-ranks.
let boosts: [String: Double] = ["okay": 7.5, "ok": 8, "lol": 6.5, "yeah": 7.5, "yes": 8.5, "gonna": 5.5, "wanna": 5, "haha": 5.5, "omg": 5, "btw": 4.5, "thx": 3.5, "tmrw": 3, "u": 5, "ur": 4, "im": 3, "hey": 7.5, "bro": 4.5, "cool": 7, "awesome": 6.5, "love": 8, "sure": 8, "later": 6.5, "tonight": 6, "busy": 5.5, "soon": 6.5, "cya": 3]
for (w, s) in boosts { best[w] = max(best[w] ?? -9, s) }
best["a"] = 13.5; best["i"] = 13; best["I"] = 13.5
// Drop lowercase duplicates of a capitalized form (keep the more common one).
var out: [(String, Double)] = []
for (w, s) in best {
    if w != w.lowercased(), let low = best[w.lowercased()], low >= s { continue }
    if w == w.lowercased(), let cap = best[w.prefix(1).uppercased() + w.dropFirst()], cap > s + 0.5 { continue }
    out.append((w, s))
}
out.sort { $0.1 > $1.1 }
for (w, s) in out { print("\(w)\t\(String(format: "%.2f", s))") }
