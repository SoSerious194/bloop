// Renders Bloop's app icon: a minimal black-and-white keyboard with the "b" key highlighted.
// Outputs light, dark and tinted 1024×1024 PNGs (opaque, as the App Store requires).
// Run: swiftc -o /tmp/icon Tools/IconRenderer/main.swift && /tmp/icon App/Assets.xcassets/AppIcon.appiconset black ripple
import AppKit
import CoreGraphics
import CoreText

let size: CGFloat = 1024
let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "."
let style = CommandLine.arguments.count > 2 ? CommandLine.arguments[2] : "black"   // "black" or "white" background
/// "plain", "lettered", "pop" (b pops up above its key) or "ripple" (rings around b).
let flavor = CommandLine.arguments.count > 3 ? CommandLine.arguments[3] : "ripple"

func gray(_ w: CGFloat, _ a: CGFloat = 1) -> CGColor { CGColor(gray: w, alpha: a) }

struct Palette { let bg, key, highlight, letter: CGColor }

enum Variant { case light, dark, tinted }

func palette(_ v: Variant) -> Palette {
    switch (v, style) {
    case (.light, "white"): return Palette(bg: gray(0.97), key: gray(0.80), highlight: gray(0.05), letter: gray(1))
    case (.light, _):       return Palette(bg: gray(0.04), key: gray(0.20), highlight: gray(1), letter: gray(0.04))
    case (.dark, _):        return Palette(bg: gray(0.0), key: gray(0.16), highlight: gray(0.95), letter: gray(0.0))
    case (.tinted, _):      return Palette(bg: gray(0.0), key: gray(0.30), highlight: gray(1), letter: gray(0.0))
    }
}

/// A real phone keyboard: 10 / 9 / shift + 7 + delete / 123 + space + return.
/// Units are key widths; the "b" is the 5th letter of row three (z x c v b n m).
func layout() -> [[(width: CGFloat, label: String)]] {
    let row1 = "qwertyuiop".map { (CGFloat(1), String($0)) }
    let row2 = "asdfghjkl".map { (CGFloat(1), String($0)) }
    let row3 = [(CGFloat(1.4), "⇧")] + "zxcvbnm".map { (CGFloat(1), String($0)) } + [(CGFloat(1.4), "⌫")]
    let row4: [(CGFloat, String)] = [(1.4, "123"), (5.6, ""), (1.4, "↵")]
    return [row1, row2, row3, row4].map { $0.map { (width: $0.0, label: $0.1) } }
}

