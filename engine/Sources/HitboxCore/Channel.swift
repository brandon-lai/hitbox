import Foundation

/// One physical key press inside a word. Times are milliseconds on any monotonic clock.
public struct Keystroke: Sendable, Hashable {
    public var code: Code
    public var down: Double
    public var up: Double?

    public init(_ code: Code, down: Double = 0, up: Double? = nil) {
        self.code = code
        self.down = down
        self.up = up
    }

    public static func untimed(_ word: String) -> [Keystroke] {
        (Alphabet.codes(word) ?? []).enumerated().map { Keystroke($0.element, down: Double($0.offset) * 150) }
    }
}

/// Slip rates per keystroke and the timing thresholds that make a slip more likely.
public struct ChannelParams: Sendable, Codable, Equatable {
    public var pSubstitution = 0.012
    public var pExtraKey = 0.006
    public var pDroppedKey = 0.006
    public var pSwappedPair = 0.003
    /// Two adjacent keys whose presses start closer than this look like one fat-fingered press.
    /// Ordinary rollover (keys held at the same time but pressed ~100 ms apart) is not a slip.
    public var fatFingerGapMs = 25.0
    /// The same key again this fast looks like a bounce, not an intended double letter.
    public var doubleHitGapMs = 45.0
    public var timingBoost = 6.0
    public var crossHandSwapBoost = 2.0
    public var doubledLetterDropBoost = 3.0
    public var useTiming = true

    public init() {}
}

/// Your own slips, counted as "typed t, meant i". Stored as counts, never as text.
public struct ConfusionCounts: Sendable, Codable, Equatable {
    public var counts: [[UInt32]] = Array(repeating: Array(repeating: 0, count: Alphabet.size), count: Alphabet.size)
    public init() {}

    public mutating func record(typed: Code, meant: Code) {
        counts[Int(meant)][Int(typed)] &+= 1
    }

    public var total: Int { counts.reduce(0) { $0 + $1.reduce(0) { $0 + Int($1) } } }
}

extension ConfusionCounts {
    /// Always 27 × 27, whatever was saved: the channel model indexes every row and column.
    public init(from decoder: any Swift.Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init()
        guard let saved = try c.decodeIfPresent([[UInt32]].self, forKey: .counts) else { return }
        for i in 0..<min(saved.count, Alphabet.size) {
            for j in 0..<min(saved[i].count, Alphabet.size) { counts[i][j] = saved[i][j] }
        }
    }
}

/// log P(typed keys | intended word): the keyboard half of the noisy channel.
public struct ChannelModel: Sendable {
    public let layout: KeyboardLayout
    public var params: ChannelParams
    /// Per-intended-key substitution shares, personalised once enough of your own slips are counted.
    private var shares: [[Double]]
    private let logMatch: Double

    /// Pseudo-count weight of the geometric prior against personal counts.
    public static let priorWeight = 20.0

    public init(layout: KeyboardLayout = .macBookUS, params: ChannelParams = ChannelParams(), personal: ConfusionCounts? = nil) {
        self.layout = layout
        self.params = params
        var shares = layout.substitutionShare
        if let personal {
            for i in 0..<Alphabet.size {
                let row = personal.counts[i]
                // Only neighbours: the anchor rule holds even for learned slips.
                let n = layout.neighbors[i].reduce(0.0) { $0 + Double(row[Int($1)]) }
                guard n > 0 else { continue }
                for t in layout.neighbors[i] {
                    let prior = layout.substitutionShare[i][Int(t)]
                    shares[i][Int(t)] = (Self.priorWeight * prior + Double(row[Int(t)])) / (Self.priorWeight + n)
                }
            }
        }
        self.shares = shares
        let p = params
        self.logMatch = log(1 - p.pSubstitution - p.pExtraKey - p.pDroppedKey - p.pSwappedPair)
    }

    @inline(__always)
    public func logSubstitution(typed: Code, intended: Code) -> Double {
        let s = shares[Int(intended)][Int(typed)]
        return s > 0 ? log(params.pSubstitution * s) : -.infinity
    }

    public var logMatchProbability: Double { logMatch }

    @inline(__always)
    func gap(_ keys: [Keystroke], _ a: Int) -> Double {
        a > 0 ? keys[a].down - keys[a - 1].down : .infinity
    }

    /// The extra-key rule shared with candidate search: an extra key is a double hit of the
    /// previous key or a physical neighbour of the key before or after it. Anything else is not a slip.
    @inline(__always)
    public func extraKeyAllowed(_ keys: [Keystroke], _ a: Int) -> Bool {
        let c = keys[a].code
        if a > 0 && (keys[a - 1].code == c || layout.areNeighbors(keys[a - 1].code, c)) { return true }
        if a + 1 < keys.count && layout.areNeighbors(keys[a + 1].code, c) { return true }
        return false
    }

    func logExtraKey(_ keys: [Keystroke], _ a: Int) -> Double {
        guard extraKeyAllowed(keys, a) else { return -.infinity }
        let c = keys[a].code
        let g = gap(keys, a)
        var p = params.pExtraKey * 0.5
        if a > 0 && keys[a - 1].code == c {
            if params.useTiming && g < params.doubleHitGapMs { p *= params.timingBoost }
        } else if params.useTiming {
            let next = a + 1 < keys.count ? keys[a + 1].down - keys[a].down : .infinity
            if min(g, next) < params.fatFingerGapMs { p *= params.timingBoost }
        }
        return log(p)
    }

    func logDropped(intended: [Code], _ b: Int) -> Double {
        var p = params.pDroppedKey
        if b > 0 && intended[b - 1] == intended[b] { p *= params.doubledLetterDropBoost }
        return log(p)
    }

    func logSwapped(_ keys: [Keystroke], _ a: Int) -> Double {
        var p = params.pSwappedPair
        let x = keys[a].code, y = keys[a + 1].code
        if layout.isLeftHand[Int(x)] != layout.isLeftHand[Int(y)] { p *= params.crossHandSwapBoost }
        if params.useTiming && keys[a + 1].down - keys[a].down < params.fatFingerGapMs { p *= params.timingBoost }
        return log(p)
    }

    /// Viterbi alignment over match, neighbour substitution, extra key, dropped key and swapped pair.
    public func logLikelihood(typed keys: [Keystroke], intended: [Code]) -> Double {
        let m = keys.count, n = intended.count
        if m == 0 || n == 0 { return m == n ? 0 : -.infinity }
        let w = n + 1
        var dp = [Double](repeating: -.infinity, count: (m + 1) * w)
        dp[0] = 0
        for a in 0...m {
            for b in 0...n {
                let here = dp[a * w + b]
                if here == -.infinity { continue }
                if a < m && b < n {
                    let k = keys[a].code, i = intended[b]
                    let step = k == i ? logMatch : logSubstitution(typed: k, intended: i)
                    if step > -.infinity { relax(&dp, (a + 1) * w + b + 1, here + step) }
                    if a + 1 < m && b + 1 < n && k == intended[b + 1] && keys[a + 1].code == i && k != i {
                        relax(&dp, (a + 2) * w + b + 2, here + logSwapped(keys, a))
                    }
                }
                if a < m {
                    let step = logExtraKey(keys, a)
                    if step > -.infinity { relax(&dp, (a + 1) * w + b, here + step) }
                }
                if b < n { relax(&dp, a * w + b + 1, here + logDropped(intended: intended, b)) }
            }
        }
        return dp[m * w + n]
    }

    @inline(__always)
    private func relax(_ dp: inout [Double], _ i: Int, _ v: Double) {
        if v > dp[i] { dp[i] = v }
    }
}
