import Foundation

/// Every threshold the benchmark tunes. Margins are in nats (natural log units).
public struct DecoderConfig: Sendable, Codable, Equatable {
    /// λ in argmax P(K|I)·P(I)^λ.
    public var lambda = 1.0
    public var wordEndMargin = 3.0
    /// The best candidate must also hold this share of the probability among all candidates and what you typed.
    public var minPosterior = 0.85
    public var keystrokeLambda = 1.0
    public var keystrokeMargin = 5.0
    /// Keystroke mode only swaps when what you typed leaves almost no word open under the prefix.
    public var keystrokeDeadPrefix = 0.002
    public var maxEdits = 2
    /// Words this short get one edit at most: "fo" could be many things.
    public var shortWordLength = 4
    public var minWordLength = 2
    /// Share of running text that is outside the vocabulary (names, slang, rare words).
    public var oovLogMass = log(0.03)
    /// Real-word errors ("form" for "from") are the riskiest fixes; off unless the benchmark earns them.
    public var fixRealWords = false
    public var realWordMargin = 8.0
    /// A word is only ever *changed into* a real dictionary word, or one this common in the corpus.
    public var minTargetCount: UInt32 = 5
    public var unlistedTargetCount: UInt32 = 50
    /// Log score of "you meant something this decoder can't reach" (a distant key, a thinko),
    /// per key typed. It sits in the posterior, so a rare candidate needs stronger evidence.
    /// `DecoderConfig.off` turns it off.
    public var unexplainedLogScore = DecoderConfig.off
    /// Per-key rate of hitting a key that isn't a neighbour. The words only such a slip could explain
    /// ("food" for "pood") compete with every fix, so a fix only goes through when they're unlikely.
    /// `DecoderConfig.off` turns it off.
    public var distantLogRate = DecoderConfig.off
    /// A fix that needs two slips to explain must clear this much more.
    public var twoEditExtraMargin = 0.0
    /// A capitalised word mid-sentence is probably a name.
    public var capitalizedExtraMargin = 3.0
    /// Each time you undo a fix, that fix needs this much more evidence next time.
    public var revertPenalty = 4.0
    public var useWordModel = true
    public var useCharModel = true
    public var wordEndEnabled = true
    public var keystrokeEnabled = false

    /// "Off" for a log score: finite, so a config always survives JSON.
    public static let off = -1e9

    public init() {}
}

/// A last check before any word is changed: is what you typed a real word after all?
/// The app and the CLI back this with Apple's spell checker, which also knows your learned words.
public protocol WordValidator: Sendable {
    func isValid(_ word: String) -> Bool
}

/// Context the decoder needs for one word.
public struct WordContext: Sendable {
    /// Previous word id, or `WordModel.sentenceStart`, or nil when it was outside the vocabulary.
    public var previous: Int32?
    /// The last few symbols before this word (alphabet codes and `CharModel.space`).
    public var left: [Code]
    /// The word is capitalised but not at the start of a sentence.
    public var capitalizedMidSentence: Bool
    /// The word exactly as typed, case included, for the validator.
    public var typedText: String?

    public init(previous: Int32? = WordModel.sentenceStart, left: [Code] = [CharModel.space], capitalizedMidSentence: Bool = false, typedText: String? = nil) {
        self.previous = previous
        self.left = left
        self.capitalizedMidSentence = capitalizedMidSentence
        self.typedText = typedText
    }
}

public struct WordFix: Sendable, Equatable {
    public let word: [Code]
    public let id: Int32
    public let margin: Double
    public let posterior: Double
}

public enum KeyDecision: Sendable, Equatable {
    case keep
    case swap(Code)
    case drop
}

/// What the decoder knows about you: words that are yours, fixes you undid, and the session's locked words.
public protocol PersonalView {
    func isYourWord(_ hash: UInt64) -> Bool
    func reverts(of typed: UInt64, to fix: UInt64) -> Int
}

public struct NoPersonal: PersonalView {
    public init() {}
    public func isYourWord(_ hash: UInt64) -> Bool { false }
    public func reverts(of typed: UInt64, to fix: UInt64) -> Int { 0 }
}

/// Stable 64-bit FNV-1a over codes. Personal data is stored under salted versions of these, never as text.
@inline(__always)
public func wordHash(_ codes: some Sequence<Code>, salt: UInt64 = 0) -> UInt64 {
    var h: UInt64 = 0xcbf29ce484222325 ^ salt
    for c in codes { h = (h ^ UInt64(c) &+ 1) &* 0x100000001b3 }
    return h
}

