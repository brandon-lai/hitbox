import Foundation

// MARK: - Binary I/O

struct BinaryWriter {
    var data = Data()

    mutating func write<T: FixedWidthInteger>(_ v: T) {
        withUnsafeBytes(of: v.littleEndian) { data.append(contentsOf: $0) }
    }

    mutating func write(_ v: Double) { write(v.bitPattern) }

    mutating func write<T: FixedWidthInteger>(array: [T]) {
        write(UInt64(array.count))
        array.withUnsafeBytes { data.append(contentsOf: $0) }
    }
}

struct BinaryReader {
    let data: Data
    var offset = 0

    enum Failure: Error { case truncated, badMagic(String) }

    mutating func read<T: FixedWidthInteger>(_: T.Type) throws -> T {
        let size = MemoryLayout<T>.size
        guard offset + size <= data.count else { throw Failure.truncated }
        var v: T = 0
        withUnsafeMutableBytes(of: &v) { dst in
            data.copyBytes(to: dst.bindMemory(to: UInt8.self), from: (data.startIndex + offset)..<(data.startIndex + offset + size))
        }
        offset += size
        return T(littleEndian: v)
    }

    mutating func readDouble() throws -> Double { Double(bitPattern: try read(UInt64.self)) }

    mutating func readArray<T: FixedWidthInteger>(_: T.Type) throws -> [T] {
        let count = Int(try read(UInt64.self))
        let bytes = count * MemoryLayout<T>.stride
        guard offset + bytes <= data.count else { throw Failure.truncated }
        var out = [T](repeating: 0, count: count)
        out.withUnsafeMutableBytes { dst in
            data.copyBytes(to: dst.bindMemory(to: UInt8.self), from: (data.startIndex + offset)..<(data.startIndex + offset + bytes))
        }
        offset += bytes
        return out
    }

    mutating func expect(magic: String) throws {
        for b in magic.utf8 where try read(UInt8.self) != b { throw Failure.badMagic(magic) }
    }
}

// MARK: - Trie

/// The vocabulary as a flat trie: candidate search walks it, and keystroke mode reads how much
/// probability mass sits under a prefix.
public struct Trie: Sendable {
    public let code: [Code]
    public let firstChild: [Int32]
    public let childCount: [UInt8]
    public let wordId: [Int32]
    public let mass: [Float]

    public init(words: [[Code]], probability: (Int) -> Double) {
        final class Node { var children: [Code: Node] = [:]; var word: Int32 = -1 }
        let root = Node()
        for (id, w) in words.enumerated() where !w.isEmpty {
            var n = root
            for c in w {
                if let next = n.children[c] { n = next } else { let next = Node(); n.children[c] = next; n = next }
            }
            n.word = Int32(id)
        }
        var code: [Code] = [0], first: [Int32] = [0], count: [UInt8] = [0], word: [Int32] = [-1]
        var queue: [Node] = [root]
        var head = 0
        while head < queue.count {
            let n = queue[head]
            let kids = n.children.sorted { $0.key < $1.key }
            first[head] = Int32(queue.count)
            count[head] = UInt8(kids.count)
            for (c, k) in kids {
                queue.append(k)
                code.append(c); first.append(0); count.append(0); word.append(k.word)
            }
            head += 1
        }
        var mass = [Float](repeating: 0, count: queue.count)
        for i in stride(from: queue.count - 1, through: 0, by: -1) {
            var m = word[i] >= 0 ? Float(probability(Int(word[i]))) : 0
            let f = Int(first[i])
            for k in f..<(f + Int(count[i])) { m += mass[k] }
            mass[i] = m
        }
        self.code = code; firstChild = first; childCount = count; wordId = word; self.mass = mass
    }

    @inline(__always)
    public func child(_ node: Int, _ c: Code) -> Int? {
        let f = Int(firstChild[node])
        for k in f..<(f + Int(childCount[node])) where code[k] == c { return k }
        return nil
    }

    public func node(for prefix: some Sequence<Code>) -> Int? {
        var n = 0
        for c in prefix { guard let next = child(n, c) else { return nil }; n = next }
        return n
    }

    public var nodeCount: Int { code.count }
}

// MARK: - Word model

