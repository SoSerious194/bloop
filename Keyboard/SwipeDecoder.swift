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

    /// Tuned with Tools/SwipeBench --tune on 700 words of synthetic swipes (built from the error
    /// pattern of real iPhone swipes), words in real sentences and 23 logged real swipes; checked
    /// on all 2,000 words: 91.0% right first time (was 84.5%), 95.3% in sentences (was 87.7%).
    struct Weights {
        var location: Double = 0.835
        var alignment: Double = 2.2
        var frequency: Double = 0.09
        var lengthMismatch: Double = 0.035
        /// Touch-down and lift-off are the most precise points of a swipe (fingers cut the corners
        /// in between), so a word whose first or last key isn't under them pays extra. Without
        /// these, "glide" lost to "flow" (started on g, f is next door) and to "glider".
        var start: Double = 2.0
        var end: Double = 2.33
        /// Lift-off errors run along the finger's heading: it overshoots the last key or lifts
        /// early, up to a key short ("rest" lifted near the r). That part of the error counts
        /// this much (0…1); sideways errors count fully.
        var endAlong: Double = 0.72
        /// Bonus for words the next-word model expects here ("the" vs "there", "he" vs "her"
        /// trace the same shape). The best guess gets the full bonus, the next half, and so on.
        var context: Double = 0.74
        /// Shape channel: the same comparison as `location` after centring both paths, so a
        /// swipe drawn a little off to one side still matches its word's shape.
        var shape: Double = 0.69
        /// How far (in key widths) a letter's key may be from the path and still count as
        /// passed, and how close is free.
        var reach: Double = 1.83
        var slack: Double = 0.54
    }
    var weights = Weights()

    private static let samples = 32

    /// `expected`: likely next words from the text before the cursor, best first.
    func decode(_ rawPath: [CGPoint], lexicon: Lexicon, limit: Int = 5, expected: [String] = []) -> [String] {
        guard rawPath.count >= 2, keyCenters.count == 26, keyWidth > 0 else { return [] }
        let unit = Double(keyWidth)
        // Even spacing (~0.2 key) keeps the alignment step fast and speed-independent.
        let raw = rawPath.map { SIMD2(Double($0.x) / unit, Double($0.y) / unit) }
        let path = Self.resample(raw, count: max(8, min(160, Int(Self.length(raw) / 0.2))))
        let keys = keyCenters.map { SIMD2(Double($0.x) / unit, Double($0.y) / unit) }
        let userLength = Self.length(path)
        let userSampled = Self.resample(path, count: Self.samples)
        let userCentred = Self.centred(userSampled)

        let firsts = nearestKeys(to: path.first!, keys: keys)
        let lasts = nearestKeys(to: path.last!, keys: keys, count: 5, within: 1.7)

        // Which way the finger was moving as it lifted (over its last ~half key). An early
        // lift short of the last key, or an overshoot past it, lies along this line; a key off
        // to the side was never reached ("glide" ends heading up into e, so it isn't "glider").
        var heading = SIMD2<Double>(0, 0)
        if let back = path.dropLast().last(where: { Self.dist($0, path[path.count - 1]) > 0.5 }) {
            heading = path[path.count - 1] - back
            heading /= Self.dist(heading, .zero)
        }

        var contextBonus: [String: Double] = [:]
        for (i, w) in expected.enumerated() where contextBonus[w.lowercased()] == nil {
            contextBonus[w.lowercased()] = weights.context / Double(i + 1)
        }

        var scored: [(word: String, cost: Double)] = []
        scored.reserveCapacity(256)

        lexicon.forEachCandidate(first: firsts, last: lasts) { entry in
            let pts = entry.path.map { keys[Int($0)] }
            // Single-key words can't be swiped meaningfully.
            guard pts.count >= 2 else { return }

            let idealLength = Self.length(pts)
            let lengthGap = abs(userLength - idealLength)
            guard lengthGap < max(2.8, idealLength * 0.75) else { return }

            let endDist = { (p: SIMD2<Double>) in self.liftOffDistance(p, key: pts[pts.count - 1], heading: heading) }

            guard let align = alignmentCost(pts, path: path, lastDistance: endDist) else { return }
            let ideal = Self.resample(pts, count: Self.samples)
            let loc = Self.meanDistance(userSampled, ideal)
            let shapeCost = weights.shape > 0 ? Self.meanDistance(userCentred, Self.centred(ideal)) : 0

            let startMiss = max(0, Self.dist(path[0], pts[0]) - 0.35)
            let endMiss = max(0, endDist(path[path.count - 1]) - 0.5)
            let cost = weights.location * loc
                + weights.shape * shapeCost
                + weights.start * startMiss * startMiss
                + weights.end * endMiss * endMiss
                + weights.alignment * align
                + weights.lengthMismatch * lengthGap
                - weights.frequency * Double(entry.score)
                - (contextBonus.isEmpty ? 0 : contextBonus[entry.word.lowercased()] ?? 0)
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

    /// Distance from a lift-off point to a word's last key, with the part along the finger's
    /// heading discounted by `weights.endAlong`.
    private func liftOffDistance(_ p: SIMD2<Double>, key: SIMD2<Double>, heading: SIMD2<Double>) -> Double {
        let d = p - key
        let along = (d * heading).sum()
        let across = d.x * heading.y - d.y * heading.x
        let a = along * weights.endAlong
        return (a * a + across * across).squareRoot()
    }

    /// Up to `count` keys within reach of a point, closest first.
    private func nearestKeys(to p: SIMD2<Double>, keys: [SIMD2<Double>], count: Int = 3,
                             within: Double = 1.25) -> [UInt8] {
        let ranked = keys.indices.map { (UInt8($0), Self.dist(p, keys[$0])) }.sorted { $0.1 < $1.1 }
        let near = ranked.prefix(count).filter { $0.1 < within }
        return (near.isEmpty ? Array(ranked.prefix(1)) : near).map(\.0)
    }

    /// Each letter's key must be passed close to, in order. Solved as a monotonic
    /// alignment (dynamic programming) between the word's keys and the path points.
    /// Returns nil if any letter's key is never approached.
    private func alignmentCost(_ pts: [SIMD2<Double>], path: [SIMD2<Double>],
                               lastDistance: (SIMD2<Double>) -> Double) -> Double? {
        let m = path.count, n = pts.count
        let miss = 50.0
        func cost(_ k: Int, _ j: Int) -> Double {
            let d = k == n - 1 ? lastDistance(path[j]) : Self.dist(path[j], pts[k])
            if d > weights.reach { return miss }
            let slack = max(0, d - weights.slack)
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

    private static func centred(_ p: [SIMD2<Double>]) -> [SIMD2<Double>] {
        let c = p.reduce(SIMD2<Double>(0, 0), +) / Double(p.count)
        return p.map { $0 - c }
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
