import CoreGraphics
import Foundation

// Offline glide-typing benchmark.
//
// Fakes swipes for the 2,000 common words in words.txt with the error pattern measured from
// real swipes on an iPhone, decodes them and reports how often the right word comes first.
// Optionally replays real swipes recorded by the keyboard's debug touch log.
//
//   swiftc -O -o /tmp/bench Shared/Settings.swift Shared/GiphyService.swift Keyboard/Lexicon.swift \
//       Keyboard/SwipeDecoder.swift Keyboard/NGramModel.swift Keyboard/NextWordPredictor.swift \
//       Tools/SwipeBench/main.swift
//   /tmp/bench                         # synthetic, measured noise
//   /tmp/bench --noise 1.3             # sloppier swipes
//   /tmp/bench --real log.txt:glide    # replay logged swipes of a known word (repeatable)
//   /tmp/bench --real swipes.txt:'*'    # replay swipes the keyboard saved (-dumpSwipeSamples)
//   /tmp/bench --lexicon other.txt     # compare word lists
//   /tmp/bench --tune 300              # search for better decoder weights
//   /tmp/bench --holdout work/holdout.txt   # also swipe words inside real sentences, with the
//                                           # words before them as context
//
// Decoder weights can be overridden for experiments: START=2 END=1 /tmp/bench

setvbuf(stdout, nil, _IOLBF, 0)

// MARK: Keyboard geometry (iPhone 17 Pro, default Bloop layout, from the touch log)

let keyWidth: CGFloat = 36
let rows = ["qwertyuiop", "asdfghjkl", "zxcvbnm"]
let rowY: [CGFloat] = [81, 132, 183]
let rowX0: [CGFloat] = [22, 42, 82]
let pitch: CGFloat = 39.6
var centers = Array(repeating: CGPoint.zero, count: 26)
for (r, row) in rows.enumerated() {
    for (i, ch) in row.enumerated() {
        centers[Int(ch.asciiValue! - 97)] = CGPoint(x: rowX0[r] + pitch * CGFloat(i), y: rowY[r])
    }
}

// MARK: Arguments

var args = Array(CommandLine.arguments.dropFirst())
func option(_ name: String) -> String? {
    guard let i = args.firstIndex(of: name), i + 1 < args.count else { return nil }
    let v = args[i + 1]
    args.removeSubrange(i...(i + 1))
    return v
}
let noiseScale = Double(option("--noise") ?? "1") ?? 1
let lexiconPath = option("--lexicon") ?? "Resources/lexicon.txt"
let tuneRounds = Int(option("--tune") ?? "0") ?? 0
let wordLimit = Int(option("--words") ?? "2000") ?? 2000
var realSets: [(path: String, word: String)] = []
while let r = option("--real") {
    let parts = r.split(separator: ":")
    realSets.append((String(parts[0]), String(parts[1])))
}
let holdoutPath = option("--holdout")
let contextSamples = Int(option("--context") ?? "1000") ?? 1000
let verbose = args.contains("-v")

let lex = Lexicon()
lex.load(text: try! String(contentsOfFile: lexiconPath, encoding: .utf8))
let vocabulary = try! String(contentsOfFile: "Tools/SwipeBench/words.txt", encoding: .utf8)
    .split(separator: "\n").map(String.init).prefix(wordLimit)

// MARK: Seeded randomness (same swipes every run, so changes are comparable)

struct SplitMix: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
func gauss(_ sd: Double, _ rng: inout SplitMix) -> Double {
    let u1 = Double.random(in: 0.000_001..<1, using: &rng), u2 = Double.random(in: 0..<1, using: &rng)
    return sd * noiseScale * (-2 * log(u1)).squareRoot() * cos(2 * .pi * u2)
}

// MARK: Synthetic swipes
//
// Error pattern measured from 23 real swipes (glide, test, rest), in key widths:
//   start:   sd 0.27 across, 0.16 up/down        (touch-down is precise)
//   corners: ~0.43 off, cut toward the inside of the turn
//   end:     ~0.5 off, mostly along the direction of travel: overshoots ("glide" past e)
//            and early lifts (up to a key short of the t in "rest")