/// A set of valid words that are never "fixed", stored as hashes.
public struct ProtectedWords: Sendable {
    public private(set) var hashes: Set<UInt64> = []
    public init() {}

    public init(contentsOf url: URL, minimumLength: Int = 3) {
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return }
        for line in text.split(whereSeparator: \.isNewline) where line.count >= minimumLength {
            if let codes = Alphabet.codes(String(line)) { hashes.insert(wordHash(codes)) }
        }
    }

    public mutating func insert(_ codes: [Code]) { hashes.insert(wordHash(codes)) }
    public func contains(_ codes: [Code]) -> Bool { hashes.contains(wordHash(codes)) }
    public var count: Int { hashes.count }
}

public struct Decoder: Sendable {
    public let words: WordModel
    public let chars: CharModel?
    public var protected: ProtectedWords
    public var config: DecoderConfig
    public var channel: ChannelModel
    public var validator: (any WordValidator)?
    /// Which vocabulary words a fix may produce (corpus noise and rarities are never targets).
    public let fixTargets: [Bool]

    public init(words: WordModel, chars: CharModel?, protected: ProtectedWords = ProtectedWords(),
                config: DecoderConfig = DecoderConfig(), channel: ChannelModel = ChannelModel()) {
        self.words = words
        self.chars = chars
        self.protected = protected
        self.config = config
        self.channel = channel
        var targets = [Bool](repeating: false, count: words.words.count)
        let hasList = words.listed.count == words.words.count
        for id in 1..<words.words.count {
            let w = words.words[id], n = words.unigram[id]
            if w.count == 1 && w != [0] && w != [8] { continue }   // only "a" and "i" stand alone
            guard n >= config.minTargetCount else { continue }
            let listed = hasList ? words.listed[id] == 1 : protected.contains(w)
            targets[id] = listed || n >= config.unlistedTargetCount
        }
        fixTargets = targets
    }

    // MARK: Candidate search

    /// Vocabulary words reachable from the typed keys with at most `maxEdits` slips, using only the
    /// operations the channel allows: neighbour swaps, extra keys beside a neighbour or doubled, dropped
    /// keys and swapped pairs.
    public func candidates(_ keys: [Keystroke], maxEdits: Int) -> [(id: Int32, edits: Int)] {
        let m = keys.count
        guard m > 0 else { return [] }
        let inf = 1_000
        let stride = m + 1
        let maxDepth = m + maxEdits
        var rows = [Int](repeating: inf, count: stride * (maxDepth + 1))
        var path = [Code](repeating: 0, count: maxDepth + 1)
        var extra = [Bool](repeating: false, count: m)
        for a in 0..<m { extra[a] = channel.extraKeyAllowed(keys, a) }
        rows[0] = 0
        for a in 1...m { rows[a] = extra[a - 1] ? min(inf, rows[a - 1] + 1) : inf }
        let typed = keys.map(\.code)
        let trie = words.trie
        let layout = channel.layout
        var out: [(Int32, Int)] = []

        func visit(_ node: Int, _ depth: Int) {
            let first = Int(trie.firstChild[node])
            for k in first..<(first + Int(trie.childCount[node])) {
                let c = trie.code[k]
                let d = depth + 1
                path[d - 1] = c
                let cur = d * stride, prev = (d - 1) * stride
                rows[cur] = rows[prev] + 1
                var rowMin = rows[cur]
                for a in 1...m {
                    var best = rows[prev + a] + 1
                    if extra[a - 1] { best = min(best, rows[cur + a - 1] + 1) }
                    let t = typed[a - 1]
                    let sub = t == c ? 0 : (layout.areNeighbors(t, c) ? 1 : inf)
                    best = min(best, rows[prev + a - 1] + sub)
                    if a >= 2 && d >= 2 && t == path[d - 2] && typed[a - 2] == c && t != c {
                        best = min(best, rows[(d - 2) * stride + a - 2] + 1)
                    }
                    rows[cur + a] = best
                    rowMin = min(rowMin, best)
                }
                let id = trie.wordId[k]
                if id > 0 && rows[cur + m] <= maxEdits { out.append((id, rows[cur + m])) }
                if rowMin <= maxEdits && d < maxDepth { visit(k, d) }
            }
        }
        visit(0, 0)
        return out
    }

    // MARK: Scoring

    /// Listed in Apple's dictionary when the model was built (or, without that list, a fix target).
    public func isRealWord(_ id: Int32) -> Bool {
        words.listed.count == words.words.count ? words.listed[Int(id)] == 1 && words.unigram[Int(id)] >= config.minTargetCount : fixTargets[Int(id)]
    }

