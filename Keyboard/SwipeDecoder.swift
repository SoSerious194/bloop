import CoreGraphics
import Foundation

/// Gesture ("glide") typing decoder.
///
/// Compares the finger's path against the ideal path through each candidate word's keys,
/// in the spirit of SHARK²: a *location* channel (resampled point-to-point distance), an
/// *alignment* channel (every letter's key must be passed near, in order), and a word
/// frequency prior. Candidates are pre-filtered by the keys near the path's start and end.
struct SwipeDecoder {
    /// Centers of the a…z keys (index 0 = "a"), in the keyboard view's coordinates.
    let keyCenters: [CGPoint]
    /// Width of one letter key, used as the distance unit.
    let keyWidth: CGFloat

    struct Weights {
        var location: Double = 1.0
        var alignment: Double = 2.2
        var frequency: Double = 0.075
        var lengthMismatch: Double = 0.18
    }
    var weights = Weights()

    private static let samples = 32

    func decode(_ rawPath: [CGPoint], lexicon: Lexicon, limit: Int = 5) -> [String] {
        guard rawPath.count >= 2, keyCenters.count == 26, keyWidth > 0 else { return [] }
        let unit = Double(keyWidth)
        // Even spacing (~0.2 key) keeps the alignment step fast and speed-independent.
        let raw = rawPath.map { SIMD2(Double($0.x) / unit, Double($0.y) / unit) }
        let path = Self.resample(raw, count: max(8, min(160, Int(Self.length(raw) / 0.2))))
        let keys = keyCenters.map { SIMD2(Double($0.x) / unit, Double($0.y) / unit) }
        let userLength = Self.length(path)
        let userSampled = Self.resample(path, count: Self.samples)

        let firsts = nearestKeys(to: path.first!, keys: keys)
        let lasts = nearestKeys(to: path.last!, keys: keys)

        var scored: [(word: String, cost: Double)] = []
        scored.reserveCapacity(256)

        lexicon.forEachCandidate(first: firsts, last: lasts) { entry in
            let pts = entry.path.map { keys[Int($0)] }
            // Single-key words can't be swiped meaningfully.
            guard pts.count >= 2 else { return }

            let idealLength = Self.length(pts)
            let lengthGap = abs(userLength - idealLength)
            guard lengthGap < max(2.8, idealLength * 0.75) else { return }

            guard let align = alignmentCost(pts, path: path) else { return }
            let loc = Self.meanDistance(userSampled, Self.resample(pts, count: Self.samples))

            let cost = weights.location * loc
                + weights.alignment * align
                + weights.lengthMismatch * lengthGap
                - weights.frequency * Double(entry.score)
            scored.append((entry.word, cost))
        }

        scored.sort { $0.cost < $1.cost }
        var seen = Set<String>()
        var out: [String] = []
        for s in scored where seen.insert(s.word.lowercased()).inserted {
            out.append(s.word)
            if out.count == limit { break }
        }
        return out
    }

    /// Up to 3 keys within reach of a point, closest first.
    private func nearestKeys(to p: SIMD2<Double>, keys: [SIMD2<Double>]) -> [UInt8] {
        let ranked = keys.indices.map { (UInt8($0), Self.dist(p, keys[$0])) }.sorted { $0.1 < $1.1 }
        let near = ranked.prefix(3).filter { $0.1 < 1.25 }
        return (near.isEmpty ? Array(ranked.prefix(1)) : near).map(\.0)
    }

    /// Each letter's key must be passed close to, in order. Solved as a monotonic
    /// alignment (dynamic programming) between the word's keys and the path points.
    /// Returns nil if any letter's key is never approached.
    private func alignmentCost(_ pts: [SIMD2<Double>], path: [SIMD2<Double>]) -> Double? {
        let m = path.count, n = pts.count
        let miss = 50.0
        func cost(_ k: Int, _ j: Int) -> Double {
            let d = Self.dist(path[j], pts[k])
            if d > 1.2 { return miss }
            let slack = max(0, d - 0.4)
            return slack * slack
        }
        // First letter is anchored at the path start, last letter at the path end.
        var prev = [Double](repeating: .infinity, count: m)
        let head = max(1, min(m, m / 8 + 2))
        for j in 0..<head { prev[j] = cost(0, j) }
        var cur = [Double](repeating: .infinity, count: m)
        for k in 1..<n {
            var runningMin = Double.infinity
            for j in 0..<m {
                runningMin = min(runningMin, prev[j])
                cur[j] = runningMin + cost(k, j)
            }
            swap(&prev, &cur)
        }
        let tail = max(0, m - max(2, m / 8 + 2))
        var best = Double.infinity
        for j in tail..<m { best = min(best, prev[j]) }
        if best >= miss { return nil }
        return best / Double(n)
    }

    // MARK: Geometry

    private static func dist(_ a: SIMD2<Double>, _ b: SIMD2<Double>) -> Double {
        let d = a - b
        return (d.x * d.x + d.y * d.y).squareRoot()
    }

    private static func length(_ p: [SIMD2<Double>]) -> Double {
        zip(p, p.dropFirst()).reduce(0) { $0 + dist($1.0, $1.1) }
    }

    private static func meanDistance(_ a: [SIMD2<Double>], _ b: [SIMD2<Double>]) -> Double {
        zip(a, b).reduce(0) { $0 + dist($1.0, $1.1) } / Double(a.count)
    }

    /// Resamples a polyline to `count` evenly spaced points.
    static func resample(_ p: [SIMD2<Double>], count: Int) -> [SIMD2<Double>] {
        let total = length(p)
        guard total > 0 else { return Array(repeating: p[0], count: count) }
        let step = total / Double(count - 1)
        var out = [p[0]]
        out.reserveCapacity(count)
        var acc = 0.0
        var prev = p[0]
        var i = 1
        while i < p.count && out.count < count {
            let cur = p[i]
            let d = dist(prev, cur)
            if acc + d >= step && d > 0 {
                let t = (step - acc) / d
                let q = prev + (cur - prev) * t
                out.append(q)
                prev = q
                acc = 0
            } else {
                acc += d
                prev = cur
                i += 1
            }
        }
        while out.count < count { out.append(p[p.count - 1]) }
        return out
    }
}