/// Word frequencies and word pairs with interpolated Kneser–Ney smoothing. Id 0 is the sentence start.
public final class WordModel: Sendable {
    public let words: [[Code]]
    public let unigram: [UInt32]
    let continuation: [UInt32]
    let totalContinuation: Double
    let contextTotal: [UInt32]
    let contextFollowers: [UInt32]
    let bigramKeys: [UInt64]
    let bigramCounts: [UInt32]
    /// 1 where Apple's spell checker accepts the word (checked once, when the model is built).
    public let listed: [UInt8]
    public let trie: Trie
    public let totalTokens: Double
    public static let discount = 0.75
    public static let sentenceStart: Int32 = 0

    init(words: [[Code]], unigram: [UInt32], continuation: [UInt32], contextTotal: [UInt32],
         contextFollowers: [UInt32], bigramKeys: [UInt64], bigramCounts: [UInt32], listed: [UInt8] = []) {
        self.listed = listed
        self.words = words
        self.unigram = unigram
        self.continuation = continuation
        self.contextTotal = contextTotal
        self.contextFollowers = contextFollowers
        self.bigramKeys = bigramKeys
        self.bigramCounts = bigramCounts
        self.totalContinuation = Double(continuation.reduce(0) { $0 + UInt64($1) })
        let total = Double(unigram.dropFirst().reduce(0) { $0 + UInt64($1) })
        self.totalTokens = total
        self.trie = Trie(words: words) { Double(unigram[$0]) / total }
    }

    public var vocabularySize: Int { words.count - 1 }

    public func id(of word: [Code]) -> Int32? {
        guard let n = trie.node(for: word) else { return nil }
        let id = trie.wordId[n]
        return id > 0 ? id : nil
    }

    public func string(_ id: Int32) -> String { Alphabet.string(words[Int(id)]) }

    public static func make(words: [[Code]], unigram: [UInt32], continuation: [UInt32], contextTotal: [UInt32],
                            contextFollowers: [UInt32], bigramKeys: [UInt64], bigramCounts: [UInt32], listed: [UInt8]) -> WordModel {
        WordModel(words: words, unigram: unigram, continuation: continuation, contextTotal: contextTotal,
                  contextFollowers: contextFollowers, bigramKeys: bigramKeys, bigramCounts: bigramCounts, listed: listed)
    }

    public var continuationCounts: [UInt32] { continuation }
    public var contextTotals: [UInt32] { contextTotal }
    public var contextFollowerCounts: [UInt32] { contextFollowers }
    public var bigramKeysForExport: [UInt64] { bigramKeys }
    public var bigramCountsForExport: [UInt32] { bigramCounts }

    public func withListed(_ flags: [UInt8]) -> WordModel {
        WordModel(words: words, unigram: unigram, continuation: continuation, contextTotal: contextTotal,
                  contextFollowers: contextFollowers, bigramKeys: bigramKeys, bigramCounts: bigramCounts, listed: flags)
    }

    @inline(__always)
    func bigramCount(_ v: Int32, _ w: Int32) -> UInt32 {
        let key = UInt64(UInt32(v)) << 32 | UInt64(UInt32(w))
        var lo = 0, hi = bigramKeys.count
        while lo < hi {
            let mid = (lo + hi) >> 1
            if bigramKeys[mid] < key { lo = mid + 1 } else { hi = mid }
        }
        return lo < bigramKeys.count && bigramKeys[lo] == key ? bigramCounts[lo] : 0
    }

    /// Continuation probability: how many different words precede w, smoothed so nothing is zero.
    @inline(__always)
    public func continuationProbability(_ w: Int32) -> Double {
        (Double(continuation[Int(w)]) + 0.5) / (totalContinuation + 0.5 * Double(words.count))
    }

    /// log P(w | v) with interpolated Kneser–Ney.
    /// A negative `v` means the previous word is unknown, so only the continuation term applies.
    public func logProbability(_ w: Int32, after v: Int32) -> Double {
        let pc = continuationProbability(w)
        guard v >= 0 else { return log(pc) }
        let cv = Double(contextTotal[Int(v)])
        guard cv > 0 else { return log(pc) }
        let cvw = Double(bigramCount(v, w))
        let lambda = Self.discount * Double(contextFollowers[Int(v)]) / cv
        return log(max(cvw - Self.discount, 0) / cv + lambda * pc)
    }

