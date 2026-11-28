import Foundation

/// The decoder's alphabet: `a`–`z` are 0–25 and the apostrophe is 26. Everything else ends a word.
public typealias Code = UInt8

public enum Alphabet {
    public static let size = 27
    public static let apostrophe: Code = 26

    @inline(__always)
    public static func code(_ scalar: Unicode.Scalar) -> Code? {
        let v = scalar.value
        if v >= 97 && v <= 122 { return Code(v - 97) }
        if v >= 65 && v <= 90 { return Code(v - 65) }
        if v == 39 || v == 0x2019 { return apostrophe }
        return nil
    }

    @inline(__always)
    public static func code(_ c: Character) -> Code? {
        guard let s = c.unicodeScalars.first, c.unicodeScalars.count == 1 else { return nil }
        return code(s)
    }

    @inline(__always)
    public static func scalar(_ code: Code) -> Unicode.Scalar {
        code == apostrophe ? "'" : Unicode.Scalar(UInt8(97) + code)
    }

    public static func string(_ codes: some Sequence<Code>) -> String {
        var s = String.UnicodeScalarView()
        for c in codes { s.append(scalar(c)) }
        return String(s)
    }

    /// Lowercased codes for a word, or nil if it has anything outside the alphabet.
    public static func codes(_ word: String) -> [Code]? {
        var out: [Code] = []
        out.reserveCapacity(word.utf8.count)
        for s in word.unicodeScalars {
            guard let c = code(s) else { return nil }
            out.append(c)
        }
        return out
    }
}

/// MacBook built-in US ANSI geometry. Units are key pitches; rows are 1 apart, staggered like the real board.
public struct KeyboardLayout: Sendable {
    public let name: String
    /// Key centres, indexed by code.
    public let centers: [SIMD2<Double>]
    /// Physical neighbours of each key (the anchor rule: nothing farther is ever substituted).
    public let neighbors: [[Code]]
    /// P(typed = t | intended = i, a substitution happened), normalised over i's neighbours.
    public let substitutionShare: [[Double]]
    public let isLeftHand: [Bool]
    /// macOS virtual keycodes, so a swapped key can be re-emitted as the key it should have been.
    public let virtualKeycodes: [UInt16]

    public static let neighborRadius = 1.25
    public static let sigma = 0.5

    public static let macBookUS: KeyboardLayout = {
        var centers = [SIMD2<Double>](repeating: .zero, count: Alphabet.size)
        func row(_ letters: String, x0: Double, y: Double) {
            for (i, ch) in letters.enumerated() {
                if let c = Alphabet.code(ch) { centers[Int(c)] = SIMD2(x0 + Double(i), y) }
            }
        }
        row("qwertyuiop", x0: 2.0, y: 1)
        row("asdfghjkl", x0: 2.25, y: 2)
        row("zxcvbnm", x0: 2.75, y: 3)
        centers[Int(Alphabet.apostrophe)] = SIMD2(12.25, 2)   // right of `;` (11.25)

        let left = Set("qwertasdfgzxcvb")
        var isLeft = [Bool](repeating: false, count: Alphabet.size)
        for ch in left { if let c = Alphabet.code(ch) { isLeft[Int(c)] = true } }

        // kVK_ANSI_* values.
        let kc: [Character: UInt16] = [
            "a": 0x00, "s": 0x01, "d": 0x02, "f": 0x03, "h": 0x04, "g": 0x05, "z": 0x06, "x": 0x07,
            "c": 0x08, "v": 0x09, "b": 0x0B, "q": 0x0C, "w": 0x0D, "e": 0x0E, "r": 0x0F, "y": 0x10,
            "t": 0x11, "o": 0x1F, "u": 0x20, "i": 0x22, "p": 0x23, "l": 0x25, "j": 0x26, "'": 0x27,
            "k": 0x28, "n": 0x2D, "m": 0x2E
        ]
        var keycodes = [UInt16](repeating: 0, count: Alphabet.size)
        for (ch, k) in kc { if let c = Alphabet.code(ch) { keycodes[Int(c)] = k } }

        var neighbors = [[Code]](repeating: [], count: Alphabet.size)
        var shares = [[Double]](repeating: [Double](repeating: 0, count: Alphabet.size), count: Alphabet.size)
        for i in 0..<Alphabet.size {
            var weights: [(Code, Double)] = []
            for t in 0..<Alphabet.size where t != i {
                let d = centers[i] - centers[t]
                let dist = (d * d).sum().squareRoot()
                if dist <= neighborRadius {
                    weights.append((Code(t), exp(-(dist * dist) / (2 * sigma * sigma))))
                }
            }
            let total = weights.reduce(0) { $0 + $1.1 }
            neighbors[i] = weights.map(\.0)
            for (t, w) in weights { shares[i][Int(t)] = w / total }
        }
        return KeyboardLayout(name: "MacBook US (ANSI)", centers: centers, neighbors: neighbors,
                              substitutionShare: shares, isLeftHand: isLeft, virtualKeycodes: keycodes)
    }()

    @inline(__always)
    public func areNeighbors(_ a: Code, _ b: Code) -> Bool {
        substitutionShare[Int(a)][Int(b)] > 0
    }

    public func distance(_ a: Code, _ b: Code) -> Double {
        let d = centers[Int(a)] - centers[Int(b)]
        return (d * d).sum().squareRoot()
    }

    public func code(forVirtualKeycode k: UInt16) -> Code? {
        virtualKeycodes.firstIndex(of: k).map { Code($0) }
    }
}
