import Foundation

public enum Mode: String, Codable, Sendable, CaseIterable {
    /// Live, changes nothing, counts what it would have fixed.
    case shadow
    /// Rewrites a word when you finish it (space or punctuation).
    case wordEnd
    /// Word-end fixes plus the safest per-key swaps as you type.
    case keystroke

    public var changesText: Bool { self != .shadow }
}

/// One key event as the event tap sees it.
public struct KeyEvent: Sendable {
    public var keyCode: UInt16
    /// The characters this key produces with the current modifiers.
    public var text: String
    /// Milliseconds on a monotonic clock.
    public var time: Double
    public var shift = false
    public var command = false
    public var control = false
    public var option = false
    public var isRepeat = false

    public init(keyCode: UInt16, text: String, time: Double, shift: Bool = false, command: Bool = false,
                control: Bool = false, option: Bool = false, isRepeat: Bool = false) {
        self.keyCode = keyCode
        self.text = text
        self.time = time
        self.shift = shift
        self.command = command
        self.control = control
        self.option = option
        self.isRepeat = isRepeat
    }

    public static let backspaceKeyCode: UInt16 = 0x33
    /// Arrows, Home, End, Page Up/Down, Forward Delete, Escape and Tab move the caret or focus.
    public static let navigationKeyCodes: Set<UInt16> = [0x7B, 0x7C, 0x7D, 0x7E, 0x73, 0x77, 0x74, 0x79, 0x75, 0x35, 0x30]

    public static func backspace(at time: Double) -> KeyEvent { KeyEvent(keyCode: backspaceKeyCode, text: "\u{8}", time: time) }
}

public enum EngineAction: Sendable, Equatable {
    case pass
    /// Let the key through but make it type this instead (a keystroke-mode swap).
    case replace(String)
    /// Swallow the key (a double hit).
    case suppress
    /// Swallow the key, delete this many characters before the caret, then type `insert`.
    case rewrite(delete: Int, insert: String)
}

/// Things worth persisting. None of them contain running text.
public enum LearningEvent: Sendable, Equatable {
    /// A word you typed three times (or undid a fix on twice) and so never gets "fixed" again.
    case yourWord(String)
    case revert(typed: UInt64, fix: UInt64)
}

/// Counts only. Shadow counters say what *would* have happened.
public struct EngineStats: Sendable, Codable, Equatable {
    public var keystrokes = 0
    public var backspaces = 0
    public var words = 0
    public var activeTypingMs = 0.0
    public var fixes = 0
    public var keySwaps = 0
    public var reverts = 0
    /// Fixes the user later edited by hand (not with the one-backspace undo).
    public var editedFixes = 0
    public var slips = 0
    public var slipKeys = 0
    public var caught = 0
    public var caughtKeys = 0
    public var missed = 0
    /// Would-be fixes that turned a slip you then corrected into the wrong word.
    public var wouldBeWrong = 0
    /// Would-be fixes on a non-word you kept: an unnoticed slip, or a word you meant. Can't tell which.
    public var unconfirmed = 0
    public var wouldFix = 0

    public init() {}

    public mutating func add(_ o: EngineStats) {
        keystrokes += o.keystrokes; backspaces += o.backspaces; words += o.words; activeTypingMs += o.activeTypingMs
        fixes += o.fixes; keySwaps += o.keySwaps; reverts += o.reverts; editedFixes += o.editedFixes
        slips += o.slips; slipKeys += o.slipKeys; caught += o.caught; caughtKeys += o.caughtKeys
        missed += o.missed; wouldBeWrong += o.wouldBeWrong; unconfirmed += o.unconfirmed; wouldFix += o.wouldFix
    }

    /// Wrong fixes per 1,000 words. Shadow counts every unconfirmed would-be fix as wrong too, so the
    /// gate can only err on the careful side. Live modes count reverts plus fixes you edited by hand.
    public func wrongPerThousand(shadow: Bool) -> Double {
        guard words > 0 else { return 0 }
        return Double(shadow ? wouldBeWrong + unconfirmed : reverts + editedFixes) * 1000 / Double(words)
    }

    public var confirmedWrongPerThousand: Double { words > 0 ? Double(wouldBeWrong) * 1000 / Double(words) : 0 }