    func charScore(_ codes: [Code], context: WordContext) -> Double {
        if config.useCharModel, let chars { return chars.logProbability(word: codes, after: context.left) }
        return Double(codes.count + 1) * log(1.0 / Double(CharModel.symbols))
    }

    /// log P(word | context). With the word model, words outside the vocabulary share a small
    /// out-of-vocabulary mass, spread by how word-like the character model finds them.
    public func languageScore(id: Int32?, codes: [Code], context: WordContext) -> Double {
        guard config.useWordModel else { return charScore(codes, context: context) }
        if let id { return words.logProbability(id, after: context.previous ?? -1) }
        return config.oovLogMass + charScore(codes, context: context)
    }

    /// The word-end pass. Returns a fix only when the best candidate beats what you typed by the margin
    /// and holds most of the probability.
    public func decodeWord(_ keys: [Keystroke], context: WordContext, personal: some PersonalView = NoPersonal(), salt: UInt64 = 0) -> WordFix? {
        guard config.wordEndEnabled, keys.count >= config.minWordLength else { return nil }
        let typed = keys.map(\.code)
        guard typed.allSatisfy({ $0 < Code(Alphabet.size) }) else { return nil }
        let typedHash = wordHash(typed, salt: salt)
        if personal.isYourWord(typedHash) || protected.contains(typed) { return nil }
        let typedId = words.id(of: typed)
        // Only a real word is protected: in Apple's dictionary (or common in the corpus), not merely
        // seen in it. "th", "dont" and "het" are all in the corpus.
        let realWord = typedId.map { isRealWord($0) } ?? false
        if realWord && !config.fixRealWords { return nil }

        let maxEdits = typed.count <= config.shortWordLength ? min(1, config.maxEdits) : config.maxEdits
        let found = candidates(keys, maxEdits: maxEdits)
        guard !found.isEmpty else { return nil }

        let typedScore = channel.logLikelihood(typed: keys, intended: typed) + config.lambda * languageScore(id: typedId, codes: typed, context: context)
        var bestId: Int32 = -1, bestScore = -Double.infinity, bestEdits = 0
        var scores: [Double] = [typedScore]
        for (id, edits) in found where id != typedId && fixTargets[Int(id)] {
            let codes = words.words[Int(id)]
            let s = channel.logLikelihood(typed: keys, intended: codes) + config.lambda * languageScore(id: id, codes: codes, context: context)
            scores.append(s)
            if s > bestScore { bestScore = s; bestId = id; bestEdits = edits }
        }
        guard bestId > 0 else { return nil }
        if config.unexplainedLogScore > DecoderConfig.off {
            scores.append(config.unexplainedLogScore + log(Double(typed.count)))
        }
        if config.distantLogRate > DecoderConfig.off, let distant = distantScore(keys, context: context) {
            scores.append(distant)
        }
        let top = scores.max()!
        let posterior = exp(bestScore - top) / scores.reduce(0) { $0 + exp($1 - top) }
        var margin = config.wordEndMargin
        if realWord { margin = max(margin, config.realWordMargin) }
        if context.capitalizedMidSentence { margin += config.capitalizedExtraMargin }
        if bestEdits >= 2 { margin += config.twoEditExtraMargin }
        let best = words.words[Int(bestId)]
        margin += config.revertPenalty * Double(personal.reverts(of: typedHash, to: wordHash(best, salt: salt)))
        guard bestScore - typedScore >= margin, posterior >= config.minPosterior else { return nil }
        if !realWord, let validator, validator.isValid(context.typedText ?? Alphabet.string(typed)) { return nil }
        return WordFix(word: best, id: bestId, margin: bestScore - typedScore, posterior: posterior)
    }

    /// The single most likely reading of the keys, with no confidence thresholds: what you typed or a
    /// candidate. Keystroke mode uses it to check that its swaps add up to the word you meant.
    public func bestExplanation(_ keys: [Keystroke], context: WordContext) -> [Code] {
        let typed = keys.map(\.code)
        guard typed.allSatisfy({ $0 < Code(Alphabet.size) }) else { return typed }
        let typedId = words.id(of: typed)
        var best = typed
        var bestScore = channel.logLikelihood(typed: keys, intended: typed) + config.lambda * languageScore(id: typedId, codes: typed, context: context)
        let maxEdits = typed.count <= config.shortWordLength ? min(1, config.maxEdits) : config.maxEdits
        for (id, _) in candidates(keys, maxEdits: maxEdits) where id != typedId && fixTargets[Int(id)] {
            let codes = words.words[Int(id)]
            let s = channel.logLikelihood(typed: keys, intended: codes) + config.lambda * languageScore(id: id, codes: codes, context: context)
            if s > bestScore { bestScore = s; best = codes }
        }
        return best
    }

