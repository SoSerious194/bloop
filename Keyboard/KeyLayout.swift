import UIKit

enum KeyPage { case letters, numbers, symbols }

enum ShiftState { case off, on, locked }

enum KeyAction: Equatable {
    case char(String)
    case shift
    case backspace
    case page(KeyPage)
    case globe
    case emoji
    /// Splits / joins the letters on wide keyboards.
    case split
    case space
    case ret
}

struct KeySpec {
    let action: KeyAction
    /// Text label; nil means an SF Symbol is used (see `symbol`).
    var label: String?
    var symbol: String?
    /// Relative width (1 = one letter key).
    var width: CGFloat = 1
    /// Long-press alternates. The first one is shown as a small hint.
    var alternates: [String] = []
    var isSpecial: Bool {
        switch action {
        case .char: false
        case .space: false
        default: true
        }
    }
}

enum KeyLayout {
    /// Long-press alternates per letter (Gboard-style: top row numbers come first).
    static let alternates: [Character: [String]] = [
        "q": ["1"], "w": ["2"], "e": ["3", "é", "è", "ê", "ë", "ē"], "r": ["4"], "t": ["5"],
        "y": ["6", "ÿ"], "u": ["7", "ú", "ù", "û", "ü"], "i": ["8", "í", "ì", "î", "ï"],
        "o": ["9", "ó", "ò", "ô", "ö", "õ", "ø"], "p": ["0"],
        "a": ["@", "á", "à", "â", "ä", "ã", "å", "æ"], "s": ["*", "ß", "$"], "d": ["-"], "f": ["+"],
        "g": ["="], "h": ["#"], "j": ["("], "k": [")"], "l": ["/"],
        "z": ["_"], "x": ["\""], "c": ["'", "ç"], "v": [":"], "b": [";"], "n": ["!", "ñ"], "m": ["?"],
    ]

    struct Options {
        var needsGlobe = false
        var returnLabel: String?
        /// A dedicated 1–0 row above the letters.
        var numberRow = false
        /// Numbers/symbols on long-press (and their hints) for letter keys.
        var longPressSymbols = true
        /// Emoji key between the comma and the space bar.
        var emojiKey = true
        /// Wide keyboards (iPad, iPhone Duo unfolded) get a key that splits the letters.
        var splitKey = false
        var split = false
    }

    static func rows(page: KeyPage, shift: ShiftState, options o: Options) -> [[KeySpec]] {
        let caps = shift != .off
        let needsGlobe = o.needsGlobe, returnLabel = o.returnLabel
        func letters(_ s: String) -> [KeySpec] {
            s.map { ch in
                var alts = alternates[ch] ?? []
                if !o.longPressSymbols || o.numberRow {
                    // With a number row the digits are one tap away; without symbols only accents remain.
                    alts = alts.filter { $0.first?.isLetter == true || (o.longPressSymbols && !$0.first!.isNumber) }
                }
                return KeySpec(action: .char(caps ? ch.uppercased() : String(ch)),
                               label: caps ? ch.uppercased() : String(ch),
                               alternates: alts.map { caps ? $0.uppercased() : $0 })
            }
        }
        func chars(_ s: [String]) -> [KeySpec] { s.map { KeySpec(action: .char($0), label: $0) } }

        let shiftSymbol: String = switch shift {
        case .off: "shift"
        case .on: "shift.fill"
        case .locked: "capslock.fill"
        }
        let backspace = KeySpec(action: .backspace, symbol: "delete.left", width: 1.5)

        var bottom: [KeySpec] = []
        switch page {
        case .letters: bottom.append(KeySpec(action: .page(.numbers), label: "?123", width: 1.4))
        case .numbers, .symbols: bottom.append(KeySpec(action: .page(.letters), label: "ABC", width: 1.4))
        }
        bottom.append(KeySpec(action: .char(","), label: ",", alternates: [";", ":", "…"]))
        if o.emojiKey { bottom.append(KeySpec(action: .emoji, symbol: "face.smiling")) }
        if o.splitKey {
            bottom.append(KeySpec(action: .split, symbol: o.split ? "rectangle.split.2x1.fill" : "rectangle.split.2x1"))
        }
        if needsGlobe { bottom.append(KeySpec(action: .globe, symbol: "globe", width: 1.1)) }
        let fixed: CGFloat = 1.4 + 1 + 1 + 1.7 + (needsGlobe ? 1.1 : 0) + (o.emojiKey ? 1 : 0) + (o.splitKey ? 1 : 0)
        bottom.append(KeySpec(action: .space, label: "", width: 10 - fixed))
        bottom.append(KeySpec(action: .char("."), label: ".", alternates: ["?", "!", "'", "\"", "-", "…"]))
        if let returnLabel {
            bottom.append(KeySpec(action: .ret, label: returnLabel, width: 1.7))
        } else {
            bottom.append(KeySpec(action: .ret, symbol: "return.left", width: 1.7))
        }

        switch page {
        case .letters:
            let digits = o.numberRow ? [chars(["1", "2", "3", "4", "5", "6", "7", "8", "9", "0"])] : []
            return digits + [
                letters("qwertyuiop"),
                letters("asdfghjkl"),
                [KeySpec(action: .shift, symbol: shiftSymbol, width: 1.5)] + letters("zxcvbnm") + [backspace],
                bottom,
            ]
        case .numbers:
            return [
                chars(["1", "2", "3", "4", "5", "6", "7", "8", "9", "0"]),
                chars(["-", "/", ":", ";", "(", ")", "$", "&", "@", "\""]),
                [KeySpec(action: .page(.symbols), label: "#+=", width: 1.5)]
                    + chars([".", ",", "?", "!", "'"]).map { var k = $0; k.width = 1.4; return k } + [backspace],
                bottom,
            ]
        case .symbols:
            return [
                chars(["[", "]", "{", "}", "#", "%", "^", "*", "+", "="]),
                chars(["_", "\\", "|", "~", "<", ">", "€", "£", "₹", "•"]),
                [KeySpec(action: .page(.numbers), label: "123", width: 1.5)]
                    + chars([".", ",", "?", "!", "'"]).map { var k = $0; k.width = 1.4; return k } + [backspace],
                bottom,
            ]
        }
    }
}