    public var caughtShare: Double { slips > 0 ? Double(caught) / Double(slips) : 0 }
    public var backspacesPer100Keys: Double { keystrokes > 0 ? Double(backspaces) * 100 / Double(keystrokes) : 0 }
    public var wordsPerMinute: Double { activeTypingMs > 0 ? Double(words) / (activeTypingMs / 60_000) : 0 }
}

/// Your words, the fixes you undid and your own slip counts.
public struct PersonalState: PersonalView, Codable, Sendable, Equatable {
    public var salt: UInt64
    public var yourWords: Set<UInt64> = []
    public var pending: [UInt64: UInt8] = [:]
    public var reverts: [UInt64: UInt16] = [:]
    /// Undo count per typed word, so a word you keep restoring becomes yours.
    public var wordReverts: [UInt64: UInt16] = [:]
    public var confusion = ConfusionCounts()
    /// Intervals of intended double letters, to learn how fast *your* real doubles are.
    public var doubleIntervals: [Float] = []

    public init(salt: UInt64 = UInt64.random(in: 1...UInt64.max)) { self.salt = salt }

    public func isYourWord(_ hash: UInt64) -> Bool { yourWords.contains(hash) }

    static func revertKey(_ typed: UInt64, _ fix: UInt64) -> UInt64 { typed ^ (fix &* 0x9E3779B97F4A7C15) }

    public func reverts(of typed: UInt64, to fix: UInt64) -> Int { Int(reverts[Self.revertKey(typed, fix)] ?? 0) }

    /// A double-hit threshold fitted to your own real double letters: below the fastest of them, never above 60 ms.
    public var learnedDoubleHitGap: Double? {
        guard doubleIntervals.count >= 20 else { return nil }
        let sorted = doubleIntervals.sorted()
        let p10 = Double(sorted[sorted.count / 10])
        return min(60, max(20, p10 * 0.6))
    }

    static let pendingLimit = 10_000
    static let revertLimit = 5_000

    /// Keeps the learning tables bounded however long Hitbox runs, so the saved model stays small.
    public mutating func trim() {
        Self.trim(&pending, to: Self.pendingLimit)
        Self.trim(&reverts, to: Self.revertLimit)
        Self.trim(&wordReverts, to: Self.revertLimit)
        if doubleIntervals.count > 200 { doubleIntervals.removeFirst(doubleIntervals.count - 200) }
    }

    /// Past `limit`, keeps the three quarters seen most, so trimming is rare.
    static func trim<V: Comparable>(_ table: inout [UInt64: V], to limit: Int) {
        guard table.count > limit else { return }
        let kept = table.sorted { $0.value > $1.value }.prefix(limit * 3 / 4)
        table = Dictionary(uniqueKeysWithValues: kept.map { ($0.key, $0.value) })
    }
}

// Both are saved to disk (see PersonalStore). Decoding takes the fields it finds and defaults the rest,
// so a save from an older or newer Hitbox still opens. Never rename or remove a saved field; add new
// ones with a default, and decode them below too. HitboxCoreTests.StoreTests opens a store exactly as 0.1.0 wrote it.

extension EngineStats {
    public init(from decoder: any Swift.Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init()
        func int(_ key: CodingKeys) throws -> Int { try c.decodeIfPresent(Int.self, forKey: key) ?? 0 }
        keystrokes = try int(.keystrokes)
        backspaces = try int(.backspaces)
        words = try int(.words)
        activeTypingMs = try c.decodeIfPresent(Double.self, forKey: .activeTypingMs) ?? 0
        fixes = try int(.fixes)
        keySwaps = try int(.keySwaps)
        reverts = try int(.reverts)
        editedFixes = try int(.editedFixes)
        slips = try int(.slips)
        slipKeys = try int(.slipKeys)
        caught = try int(.caught)
        caughtKeys = try int(.caughtKeys)
        missed = try int(.missed)
        wouldBeWrong = try int(.wouldBeWrong)
        unconfirmed = try int(.unconfirmed)
        wouldFix = try int(.wouldFix)
    }
}