    /// log Σ score of the words one distant (non-neighbour) key away from what was typed: the readings
    /// the anchor rule will never offer as a fix, but which still might be what you meant.
    public func distantScore(_ keys: [Keystroke], context: WordContext) -> Double? {
        let typed = keys.map(\.code)
        let layout = channel.layout
        let rest = Double(typed.count - 1) * channel.logMatchProbability + config.distantLogRate
        var best = -Double.infinity
        var terms: [Double] = []
        var w = typed
        for i in 0..<typed.count {
            let t = typed[i]
            for c in 0..<Code(26) where c != t && !layout.areNeighbors(c, t) {
                w[i] = c
                if let id = words.id(of: w), fixTargets[Int(id)] {
                    let s = rest + config.lambda * languageScore(id: id, codes: w, context: context)
                    terms.append(s)
                    best = max(best, s)
                }
            }
            w[i] = t
        }
        guard !terms.isEmpty else { return nil }
        return best + log(terms.reduce(0) { $0 + exp($1 - best) })
    }

    // MARK: Keystroke mode

    /// P(next letter) under the prefix: vocabulary mass blended with the character model.
    public func nextLetterProbabilities(shownPrefix: [Code], left: [Code]) -> [Double] {
        var p = [Double](repeating: 0, count: Alphabet.size)
        var wordShare = 0.0
        if config.useWordModel, let node = words.trie.node(for: shownPrefix), words.trie.mass[node] > 0 {
            let total = Double(words.trie.mass[node])
            for c in 0..<Alphabet.size {
                if let k = words.trie.child(node, Code(c)) { p[c] = Double(words.trie.mass[k]) / total }
            }
            wordShare = config.useCharModel && chars != nil ? 0.7 : 1
        }
        if config.useCharModel, let chars, wordShare < 1 {
            let d = chars.distribution(context: left + shownPrefix)
            let letters = d.prefix(Alphabet.size).reduce(0, +)
            for c in 0..<Alphabet.size { p[c] = wordShare * p[c] + (1 - wordShare) * d[c] / max(letters, 1e-12) }
        }
        return p
    }

    /// Decide one letter as it is typed. `prefix` holds the word's physical keys so far,
    /// `shownPrefix` what is on screen after any earlier swaps.
    public func decodeKey(prefix: [Keystroke], shownPrefix: [Code], key: Keystroke, left: [Code],
                          personal: some PersonalView = NoPersonal(), salt: UInt64 = 0) -> KeyDecision {
        guard config.keystrokeEnabled, !shownPrefix.isEmpty else { return .keep }
        let t = key.code
        let trie = words.trie
        let node = config.useWordModel ? trie.node(for: shownPrefix) : nil
        let prefixHash = wordHash(shownPrefix + [t], salt: salt)
        if personal.isYourWord(wordHash(shownPrefix, salt: salt)) { return .keep }

        if config.useWordModel {
            // Without a live word under the prefix there is nothing safe to steer towards.
            guard let node, trie.mass[node] > 0 else { return .keep }
            let total = Double(trie.mass[node])
            let typedShare = trie.child(node, t).map { Double(trie.mass[$0]) / total } ?? 0
            if typedShare >= config.keystrokeDeadPrefix { return .keep }
            if channel.params.useTiming, let last = prefix.last, last.code == t, key.down - last.down < channel.params.doubleHitGapMs,
               personal.reverts(of: prefixHash, to: wordHash(shownPrefix, salt: salt)) == 0 {
                return .drop
            }
        }

        let p = nextLetterProbabilities(shownPrefix: shownPrefix, left: left)
        // The character model alone can't prove a prefix dead, so it asks for a much rarer letter.
        if !config.useWordModel && p[Int(t)] >= 0.01 { return .keep }
        let keepScore = channel.logMatchProbability + config.keystrokeLambda * log(max(p[Int(t)], 1e-12))
        var best: Code = t, bestScore = keepScore
        for c in channel.layout.neighbors[Int(t)] {
            let s = channel.logSubstitution(typed: t, intended: c) + config.keystrokeLambda * log(max(p[Int(c)], 1e-12))
            if s > bestScore { bestScore = s; best = c }
        }
        guard best != t else { return .keep }
        let margin = config.keystrokeMargin + config.revertPenalty * Double(personal.reverts(of: prefixHash, to: wordHash(shownPrefix + [best], salt: salt)))
        return bestScore - keepScore >= margin ? .swap(best) : .keep
    }
}
