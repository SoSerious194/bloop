import Foundation
import CoreGraphics

// iPhone-ish QWERTY geometry: 37.5pt keys, 54pt rows.
let kw: CGFloat = 37.5, rh: CGFloat = 54
let rows = ["qwertyuiop", "asdfghjkl", "zxcvbnm"]
let offsets: [CGFloat] = [0, kw / 2, kw * 1.5]
var centers = Array(repeating: CGPoint.zero, count: 26)
for (r, row) in rows.enumerated() {
    for (i, ch) in row.enumerated() {
        centers[Int(ch.asciiValue! - 97)] = CGPoint(x: offsets[r] + kw * (CGFloat(i) + 0.5), y: rh * (CGFloat(r) + 0.5))
    }
}
let lex = Lexicon()
lex.load(text: try! String(contentsOfFile: "Resources/lexicon.txt", encoding: .utf8))
var rng = SystemRandomNumberGenerator()
func gauss(_ s: Double) -> CGFloat {
    let u1 = Double.random(in: 0.0001..<1, using: &rng), u2 = Double.random(in: 0..<1, using: &rng)
    return CGFloat(s * (-2 * log(u1)).squareRoot() * cos(2 * .pi * u2))
}
func swipe(_ word: String, noise: Double) -> [CGPoint] {
    let pts = word.compactMap { $0.asciiValue }.filter { $0 >= 97 && $0 <= 122 }
        .map { centers[Int($0 - 97)] }.map { CGPoint(x: $0.x + gauss(noise) * kw, y: $0.y + gauss(noise) * rh * 0.8) }
    var out: [CGPoint] = []
    for (a, b) in zip(pts, pts.dropFirst()) {
        let n = max(2, Int(hypot(b.x - a.x, b.y - a.y) / 6))
        for i in 0..<n {
            let t = CGFloat(i) / CGFloat(n)
            // slight arc so paths aren't perfectly straight
            let bow = sin(t * .pi) * gauss(0.15) * kw
            out.append(CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t + bow))
        }
    }
    out.append(pts.last!)
    return out
}
let words = CommandLine.arguments.count > 2 ? CommandLine.arguments[2].split(separator: ",").map(String.init) :
 ["hello","the","what","good","thanks","going","tomorrow","really","people","because","think","about","would","there","their","where","right","great","love","meeting","coffee","later","sounds","perfect","weekend","dinner","please","sorry","maybe","awesome","question","keyboard","haptic","search","answer","quickly","typing","phone","message","friend","today","home","work","time","know","like","just","yeah","okay","nice"]
let decoder = SwipeDecoder(keyCenters: centers, keyWidth: kw)
let noise = Double(CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "0.22")!
var top1 = 0, top3 = 0, n = 0
let t0 = Date()
for _ in 0..<4 { for w in words {
    let res = decoder.decode(swipe(w, noise: noise), lexicon: lex, limit: 5)
    n += 1
    if res.first?.lowercased() == w { top1 += 1 } else { if n <= words.count * 2 { print("miss \(w) -> \(res.prefix(4))") } }
    if res.prefix(3).contains(where: { $0.lowercased() == w }) { top3 += 1 }
}}
print(String(format: "noise %.2f  top1 %.1f%%  top3 %.1f%%  avg %.1fms", noise, 100*Double(top1)/Double(n), 100*Double(top3)/Double(n), Date().timeIntervalSince(t0)*1000/Double(n)))