extension PersonalState {
    public init(from decoder: any Swift.Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        // Without its salt none of the hashes mean anything: such a save is unreadable, not empty.
        self.init(salt: try c.decode(UInt64.self, forKey: .salt))
        yourWords = try c.decodeIfPresent(Set<UInt64>.self, forKey: .yourWords) ?? []
        pending = try c.decodeIfPresent([UInt64: UInt8].self, forKey: .pending) ?? [:]
        reverts = try c.decodeIfPresent([UInt64: UInt16].self, forKey: .reverts) ?? [:]
        wordReverts = try c.decodeIfPresent([UInt64: UInt16].self, forKey: .wordReverts) ?? [:]
        confusion = try c.decodeIfPresent(ConfusionCounts.self, forKey: .confusion) ?? ConfusionCounts()
        doubleIntervals = try c.decodeIfPresent([Float].self, forKey: .doubleIntervals) ?? []
    }
}

/// The session state machine. Feed it every key event; it answers what to do with the key.
/// It holds the text typed since the caret last moved, in memory only, and forgets it as words settle.
public final class Engine {
    public var decoder: Decoder
    public var mode: Mode
    public var personal: PersonalState
    public private(set) var stats = EngineStats()
    public var onLearn: ((LearningEvent) -> Void)?

    /// Other settings scored side by side in shadow mode, so you can see which one your typing passes.
    public private(set) var alternates: [(name: String, decoder: Decoder)] = []
    public private(set) var alternateStats: [String: EngineStats] = [:]

    public func setAlternates(_ configs: [(String, DecoderConfig)]) {
        alternates = configs.map { name, config in
            var d = decoder
            d.config = config
            return (name, d)
        }
        alternateStats = Dictionary(uniqueKeysWithValues: configs.map { ($0.0, alternateStats[$0.0] ?? EngineStats()) })
    }

    /// Pick up today's counts after a relaunch or a mode switch.
    public func restore(stats: EngineStats, alternates: [String: EngineStats] = [:]) {
        self.stats = stats
        for (k, v) in alternates where alternateStats[k] != nil { alternateStats[k] = v }
    }

    /// Forget a word you made yours (from Settings).
    public func forget(word: String) {
        guard let codes = Alphabet.codes(word) else { return }
        let h = wordHash(codes, salt: personal.salt)
        personal.yourWords.remove(h)
        personal.pending[h] = nil
        personal.wordReverts[h] = nil
    }

    /// Add a word you want left alone (from Settings).
    public func adopt(word: String) {
        guard let codes = Alphabet.codes(word.lowercased()), !codes.isEmpty else { return }
        personal.yourWords.insert(wordHash(codes, salt: personal.salt))
    }

    public func resetStats() {
        stats = EngineStats()
        for k in alternateStats.keys { alternateStats[k] = EngineStats() }
    }

    public init(decoder: Decoder, mode: Mode = .shadow, personal: PersonalState = PersonalState()) {
        self.decoder = decoder
        self.mode = mode
        self.personal = personal
        applyMode()
        if let gap = personal.learnedDoubleHitGap { self.decoder.channel.params.doubleHitGapMs = gap }
    }

    public func setMode(_ m: Mode) {
        // Forget the word in progress: what's typed next is not a word of its own.
        reset()
        mode = m
        applyMode()
    }

    private func applyMode() {
        decoder.config.keystrokeEnabled = mode == .keystroke
    }

    // MARK: Buffer

    struct Slot {
        var key: Keystroke
        /// What is on screen for this key; nil when the key was swallowed as a double hit.
        var shown: Code?
        var upper: Bool
    }

    enum Edit { case key(Keystroke), erase }

    struct FirstCommit {
        var typed: [Code]
        var uncorrected: [Code]
        var erroneous: Int
        var decisionU: [Code]?
        var mode: Mode
        /// Shadow decisions of the other presets, in `alternates` order.
        var alternates: [[Code]?] = []
    }

    final class Word {
        var slots: [Slot] = []
        var edits: [Edit] = []
        var valid: Bool
        var locked = false
        var reopened = false
        var reverted = false
        var fixed: [Code]?
        var swappedAt: Set<Int> = []
        var first: FirstCommit?
        let context: WordContext
        let atSentenceStart: Bool