func syntheticSwipe(_ word: String, _ rng: inout SplitMix) -> [CGPoint]? {
    var keys: [SIMD2<Double>] = []
    for u in word.utf8 where u >= 97 && u <= 122 {
        let c = centers[Int(u - 97)]
        let p = SIMD2(Double(c.x), Double(c.y)) / Double(keyWidth)
        if keys.last != p { keys.append(p) }
    }
    guard keys.count >= 2 else { return nil }
    var targets = keys
    targets[0] += SIMD2(gauss(0.27, &rng), gauss(0.16, &rng))
    let bias = SIMD2(gauss(0.12, &rng), gauss(0.12, &rng))
    for i in 1..<(keys.count - 1) {
        targets[i] += bias + SIMD2(gauss(0.25, &rng), gauss(0.25, &rng))
    }
    let n = keys.count - 1
    var dir = keys[n] - keys[n - 1]
    dir /= max((dir * dir).sum().squareRoot(), 0.001)
    let perp = SIMD2(-dir.y, dir.x)
    targets[n] += dir * gauss(0.45, &rng) - dir * 0.15 * noiseScale + perp * gauss(0.2, &rng)

    // Dense polyline through the targets, then a moving average that cuts the corners.
    var dense: [SIMD2<Double>] = []
    for (a, b) in zip(targets, targets.dropFirst()) {
        let len = ((b - a) * (b - a)).sum().squareRoot()
        let steps = max(2, Int(len / 0.08))
        for s in 0..<steps { dense.append(a + (b - a) * (Double(s) / Double(steps))) }
    }
    dense.append(targets[n])
    let window = max(1, Int(max(0.1, 0.35 + gauss(0.12, &rng)) / 0.08))
    var smooth: [SIMD2<Double>] = []
    for i in dense.indices {
        let lo = max(0, i - window), hi = min(dense.count - 1, i + window)
        let sum = dense[lo...hi].reduce(SIMD2<Double>(0, 0), +)
        smooth.append(sum / Double(hi - lo + 1))
    }
    smooth[0] = dense[0]
    smooth[smooth.count - 1] = dense[dense.count - 1]
    // The keyboard samples roughly every 6 pt.
    let stride = max(1, Int(6 / (0.08 * Double(keyWidth))))
    var out = Swift.stride(from: 0, to: smooth.count, by: stride).map { smooth[$0] }
    if out.last != smooth.last { out.append(smooth.last!) }
    return out.map { CGPoint(x: $0.x * Double(keyWidth), y: $0.y * Double(keyWidth)) }
}

// MARK: Real swipes from the touch log ("SWIPE-DECODE … kw=… keys=… path=…")

struct RealSwipe { let word: String; let keys: [CGPoint]; let kw: CGFloat; let path: [CGPoint] }
func points(_ s: Substring) -> [CGPoint] {
    s.split(whereSeparator: { $0 == " " || $0.isNewline }).compactMap {
        let c = $0.split(separator: ",")
        guard c.count == 2, let x = Double(c[0]), let y = Double(c[1]) else { return nil }
        return CGPoint(x: x, y: y)
    }
}
var real: [RealSwipe] = []
for set in realSets {
    let text = try! String(contentsOfFile: set.path, encoding: .utf8).replacingOccurrences(of: "\r", with: "")
    for line in text.split(separator: "\n") where line.contains("path=") {
        guard let k = line.range(of: "keys="), let p = line.range(of: " path="), let w = line.range(of: "kw=") else { continue }
        let kw = Double(line[w.upperBound...].prefix { $0.isNumber || $0 == "." }) ?? 36
        let word = set.word != "*" ? set.word : line.range(of: "word=").map { String(line[$0.upperBound...].prefix { $0 != " " }) } ?? ""
        real.append(RealSwipe(word: word, keys: points(line[k.upperBound..<p.lowerBound]),
                              kw: CGFloat(kw), path: points(line[p.upperBound...])))
    }
}

// MARK: Scoring

var rng = SplitMix(state: 42)
let synthetic: [(word: String, path: [CGPoint])] = vocabulary.compactMap { w in
    syntheticSwipe(w, &rng).map { (w, $0) }
}

// MARK: Words in sentences (context)

var inContext: [(word: String, path: [CGPoint], expected: [String])] = []
if let holdoutPath {
    NGramModel.shared.load(fileAt: URL(fileURLWithPath: "Resources/ngrams.txt"))
    let vocab = Set(vocabulary)
    var ctxRng = SplitMix(state: 99)
    let lines = try! String(contentsOfFile: holdoutPath, encoding: .utf8).split(separator: "\n")
    while inContext.count < contextSamples {
        let line = lines[Int.random(in: 0..<lines.count, using: &ctxRng)]
        // Sentences are separated by " | " in holdout.txt.
        let sentences = line.components(separatedBy: " | ")
        let sentence = sentences[Int.random(in: 0..<sentences.count, using: &ctxRng)].split(separator: " ").map(String.init)
        let spots = sentence.indices.filter { vocab.contains(sentence[$0].lowercased()) }
        guard let i = spots.randomElement(using: &ctxRng),
              let path = syntheticSwipe(sentence[i].lowercased(), &ctxRng) else { continue }
        let before = sentence[..<i].joined(separator: " ") + (i > 0 ? " " : "")
        let expected = MainActor.assumeIsolated {
            NextWordPredictor.shared.predictions(after: before, limit: 10, engine: .wikipedia)
        }
        inContext.append((sentence[i].lowercased(), path, expected))
    }
}