    public func logUnigram(_ w: Int32) -> Double { log(Double(unigram[Int(w)]) / totalTokens) }

    // MARK: Serialisation

    public func write(to url: URL) throws {
        var w = BinaryWriter()
        for b in "HBXW".utf8 { w.write(b) }
        w.write(UInt32(2))
        var offsets: [UInt32] = [0]
        var bytes: [UInt8] = []
        for word in words { bytes.append(contentsOf: word); offsets.append(UInt32(bytes.count)) }
        w.write(array: offsets); w.write(array: bytes)
        w.write(array: unigram); w.write(array: continuation)
        w.write(array: contextTotal); w.write(array: contextFollowers)
        w.write(array: bigramKeys); w.write(array: bigramCounts)
        w.write(array: listed)
        try w.data.write(to: url)
    }

    public static func load(from url: URL) throws -> WordModel {
        var r = BinaryReader(data: try Data(contentsOf: url, options: .mappedIfSafe))
        try r.expect(magic: "HBXW")
        let version = try r.read(UInt32.self)
        let offsets = try r.readArray(UInt32.self), bytes = try r.readArray(UInt8.self)
        var words: [[Code]] = []
        words.reserveCapacity(offsets.count - 1)
        for i in 0..<(offsets.count - 1) { words.append(Array(bytes[Int(offsets[i])..<Int(offsets[i + 1])])) }
        return WordModel(words: words, unigram: try r.readArray(UInt32.self), continuation: try r.readArray(UInt32.self),
                         contextTotal: try r.readArray(UInt32.self), contextFollowers: try r.readArray(UInt32.self),
                         bigramKeys: try r.readArray(UInt64.self), bigramCounts: try r.readArray(UInt32.self),
                         listed: version >= 2 ? try r.readArray(UInt8.self) : [])
    }
}

/// Counts words and word pairs from tokenised sentences, then prunes to a model.
public struct WordModelBuilder {
    var counts: [[Code]: UInt32] = [:]
    var pairs: [[Code]: [[Code]: UInt32]] = [:]
    public private(set) var sentences = 0

    public init() {}

    /// Lowercased word tokens of a sentence. Anything outside the alphabet splits words.
    public static func tokens(_ text: String) -> [[Code]] {
        var out: [[Code]] = []
        var cur: [Code] = []
        func flush() {
            while cur.first == Alphabet.apostrophe { cur.removeFirst() }
            while cur.last == Alphabet.apostrophe { cur.removeLast() }
            if !cur.isEmpty { out.append(cur) }
            cur.removeAll(keepingCapacity: true)
        }
        for s in text.unicodeScalars {
            if let c = Alphabet.code(s) { cur.append(c) } else { flush() }
        }
        flush()
        return out
    }

    public mutating func add(sentence: String) {
        let toks = Self.tokens(sentence)
        guard !toks.isEmpty else { return }
        sentences += 1
        var prev: [Code] = []
        for t in toks {
            counts[t, default: 0] &+= 1
            pairs[prev, default: [:]][t, default: 0] &+= 1
            prev = t
        }
    }

    public func build(minCount: UInt32 = 3, maxVocabulary: Int = 60_000, minPairCount: UInt32 = 2) -> WordModel {
        let kept = counts.filter { $0.value >= minCount }.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key.lexicographicallyPrecedes($1.key) }
            .prefix(maxVocabulary)
        var words: [[Code]] = [[]]
        var unigram: [UInt32] = [0]
        var index: [[Code]: Int32] = [[]: 0]
        for (w, c) in kept { index[w] = Int32(words.count); words.append(w); unigram.append(c) }
        unigram[0] = UInt32(clamping: sentences)
        var continuation = [UInt32](repeating: 0, count: words.count)
        var contextTotal = [UInt32](repeating: 0, count: words.count)
        var contextFollowers = [UInt32](repeating: 0, count: words.count)
        var bigrams: [(UInt64, UInt32)] = []
        for (v, followers) in pairs {
            guard let vi = index[v] else { continue }
            for (w, c) in followers {
                guard let wi = index[w] else { continue }
                contextTotal[Int(vi)] &+= c
                contextFollowers[Int(vi)] &+= 1
                continuation[Int(wi)] &+= 1
                if c >= minPairCount { bigrams.append((UInt64(UInt32(vi)) << 32 | UInt64(UInt32(wi)), c)) }
            }
        }
        bigrams.sort { $0.0 < $1.0 }
        return WordModel(words: words, unigram: unigram, continuation: continuation, contextTotal: contextTotal,
                         contextFollowers: contextFollowers, bigramKeys: bigrams.map(\.0), bigramCounts: bigrams.map(\.1))
    }
}