        init(valid: Bool, context: WordContext, atSentenceStart: Bool) {
            self.valid = valid
            self.context = context
            self.atSentenceStart = atSentenceStart
        }

        var shown: [Code] { slots.compactMap(\.shown) }
        var shownCount: Int { slots.reduce(0) { $0 + ($1.shown == nil ? 0 : 1) } }
        var physical: [Keystroke] { slots.map(\.key) }
        var upperPattern: [Bool] { slots.filter { $0.shown != nil }.map(\.upper) }
    }

    enum Token {
        case word(Word)
        case separator(String)
    }

    var tokens: [Token] = []
    /// False after the caret moved: the next word's start is unknown until a boundary is typed.
    var bufferKnown = false
    var lastFix: (word: Word, original: [Slot], boundary: String, insertedCount: Int)?
    var lastSwap: (word: Word, index: Int)?
    var lastDrop: (word: Word, code: Code)?
    var lastEventTime: Double?

    static let boundaries: Set<Unicode.Scalar> = [" ", "\r", "\n", ".", ",", "!", "?", ";", ":", "\"", "(", ")", "[", "]", "{", "}", "-", "/", "\u{201C}", "\u{201D}"]
    static let sentenceEnds: Set<String> = [".", "!", "?", "\r", "\n"]
    static let keepWords = 3

    // MARK: Events

    public func handle(_ e: KeyEvent) -> EngineAction {
        if let last = lastEventTime, e.time - last < 2_000 { stats.activeTypingMs += e.time - last }
        lastEventTime = e.time
        stats.keystrokes += 1

        if e.command || e.control || e.option {
            reset()
            return .pass
        }
        if e.keyCode == KeyEvent.backspaceKeyCode { return backspace(e) }
        if KeyEvent.navigationKeyCodes.contains(e.keyCode) {
            reset()
            return .pass
        }
        let undoDrop = lastDrop
        lastFix = nil; lastSwap = nil; lastDrop = nil
        let scalars = e.text.unicodeScalars
        guard scalars.count == 1, let s = scalars.first, !e.isRepeat else {
            taintOpenWord()
            return .pass
        }
        if let code = Alphabet.code(s) {
            if let d = undoDrop, d.code == code {
                // You typed the letter we swallowed again: that double was real.
                let prefix = d.word.shown
                record(revert: wordHash(prefix + [code], salt: personal.salt), fix: wordHash(prefix, salt: personal.salt))
                d.word.locked = true
            }
            return letter(code, upper: s.properties.isUppercase, e)
        }
        if Self.boundaries.contains(s) || s == "\t" { return boundary(String(s), e) }
        appendOther()
        return .pass
    }

    /// The caret moved (mouse click, arrow key, shortcut, app switch): settle everything and forget it.
    public func reset() {
        flush()
        bufferKnown = false
    }

    /// Settle every word still in memory into the counts.
    public func flush() {
        for t in tokens { if case .word(let w) = t { settle(w) } }
        tokens.removeAll()
        lastFix = nil; lastSwap = nil; lastDrop = nil
    }

    /// Erase everything: drop the words in memory without counting or learning from them.
    public func discard() {
        tokens.removeAll()
        bufferKnown = false
        lastFix = nil; lastSwap = nil; lastDrop = nil
    }

    // MARK: Letters

    private func openWord() -> Word {
        if case .word(let w)? = tokens.last { return w }
        // Walk back over separators to the previous word. Unknown (nil) when the buffer
        // starts mid-sentence after the caret moved.
        var previous: Int32? = nil
        var atStart = false
        if bufferKnown {
            for t in tokens.reversed() {
                if case .separator(let s) = t {
                    if Self.sentenceEnds.contains(s) { previous = WordModel.sentenceStart; atStart = true; break }
                    continue
                }
                if case .word(let w) = t { previous = w.valid ? decoder.words.id(of: w.shown) : nil }
                break
            }
        }
        var left: [Code] = []
        for t in tokens.suffix(6) {
            switch t {
            case .word(let w): left.append(contentsOf: w.shown.filter { $0 < Code(Alphabet.size) })
            case .separator: if left.last != CharModel.space { left.append(CharModel.space) }
            }
        }
        if left.last != CharModel.space { left.append(CharModel.space) }
        let w = Word(valid: bufferKnown, context: WordContext(previous: previous, left: Array(left.suffix(10))), atSentenceStart: atStart)
        tokens.append(.word(w))
        return w
    }

