import Foundation

/// A small, seedable PRNG so every benchmark run is reproducible.
public struct SplitMix64: RandomNumberGenerator, Sendable {
    var state: UInt64
    public init(seed: UInt64) { state = seed }
    public mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
    public mutating func unit() -> Double { Double(next() >> 11) / Double(1 << 53) }
    public mutating func normal(_ mean: Double, _ sd: Double) -> Double {
        let u1 = max(unit(), 1e-12), u2 = unit()
        return mean + sd * (-2 * log(u1)).squareRoot() * cos(2 * .pi * u2)
    }
}

/// A sentence as fingers produced it, with no corrections, and the words that were meant.
public struct TypedSentence: Sendable {
    public var events: [KeyEvent]
    public var intended: [String]
    public var typed: [String]
    /// Keys per word that were slips (what a typist would later backspace over).
    public var slipKeys: [Int]

    public init(events: [KeyEvent], intended: [String], typed: [String], slipKeys: [Int]) {
        self.events = events
        self.intended = intended
        self.typed = typed
        self.slipKeys = slipKeys
    }
}

/// Generates slips for the synthetic tuning set. Rates follow the error mix reported for physical
/// keyboards (substitutions most common, then extra and dropped keys, then swapped pairs). It also
/// makes some slips the decoder can never fix (a distant key), so a perfect score is impossible.
public struct SlipSimulator {
    public var layout = KeyboardLayout.macBookUS
    public var substitution = 0.010
    public var extraKey = 0.005
    public var droppedKey = 0.005
    public var swappedPair = 0.003
    // Calibrated on the Aalto dev split: about one slip in seven is out of anchor reach.
    public var distantKey = 0.004
    public var interKeyMean = 165.0
    public var interKeySD = 55.0
    var rng: SplitMix64

    public init(seed: UInt64) { rng = SplitMix64(seed: seed) }

    mutating func pickNeighbor(of c: Code) -> Code {
        let shares = layout.substitutionShare[Int(c)]
        var r = rng.unit()
        for n in layout.neighbors[Int(c)] {
            r -= shares[Int(n)]
            if r <= 0 { return n }
        }
        return layout.neighbors[Int(c)].last ?? c
    }

    mutating func gap() -> Double { max(35, rng.normal(interKeyMean, interKeySD)) }

    public mutating func type(_ sentence: String) -> TypedSentence {
        var events: [KeyEvent] = []
        var intended: [String] = [], typed: [String] = [], slipKeys: [Int] = []
        var t = 0.0
        var curIntended = "", curTyped = "", curSlips = 0

        func emit(_ ch: Character, at time: Double) {
            events.append(KeyEvent(keyCode: 0, text: String(ch), time: time, shift: ch.isUppercase))
        }
        func flushWord() {
            if !curIntended.isEmpty || !curTyped.isEmpty {
                intended.append(curIntended); typed.append(curTyped); slipKeys.append(curSlips)
            }
            curIntended = ""; curTyped = ""; curSlips = 0
        }

        let chars = Array(sentence)
        var i = 0
        while i < chars.count {
            let ch = chars[i]
            guard let code = Alphabet.code(ch) else {
                flushWord()
                t += gap(); emit(ch, at: t)
                i += 1
                continue
            }
            let upper = ch.isUppercase
            func render(_ c: Code) -> Character {
                let s = String(Alphabet.scalar(c))
                return Character(upper ? s.uppercased() : s)
            }
            curIntended.append(Character(String(Alphabet.scalar(code))))
            let r = rng.unit()
            var acc = substitution
            t += gap()
            if r < acc, !layout.neighbors[Int(code)].isEmpty {
                let n = pickNeighbor(of: code)
                emit(render(n), at: t); curTyped.append(Character(String(Alphabet.scalar(n)))); curSlips += 1
                i += 1; continue
            }
            acc += extraKey
            if r < acc {
                emit(ch, at: t); curTyped.append(Character(String(Alphabet.scalar(code))))
                // Half bounce the same key, half graze a neighbour; both land almost at once.
                let extra: Code = rng.unit() < 0.45 ? code : pickNeighbor(of: code)
                t += extra == code ? 15 + 25 * rng.unit() : 3 + 15 * rng.unit()
                emit(render(extra), at: t); curTyped.append(Character(String(Alphabet.scalar(extra)))); curSlips += 1
                i += 1; continue
            }
            acc += droppedKey
            if r < acc {
                curSlips += 1
                t -= gap() * 0.5
                i += 1; continue
            }
            acc += swappedPair
            if r < acc, i + 1 < chars.count, let next = Alphabet.code(chars[i + 1]), next != code {
                curIntended.append(Character(String(Alphabet.scalar(next))))
                emit(chars[i + 1], at: t); curTyped.append(Character(String(Alphabet.scalar(next))))
                t += 8 + 30 * rng.unit()
                emit(ch, at: t); curTyped.append(Character(String(Alphabet.scalar(code)))); curSlips += 2
                i += 2; continue
            }
            acc += distantKey
            if r < acc {
                var far = Code(rng.next() % 26)
                while far == code || layout.areNeighbors(far, code) { far = Code(rng.next() % 26) }
                emit(render(far), at: t); curTyped.append(Character(String(Alphabet.scalar(far)))); curSlips += 1
                i += 1; continue
            }
            emit(ch, at: t); curTyped.append(Character(String(Alphabet.scalar(code))))
            i += 1
        }
        flushWord()
        // Keep only alphabetic word tokens, as the decoder sees them.
        var keepI: [String] = [], keepT: [String] = [], keepS: [Int] = []
        for (k, w) in intended.enumerated() where !w.isEmpty {
            keepI.append(w); keepT.append(typed[k]); keepS.append(slipKeys[k])
        }
        return TypedSentence(events: events, intended: keepI, typed: keepT, slipKeys: keepS)
    }
}