// MARK: - Character model

/// A pruned character n-gram with Witten–Bell interpolation. Symbols are the alphabet plus a space (27).
public final class CharModel: Sendable {
    public static let space: Code = 27
    public static let symbols = 28
    public let order: Int
    let ngramKeys: [UInt64]
    let ngramCounts: [UInt32]
    let contextKeys: [UInt64]
    let contextTotals: [UInt32]
    let contextDistinct: [UInt8]

    init(order: Int, ngramKeys: [UInt64], ngramCounts: [UInt32], contextKeys: [UInt64], contextTotals: [UInt32], contextDistinct: [UInt8]) {
        self.order = order
        self.ngramKeys = ngramKeys
        self.ngramCounts = ngramCounts
        self.contextKeys = contextKeys
        self.contextTotals = contextTotals
        self.contextDistinct = contextDistinct
    }

    /// Exact key for a context of up to 10 symbols (5 bits each) plus its length: no hashing, no collisions.
    @inline(__always)
    static func contextKey(_ ctx: UnsafeBufferPointer<Code>) -> UInt64 {
        var packed: UInt64 = 0
        for c in ctx { packed = packed << 5 | UInt64(c) }
        return UInt64(ctx.count) << 50 | packed
    }

    @inline(__always)
    static func lowerBound(_ keys: [UInt64], _ key: UInt64) -> Int {
        var lo = 0, hi = keys.count
        while lo < hi {
            let mid = (lo + hi) >> 1
            if keys[mid] < key { lo = mid + 1 } else { hi = mid }
        }
        return lo
    }

    /// P(next symbol | context) for all 28 symbols. The context's last element is the most recent symbol.
    public func distribution(context: [Code]) -> [Double] {
        var p = [Double](repeating: 1.0 / Double(Self.symbols), count: Self.symbols)
        let maxK = min(order - 1, context.count)
        context.withUnsafeBufferPointer { buf in
            for k in 0...maxK {
                let ctx = UnsafeBufferPointer(rebasing: buf[(buf.count - k)...])
                let key = Self.contextKey(ctx)
                let ci = Self.lowerBound(contextKeys, key)
                guard ci < contextKeys.count, contextKeys[ci] == key else { continue }
                let total = Double(contextTotals[ci]), distinct = Double(contextDistinct[ci])
                var counts = [Double](repeating: 0, count: Self.symbols)
                var i = Self.lowerBound(ngramKeys, key << 5)
                let end = (key << 5) | 31
                while i < ngramKeys.count && ngramKeys[i] <= end {
                    counts[Int(ngramKeys[i] & 31)] = Double(ngramCounts[i])
                    i += 1
                }
                let denom = total + distinct
                for s in 0..<Self.symbols { p[s] = (counts[s] + distinct * p[s]) / denom }
            }
        }
        return p
    }

    /// log P(word followed by a space | the text before it).
    public func logProbability(word: [Code], after left: [Code]) -> Double {
        var ctx = Array(left.suffix(order - 1))
        var total = 0.0
        for c in word + [Self.space] {
            total += log(distribution(context: ctx)[Int(c)])
            ctx.append(c)
            if ctx.count > order - 1 { ctx.removeFirst() }
        }
        return total
    }

    public var entryCount: Int { ngramKeys.count }