    private func letter(_ code: Code, upper: Bool, _ e: KeyEvent) -> EngineAction {
        let w = openWord()
        let key = Keystroke(code, down: e.time)
        if w.first == nil { w.edits.append(.key(key)) }
        var decision = KeyDecision.keep
        if mode == .keystroke && w.valid && !w.locked && w.fixed == nil && !w.reopened {
            decision = decoder.decodeKey(prefix: w.physical, shownPrefix: w.shown, key: key, left: w.context.left,
                                         personal: personal, salt: personal.salt)
        }
        guard mode == .keystroke else {
            w.slots.append(Slot(key: key, shown: code, upper: upper))
            return .pass
        }
        switch decision {
        case .keep:
            w.slots.append(Slot(key: key, shown: code, upper: upper))
            return .pass
        case .swap(let c):
            w.slots.append(Slot(key: key, shown: c, upper: upper))
            w.swappedAt.insert(w.slots.count - 1)
            lastSwap = (w, w.slots.count - 1)
            stats.keySwaps += 1
            return .replace(cased([c], [upper]))
        case .drop:
            w.slots.append(Slot(key: key, shown: nil, upper: upper))
            lastDrop = (w, code)
            stats.keySwaps += 1
            return .suppress
        }
    }

    private func taintOpenWord() {
        lastFix = nil; lastSwap = nil; lastDrop = nil
        if case .word(let w)? = tokens.last { w.valid = false; w.slots.append(Slot(key: Keystroke(255), shown: 255, upper: false)) }
        else { appendOther() }
    }

    private func appendOther() {
        let w = openWord()
        w.valid = false
        w.slots.append(Slot(key: Keystroke(255), shown: 255, upper: false))
    }

    // MARK: Boundaries

    private func boundary(_ text: String, _ e: KeyEvent) -> EngineAction {
        var action = EngineAction.pass
        if case .word(let w)? = tokens.last, !w.slots.isEmpty {
            action = commit(w, boundary: text)
        }
        if !bufferKnown { bufferKnown = true; tokens.removeAll() }
        tokens.append(.separator(text))
        trim()
        return action
    }

    private func commit(_ w: Word, boundary: String) -> EngineAction {
        guard w.first == nil else { return .pass }
        let physical = w.physical
        let typed = physical.map(\.code)
        let (uKeys, erroneous) = Self.uncorrected(edits: w.edits, final: physical)
        let ctx = WordContext(previous: w.context.previous, left: w.context.left,
                              capitalizedMidSentence: !w.atSentenceStart && (w.upperPattern.first ?? false),
                              typedText: Self.text(w.slots))
        let decide = w.valid && !w.locked && bufferKnown
        let personal = self.personal
        let fixT = decide ? decoder.decodeWord(physical, context: ctx, personal: personal, salt: personal.salt) : nil
        let uCodes = uKeys.map(\.code)
        let fixU = uCodes == typed ? fixT : (decide ? decoder.decodeWord(uKeys, context: ctx, personal: personal, salt: personal.salt) : nil)
        var alt: [[Code]?] = []
        if mode == .shadow && decide {
            for a in alternates {
                var d = a.decoder
                d.channel = decoder.channel
                d.validator = decoder.validator
                alt.append(d.decodeWord(uKeys, context: ctx, personal: personal, salt: personal.salt)?.word)
            }
        }
        w.first = FirstCommit(typed: typed, uncorrected: uCodes, erroneous: erroneous, decisionU: fixU?.word, mode: mode, alternates: alt)
        w.edits.removeAll()
        if fixU != nil { stats.wouldFix += 1 }

        // Swaps are judged again with the whole word in view: unless the swapped word is the best
        // reading of the keys you pressed, it goes back to what you typed (or to a confident fix).
        if mode == .keystroke, decide, fixT == nil, !w.swappedAt.isEmpty || w.slots.contains(where: { $0.shown == nil }),
           decoder.bestExplanation(physical, context: ctx) != w.shown {
            let original = w.slots
            w.slots = w.slots.map { Slot(key: $0.key, shown: $0.key.code, upper: $0.upper) }
            w.swappedAt.removeAll()
            return .rewrite(delete: original.filter { $0.shown != nil }.count, insert: Self.text(w.slots) + boundary)
        }
        guard mode.changesText, let fix = fixT, fix.word != w.shown else { return .pass }
        let original = w.slots
        let pattern = w.upperPattern
        let deleteCount = w.shownCount
        let insert = cased(fix.word, pattern)
        w.fixed = fix.word
        w.slots = fix.word.enumerated().map { i, c in
            Slot(key: Keystroke(c, down: physical.last?.down ?? 0), shown: c, upper: Self.caseAt(i, pattern, length: fix.word.count))
        }
        lastFix = (w, original, boundary, insert.count)
        stats.fixes += 1
        return .rewrite(delete: deleteCount, insert: insert + boundary)
    }