func render(_ v: Variant, to file: String) {
    let p = palette(v)
    let cs = CGColorSpace(name: CGColorSpace.sRGB)!
    let ctx = CGContext(data: nil, width: Int(size), height: Int(size), bitsPerComponent: 8, bytesPerRow: 0,
                        space: cs, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    ctx.setFillColor(p.bg)
    ctx.fill(CGRect(x: 0, y: 0, width: size, height: size))

    // Keyboard block fills most of the icon; keys get a darker lip underneath for depth.
    let lettered = flavor != "plain"
    let unit: CGFloat = lettered ? 76 : 70, gap: CGFloat = 11, rowGap: CGFloat = 15
    let keyH: CGFloat = lettered ? 96 : 84, corner: CGFloat = 17, lip: CGFloat = lettered ? 7 : 0
    let rows = layout()
    let blockW = 10 * unit + 9 * gap
    let blockH = CGFloat(rows.count) * keyH + CGFloat(rows.count - 1) * rowGap
    let left = (size - blockW) / 2
    var top = (size + blockH) / 2 - (flavor == "pop" ? 60 : 0)   // room above for the pop-up
    var bRect = CGRect.zero

    for row in rows {
        let total = row.reduce(0) { $0 + $1.width }
        let rowW = total * unit + (total - 1) * gap
        var x = left + (blockW - rowW) / 2
        let y = top - keyH
        for key in row {
            let w = key.width * unit + (key.width - 1) * gap
            let rect = CGRect(x: x, y: y, width: w, height: keyH)
            let isB = key.label == "b"
            if isB { bRect = rect }
            if lip > 0 {   // lip / shadow
                ctx.addPath(CGPath(roundedRect: rect.offsetBy(dx: 0, dy: -lip), cornerWidth: corner, cornerHeight: corner, transform: nil))
                ctx.setFillColor(isB ? gray(0.55) : gray(0.11))
                ctx.fillPath()
            }
            ctx.addPath(CGPath(roundedRect: rect, cornerWidth: corner, cornerHeight: corner, transform: nil))
            ctx.setFillColor(isB && flavor != "pop" ? p.highlight : (isB && flavor == "pop" ? gray(0.32) : p.key))
            ctx.fillPath()
            if isB && flavor != "pop" {
                drawLetter("b", in: rect, size: 64, color: p.letter, ctx: ctx)
            } else if lettered && !key.label.isEmpty {
                drawLetter(key.label, in: rect, size: key.label.count > 1 ? 30 : 40, color: gray(0.52), ctx: ctx)
            }
            x += w + gap
        }
        top -= keyH + rowGap
    }

    if flavor == "ripple" {
        let c = CGPoint(x: bRect.midX, y: bRect.midY)
        for (i, r) in [CGFloat(105), 150, 198].enumerated() {
            ctx.setStrokeColor(gray(1, [0.55, 0.32, 0.16][i]))
            ctx.setLineWidth(6)
            ctx.strokeEllipse(in: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2))
        }
        // Redraw the b key on top of the rings.
        ctx.addPath(CGPath(roundedRect: bRect, cornerWidth: corner, cornerHeight: corner, transform: nil))
        ctx.setFillColor(p.highlight)
        ctx.fillPath()
        drawLetter("b", in: bRect, size: 64, color: p.letter, ctx: ctx)
    }

    if flavor == "pop" {
        // iOS-style key preview: a balloon rising from the b key.
        let bw: CGFloat = 150, bh: CGFloat = 170
        let balloon = CGRect(x: bRect.midX - bw / 2, y: bRect.maxY + 18, width: bw, height: bh)
        let path = CGMutablePath()
        path.addRoundedRect(in: balloon, cornerWidth: 30, cornerHeight: 30)
        path.addRoundedRect(in: CGRect(x: bRect.minX, y: bRect.minY, width: bRect.width, height: balloon.minY - bRect.minY + 40),
                            cornerWidth: corner, cornerHeight: corner)
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 30, color: gray(0, 0.6))
        ctx.addPath(path)
        ctx.setFillColor(p.highlight)
        ctx.fillPath()
        ctx.restoreGState()
        drawLetter("b", in: balloon.insetBy(dx: 0, dy: 10), size: 110, color: p.letter, ctx: ctx)
    }

    let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!)
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(out)/\(file)"))
    print("wrote \(out)/\(file)")
}

func drawLetter(_ s: String, in rect: CGRect, size fontSize: CGFloat, color: CGColor, ctx: CGContext) {
    let font = CTFontCreateWithName("SFProRounded-Semibold" as CFString, fontSize, nil)
    let attr = NSAttributedString(string: s, attributes: [
        NSAttributedString.Key(kCTFontAttributeName as String): font,
        NSAttributedString.Key(kCTForegroundColorAttributeName as String): color,
    ])
    let line = CTLineCreateWithAttributedString(attr)
    let bounds = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
    ctx.textPosition = CGPoint(x: rect.midX - bounds.width / 2 - bounds.minX,
                               y: rect.midY - bounds.height / 2 - bounds.minY)
    CTLineDraw(line, ctx)
}

render(.light, to: "AppIcon.png")
render(.dark, to: "AppIcon-dark.png")
render(.tinted, to: "AppIcon-tinted.png")