    /// The same model cut to a shorter context, with rarer long contexts dropped and totals recounted.
    public func truncated(order newOrder: Int, minCount: (Int) -> UInt32) -> CharModel {
        var keys: [UInt64] = [], counts: [UInt32] = []
        for (i, k) in ngramKeys.enumerated() {
            let len = Int(k >> 55)
            if len <= newOrder - 1 && ngramCounts[i] >= minCount(len) { keys.append(k); counts.append(ngramCounts[i]) }
        }
        var ctxKeys: [UInt64] = [], totals: [UInt32] = [], distinct: [UInt8] = []
        for (i, k) in keys.enumerated() {
            let ctx = k >> 5
            if ctxKeys.last == ctx { totals[totals.count - 1] &+= counts[i]; distinct[distinct.count - 1] &+= 1 }
            else { ctxKeys.append(ctx); totals.append(counts[i]); distinct.append(1) }
        }
        return CharModel(order: newOrder, ngramKeys: keys, ngramCounts: counts, contextKeys: ctxKeys, contextTotals: totals, contextDistinct: distinct)
    }

    /// 32-bit keys for the browser (order 5 at most): (length << 20 | packed context) << 5 | next.
    public var webKeys: [UInt32] {
        precondition(order <= 5)
        return ngramKeys.map { k in
            let len = k >> 55, packed = (k >> 5) & ((1 << 50) - 1), next = k & 31
            return UInt32(((len << 20) | packed) << 5 | next)
        }
    }

    public var webCounts: [UInt32] { ngramCounts }

    public func write(to url: URL) throws {
        var w = BinaryWriter()
        for b in "HBXC".utf8 { w.write(b) }
        w.write(UInt32(order))
        w.write(array: ngramKeys); w.write(array: ngramCounts)
        w.write(array: contextKeys); w.write(array: contextTotals); w.write(array: contextDistinct)
        try w.data.write(to: url)
    }

    public static func load(from url: URL) throws -> CharModel {
        var r = BinaryReader(data: try Data(contentsOf: url, options: .mappedIfSafe))
        try r.expect(magic: "HBXC")
        let order = Int(try r.read(UInt32.self))
        return CharModel(order: order, ngramKeys: try r.readArray(UInt64.self), ngramCounts: try r.readArray(UInt32.self),
                         contextKeys: try r.readArray(UInt64.self), contextTotals: try r.readArray(UInt32.self),
                         contextDistinct: try r.readArray(UInt8.self))
    }
}

public struct CharModelBuilder {
    public let order: Int
    var counts: [UInt64: UInt32] = [:]

    public init(order: Int = 7) {
        precondition(order >= 2 && order <= 11)
        self.order = order
    }

    /// Lowercase, keep the alphabet, and collapse everything else to single spaces.
    public static func symbols(_ text: String) -> [Code] {
        var out: [Code] = [CharModel.space]
        for s in text.unicodeScalars {
            if let c = Alphabet.code(s) { out.append(c) } else if out.last != CharModel.space { out.append(CharModel.space) }
        }
        if out.last != CharModel.space { out.append(CharModel.space) }
        return out
    }

    public mutating func add(text: String) {
        let syms = Self.symbols(text)
        syms.withUnsafeBufferPointer { buf in
            for i in 1..<buf.count {
                for k in 0...min(order - 1, i) {
                    let ctx = UnsafeBufferPointer(rebasing: buf[(i - k)..<i])
                    counts[CharModel.contextKey(ctx) << 5 | UInt64(buf[i]), default: 0] &+= 1
                }
            }
        }
    }

    /// Drops rare long contexts; the counts kept for each context still define its totals.
    public func build(minCount: (Int) -> UInt32 = { $0 >= 4 ? 3 : 1 }) -> CharModel {
        var entries: [(UInt64, UInt32)] = []
        entries.reserveCapacity(counts.count / 2)
        for (k, c) in counts {
            let len = Int(k >> 55)
            if c >= minCount(len) { entries.append((k, c)) }
        }
        entries.sort { $0.0 < $1.0 }
        var ctxKeys: [UInt64] = [], totals: [UInt32] = [], distinct: [UInt8] = []
        for (k, c) in entries {
            let ctx = k >> 5
            if ctxKeys.last == ctx {
                totals[totals.count - 1] &+= c
                distinct[distinct.count - 1] &+= 1
            } else {
                ctxKeys.append(ctx); totals.append(c); distinct.append(1)
            }
        }
        return CharModel(order: order, ngramKeys: entries.map(\.0), ngramCounts: entries.map(\.1),
                         contextKeys: ctxKeys, contextTotals: totals, contextDistinct: distinct)
    }
}