    // MARK: Backspace

    private func backspace(_ e: KeyEvent) -> EngineAction {
        stats.backspaces += 1
        lastDrop = nil
        if let fix = lastFix {
            lastFix = nil
            // One-backspace undo: put back what you typed (the backspace also takes the boundary) and lock the word.
            let w = fix.word
            let typedCodes = fix.original.compactMap(\.shown)
            w.slots = fix.original
            w.locked = true
            w.reverted = true
            let fixedCodes = w.fixed ?? []
            w.fixed = nil
            if case .separator? = tokens.last { tokens.removeLast() }
            let typedHash = wordHash(fix.original.map(\.key.code), salt: personal.salt)
            record(revert: typedHash, fix: wordHash(fixedCodes, salt: personal.salt))
            let n = (personal.wordReverts[typedHash] ?? 0) &+ 1
            personal.wordReverts[typedHash] = n
            if n >= 2 { promote(word: Alphabet.string(typedCodes), codes: typedCodes) }
            return .rewrite(delete: fix.insertedCount + fix.boundary.count, insert: Self.text(fix.original))
        }
        if let swap = lastSwap {
            lastSwap = nil
            let w = swap.word
            let slot = w.slots[swap.index]
            let prefix = Array(w.slots[..<swap.index].compactMap(\.shown))
            record(revert: wordHash(prefix + [slot.key.code], salt: personal.salt), fix: wordHash(prefix + [slot.shown ?? slot.key.code], salt: personal.salt))
            w.slots[swap.index].shown = slot.key.code
            w.swappedAt.remove(swap.index)
            w.locked = true
            return .rewrite(delete: 1, insert: cased([slot.key.code], [slot.upper]))
        }
        guard let last = tokens.last else {
            bufferKnown = false
            return .pass
        }
        switch last {
        case .separator:
            tokens.removeLast()
            if case .word(let w)? = tokens.last, w.first != nil { w.reopened = true }
        case .word(let w):
            if w.first == nil { w.edits.append(.erase) } else { w.reopened = true }
            while let s = w.slots.popLast() {
                if s.shown != nil { break }
            }
            if w.slots.isEmpty && w.first == nil { tokens.removeLast() }
        }
        return .pass
    }

    private func record(revert typed: UInt64, fix: UInt64) {
        let key = PersonalState.revertKey(typed, fix)
        personal.reverts[key, default: 0] &+= 1
        stats.reverts += 1
        onLearn?(.revert(typed: typed, fix: fix))
    }

    private func promote(word: String, codes: [Code]) {
        let h = wordHash(codes, salt: personal.salt)
        guard !personal.yourWords.contains(h) else { return }
        personal.yourWords.insert(h)
        personal.pending[h] = nil
        onLearn?(.yourWord(word))
    }

    // MARK: Settling

    private func trim() {
        var words = 0
        var cut: Int?
        for (i, t) in tokens.enumerated().reversed() {
            if case .word = t {
                words += 1
                if words > Self.keepWords { cut = i; break }
            }
        }
        guard let cut else { return }
        for t in tokens[...cut] { if case .word(let w) = t { settle(w) } }
        tokens.removeFirst(cut + 1)
    }

