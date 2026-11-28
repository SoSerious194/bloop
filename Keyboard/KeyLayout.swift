import UIKit

enum KeyPage { case letters, numbers, symbols }

enum ShiftState { case off, on, locked }

enum KeyAction: Equatable {
    case char(String)
    case shift
    case backspace
    case page(KeyPage)
    case globe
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

    static func rows(page: KeyPage, shift: ShiftState, needsGlobe: Bool, returnLabel: String?) -> [[KeySpec]] {
        let caps = shift != .off
        func letters(_ s: String) -> [KeySpec] {
            s.map { ch in
                KeySpec(action: .char(caps ? ch.uppercased() : String(ch)),
                        label: caps ? ch.uppercased() : String(ch),
                        alternates: (alternates[ch] ?? []).map { caps ? $0.uppercased() : $0 })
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
        if needsGlobe { bottom.append(KeySpec(action: .globe, symbol: "globe", width: 1.1)) }
        bottom.append(KeySpec(action: .space, label: "", width: needsGlobe ? 3.8 : 4.9))
        bottom.append(KeySpec(action: .char("."), label: ".", alternates: ["?", "!", "'", "\"", "-", "…"]))
        if let returnLabel {
            bottom.append(KeySpec(action: .ret, label: returnLabel, width: 1.7))
        } else {
            bottom.append(KeySpec(action: .ret, symbol: "return.left", width: 1.7))
        }

        switch page {
        case .letters:
            return [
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
                chars(["_", "\\", "|", "~", "<", ">", "€", "£", "¥", "•"]),
                [KeySpec(action: .page(.numbers), label: "123", width: 1.5)]
                    + chars([".", ",", "?", "!", "'"]).map { var k = $0; k.width = 1.4; return k } + [backspace],
                bottom,
            ]
        }
    }
}