struct Result {
    var top1 = 0, top3 = 0, n = 0, realTop1 = 0, realN = 0, ctxTop1 = 0, ctxN = 0
    var misses: [String] = []
}
func evaluate(_ weights: SwipeDecoder.Weights, keepMisses: Bool = false) -> Result {
    var r = Result()
    var decoder = SwipeDecoder(keyCenters: centers, keyWidth: keyWidth)
    decoder.weights = weights
    for (word, path) in synthetic {
        let out = decoder.decode(path, lexicon: lex, limit: 3).map { $0.lowercased() }
        r.n += 1
        if out.first == word { r.top1 += 1 } else if keepMisses { r.misses.append("\(word)→\(out.first ?? "-")") }
        if out.contains(word) { r.top3 += 1 }
    }
    for c in inContext {
        let out = decoder.decode(c.path, lexicon: lex, limit: 1, expected: c.expected).map { $0.lowercased() }
        r.ctxN += 1
        if out.first == c.word { r.ctxTop1 += 1 }
    }
    for s in real {
        let ox = CGFloat(Double(env["OFFX"] ?? "0") ?? 0) * s.kw, oy = CGFloat(Double(env["OFFY"] ?? "0") ?? 0) * s.kw
        var d = SwipeDecoder(keyCenters: s.keys.map { CGPoint(x: $0.x + ox, y: $0.y + oy) }, keyWidth: s.kw)
        d.weights = weights
        let out = d.decode(s.path, lexicon: lex, limit: 3).map { $0.lowercased() }
        r.realN += 1
        if out.first == s.word { r.realTop1 += 1 } else if keepMisses { r.misses.append("real \(s.word)→\(out.first ?? "-")") }
    }
    return r
}
func report(_ r: Result, _ label: String) {
    var line = String(format: "%@ synthetic top1 %.1f%%  top3 %.1f%%", label,
                      100 * Double(r.top1) / Double(max(r.n, 1)), 100 * Double(r.top3) / Double(max(r.n, 1)))
    if r.ctxN > 0 { line += String(format: "  in sentences %.1f%%", 100 * Double(r.ctxTop1) / Double(r.ctxN)) }
    if r.realN > 0 { line += "  real \(r.realTop1)/\(r.realN)" }
    print(line)
}

var weights = SwipeDecoder.Weights()
let env = ProcessInfo.processInfo.environment
let knobs: [(String, WritableKeyPath<SwipeDecoder.Weights, Double>)] = [
    ("LOC", \.location), ("ALIGN", \.alignment), ("FREQ", \.frequency), ("LEN", \.lengthMismatch),
    ("START", \.start), ("END", \.end), ("ENDALONG", \.endAlong), ("REACH", \.reach), ("SLACK", \.slack),
    ("CONTEXT", \.context), ("SHAPE", \.shape),
]
for (name, key) in knobs { if let v = env[name].flatMap(Double.init) { weights[keyPath: key] = v } }

let t0 = Date()
let base = evaluate(weights, keepMisses: verbose)
report(base, "current ")
print(String(format: "  %.1f ms per swipe", Date().timeIntervalSince(t0) * 1000 / Double(base.n + base.realN + base.ctxN)))
if verbose { print("  misses:", base.misses.prefix(80).joined(separator: "  ")) }

// MARK: Tuning: random-restart hill climbing on synthetic top-1 (+ real swipes, weighted x5)

if tuneRounds > 0 {
    func objective(_ r: Result) -> Double { Double(r.top1) + Double(r.ctxTop1) + 5 * Double(r.realTop1) }
    var best = weights, bestScore = objective(base)
    var tuneRng = SplitMix(state: 7)
    for round in 1...tuneRounds {
        var w = best
        let (name, key) = knobs[Int.random(in: 0..<knobs.count, using: &tuneRng)]
        let factor = exp(Double.random(in: -0.5...0.5, using: &tuneRng))
        w[keyPath: key] = max(0, w[keyPath: key] == 0 ? 0.3 : w[keyPath: key] * factor)
        let r = evaluate(w)
        let s = objective(r)
        if s > bestScore {
            best = w; bestScore = s
            report(r, String(format: "round %3d %@=%.3f", round, name, w[keyPath: key]))
        }
    }
    print("best:", knobs.map { String(format: "%@=%.3f", $0.0, best[keyPath: $0.1]) }.joined(separator: " "))
}