    private func settle(_ w: Word) {
        guard let first = w.first, w.valid else { return }
        let intended = w.shown
        guard !intended.isEmpty, intended.allSatisfy({ $0 < Code(Alphabet.size) }) else { return }
        stats.words += 1
        let u = first.uncorrected
        let isSlip = u != intended && Self.editDistance(u, intended) <= 2

        if first.mode == .shadow {
            for (i, a) in alternates.enumerated() where i < first.alternates.count {
                var t = alternateStats[a.name] ?? EngineStats()
                Self.score(&t, slip: isSlip, erroneous: first.erroneous, decision: first.alternates[i], intended: intended)
                alternateStats[a.name] = t
            }
            if isSlip {
                stats.slips += 1
                stats.slipKeys += max(1, first.erroneous)
                if let d = first.decisionU {
                    if d == intended { stats.caught += 1; stats.caughtKeys += max(1, first.erroneous) } else { stats.wouldBeWrong += 1 }
                } else {
                    stats.missed += 1
                }
            } else if let d = first.decisionU, d != intended {
                stats.unconfirmed += 1
            }
        } else if w.reverted {
            // Already counted as a revert: the wrong-fix signal for live modes.
        } else if let fixed = w.fixed {
            if w.reopened && fixed != intended {
                stats.editedFixes += 1
            } else {
                // A slip you saw for a split second at most.
                stats.slips += 1; stats.slipKeys += max(1, first.erroneous); stats.caught += 1; stats.caughtKeys += max(1, first.erroneous)
            }
        } else if !w.swappedAt.isEmpty && !w.reopened && first.typed != intended {
            // Swapped before it reached the screen.
            stats.slips += 1; stats.slipKeys += 1; stats.caught += 1; stats.caughtKeys += 1
        } else if isSlip {
            // You fixed it yourself.
            stats.slips += 1; stats.slipKeys += max(1, first.erroneous); stats.missed += 1
        }
        learn(uncorrected: u, intended: intended, word: w)
    }

    static func score(_ t: inout EngineStats, slip: Bool, erroneous: Int, decision: [Code]?, intended: [Code]) {
        t.words += 1
        if slip {
            t.slips += 1
            t.slipKeys += max(1, erroneous)
            if let d = decision {
                if d == intended { t.caught += 1; t.caughtKeys += max(1, erroneous) } else { t.wouldBeWrong += 1 }
            } else {
                t.missed += 1
            }
        } else if let d = decision, d != intended {
            t.unconfirmed += 1
        }
        if decision != nil { t.wouldFix += 1 }
    }

    private func learn(uncorrected u: [Code], intended: [Code], word w: Word) {
        // Your own slips, as letter counts: "typed w, meant e".
        if u.count == intended.count {
            let diffs = zip(u, intended).enumerated().filter { $0.element.0 != $0.element.1 }
            if diffs.count == 1, let d = diffs.first, decoder.channel.layout.areNeighbors(d.element.0, d.element.1) {
                personal.confusion.record(typed: d.element.0, meant: d.element.1)
            }
        }
        // How fast your real double letters are.
        let keys = w.physical
        if !w.reverted, w.fixed == nil, keys.map(\.code) == intended, keys.count >= 2 {
            for i in 1..<keys.count where keys[i].code == keys[i - 1].code {
                let gap = keys[i].down - keys[i - 1].down
                if gap > 0 && gap < 1_000 {
                    personal.doubleIntervals.append(Float(gap))
                    if personal.doubleIntervals.count > 200 { personal.doubleIntervals.removeFirst() }
                }
            }
        }
        // Words outside the vocabulary that you keep typing become yours.
        if intended.count >= 2, decoder.words.id(of: intended) == nil, !decoder.protected.contains(intended), w.fixed == nil {
            let h = wordHash(intended, salt: personal.salt)
            if !personal.yourWords.contains(h) {
                let n = (personal.pending[h] ?? 0) &+ 1
                personal.pending[h] = n
                if n >= 3 { promote(word: Alphabet.string(intended), codes: intended) }
            }
        }
    }

    // MARK: Helpers

    /// What you would have typed had you not corrected yourself mid-word. Each run of backspaces erased
    /// some keys; the erased keys are aligned against what you typed in their place (same length, one
    /// more for a dropped letter, one fewer for an extra key), and put back.
    static func uncorrected(edits: [Edit], final: [Keystroke]) -> ([Keystroke], Int) {
        var stack: [Keystroke] = []
        var episodes: [(position: Int, erased: [Keystroke])] = []
        var i = 0
        while i < edits.count {
            if case .erase = edits[i] {
                var erased: [Keystroke] = []
                while i < edits.count, case .erase = edits[i] {
                    if let k = stack.popLast() { erased.insert(k, at: 0) }
                    i += 1
                }
                if !erased.isEmpty { episodes.append((stack.count, erased)) }
                continue
            }
            if case .key(let k) = edits[i] { stack.append(k) }
            i += 1
        }
        // Only a single correction episode reconstructs reliably.
        guard episodes.count == 1, let ep = episodes.first, ep.position <= final.count else { return (final, 0) }
        let k = ep.erased.count
        let tail = Array(final[ep.position...])
        let erasedCodes = ep.erased.map(\.code)
        var bestLen = min(k, tail.count), bestScore = Int.max, bestDist = Int.max
        for len in [k, k + 1, k - 1] where len >= 0 && len <= tail.count {
            let retyped = tail.prefix(len).map(\.code)
            let d = editDistance(erasedCodes, retyped)
            // On a tie, a retyped run that ends with the erased keys means a letter was missing before them.
            let score = d * 2 - (len > k && retyped.suffix(k) == erasedCodes[...] ? 1 : 0)
            if score < bestScore { bestScore = score; bestDist = d; bestLen = len }
        }
        if bestDist == 0 { return (final, 0) }
        return (Array(final[..<ep.position]) + ep.erased + Array(tail[bestLen...]), k)
    }

    /// Damerau (optimal string alignment) distance.
    public static func editDistance<T: Equatable>(_ a: [T], _ b: [T]) -> Int {
        if a.isEmpty { return b.count }
        if b.isEmpty { return a.count }
        var prev = Array(0...b.count), cur = [Int](repeating: 0, count: b.count + 1)
        var prev2 = prev
        for i in 1...a.count {
            cur[0] = i
            for j in 1...b.count {
                cur[j] = min(prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1))
                if i > 1 && j > 1 && a[i - 1] == b[j - 2] && a[i - 2] == b[j - 1] { cur[j] = min(cur[j], prev2[j - 2] + 1) }
            }
            prev2 = prev; prev = cur
        }
        return prev[b.count]
    }

    static func caseAt(_ i: Int, _ pattern: [Bool], length: Int) -> Bool {
        if pattern.count >= 2 && pattern.allSatisfy({ $0 }) { return true }
        return i == 0 && (pattern.first ?? false)
    }

    /// A corrected word in the typed word's case: ALL CAPS stays all caps, a capital first letter stays.
    func cased(_ codes: [Code], _ pattern: [Bool]) -> String {
        var s = ""
        for (i, c) in codes.enumerated() {
            let ch = String(Alphabet.scalar(c))
            s += Self.caseAt(i, pattern, length: codes.count) ? ch.uppercased() : ch
        }
        return s
    }

    /// Exactly what a run of slots shows, letter by letter, in the case each key was typed.
    static func text(_ slots: [Slot]) -> String {
        var s = ""
        for slot in slots {
            guard let c = slot.shown, c < Code(Alphabet.size) else { continue }
            let ch = String(Alphabet.scalar(c))
            s += slot.upper ? ch.uppercased() : ch
        }
        return s
    }

    /// The text this engine believes is on screen since the caret last moved (tests and the harness use it).
    public var visibleText: String {
        var s = ""
        for t in tokens {
            switch t {
            case .word(let w):
                let pattern = w.upperPattern
                for (i, slot) in w.slots.filter({ $0.shown != nil }).enumerated() {
                    let c = slot.shown!
                    if c == 255 { s += "·"; continue }
                    let ch = String(Alphabet.scalar(c))
                    s += (w.fixed != nil ? Self.caseAt(i, pattern, length: pattern.count) : slot.upper) ? ch.uppercased() : ch
                }
            case .separator(let sep): s += sep
            }
        }
        return s
    }
}
