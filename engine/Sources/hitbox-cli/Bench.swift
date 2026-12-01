import AppKit
import Foundation
import os
import HitboxCore

// MARK: - Variants

struct Variant {
    let id: String
    let label: String
    let mode: Mode?
    var config: DecoderConfig
    var params: ChannelParams
    var learns = false
    var spellChecker = false

    var modeLabel: String {
        if spellChecker { return "Word end" }
        switch mode {
        case nil: return "None"
        case .wordEnd?: return "Word end"
        case .keystroke?: return config.wordEndEnabled ? "Both" : "Keystroke"
        case .shadow?: return "Shadow"
        }
    }

    static func all(tuned: DecoderConfig) -> [Variant] {
        var noTiming = ChannelParams(); noTiming.useTiming = false
        let timing = ChannelParams()
        var v2 = tuned; v2.useWordModel = false; v2.wordEndEnabled = false
        let v3 = tuned
        return [
            Variant(id: "V0", label: "No correction", mode: nil, config: tuned, params: timing),
            Variant(id: "V1", label: "macOS autocorrect (NSSpellChecker)", mode: nil, config: tuned, params: timing, spellChecker: true),
            Variant(id: "V2", label: "Key geometry + character n-gram", mode: .keystroke, config: v2, params: noTiming),
            Variant(id: "V3", label: "V2 + word model", mode: .wordEnd, config: v3, params: noTiming),
            Variant(id: "V4", label: "V3 + timing", mode: .wordEnd, config: v3, params: timing),
            Variant(id: "V4+K", label: "V4 + keystroke swaps", mode: .keystroke, config: v3, params: timing),
            Variant(id: "V5", label: "V4 + personal learning", mode: .wordEnd, config: v3, params: timing, learns: true),
            Variant(id: "V5+K", label: "V5 + keystroke swaps", mode: .keystroke, config: v3, params: timing, learns: true)
        ]
    }

    static let notRun: [(String, String, String)] = [
        ("V6", "Tiny character transformer instead of the n-gram", "Needs a trained Core ML model; the harness takes one through the same Engine interface."),
        ("V7", "Local LLM re-ranker (Qwen 0.8B/2B via llama.cpp)", "Needs llama.cpp and gigabytes of weights; word-end only, outside the hot path."),
        ("V8", "Apple Foundation Models re-ranker", "The API exposes no token probabilities to re-rank with (PRD open point); not scored."),
        ("V9", "V5 hot path + LLM on unsure words", "Depends on V7 or V8.")
    ]
}

// MARK: - Tally

struct Tally {
    var sentences = 0, skipped = 0
    var words = 0, slips = 0, fixed = 0, missed = 0, wrongOnSlip = 0, wrongOnCorrect = 0
    var slipKeys = 0, fixedKeys = 0
    var latencies: [UInt64] = []
    var boundaryLatencies: [UInt64] = []
    var examples: [String] = []

    var wrong: Int { wrongOnSlip + wrongOnCorrect }
    var wrongPerThousand: Double { words > 0 ? Double(wrong) * 1000 / Double(words) : 0 }
    var fixedShare: Double { slips > 0 ? Double(fixed) / Double(slips) : 0 }
    var keyShare: Double { slipKeys > 0 ? Double(fixedKeys) / Double(slipKeys) : 0 }

    static func percentile(_ xs: [UInt64], _ p: Double) -> Double {
        guard !xs.isEmpty else { return 0 }
        let s = xs.sorted()
        return Double(s[min(s.count - 1, Int(Double(s.count) * p))]) / 1000
    }
}

func normalizeWord(_ w: String) -> String {
    var s = w.lowercased().replacingOccurrences(of: "\u{2019}", with: "'")
    while s.hasPrefix("'") { s.removeFirst() }
    while s.hasSuffix("'") { s.removeLast() }
    return s
}

func screenWords(_ text: String) -> [String] {
    var out: [String] = [], cur = ""
    for s in text.unicodeScalars {
        if Alphabet.code(s) != nil { cur.unicodeScalars.append(s) } else if !cur.isEmpty { out.append(normalizeWord(cur)); cur = "" }
    }
    if !cur.isEmpty { out.append(normalizeWord(cur)) }
    return out.filter { !$0.isEmpty }
}

/// `concurrentPerform` that hands back each item's result, in order.
func concurrentMap<T: Sendable, U: Sendable>(_ items: [T], _ transform: @Sendable (T) -> U) -> [U] {
    let results = OSAllocatedUnfairLock(initialState: [U?](repeating: nil, count: items.count))
    DispatchQueue.concurrentPerform(iterations: items.count) { i in
        let value = transform(items[i])
        results.withLock { $0[i] = value }
    }
    return results.withLock { $0.compactMap { $0 } }
}

// MARK: - Runner

final class Runner {
    let base: Decoder
    let variant: Variant
    var tally = Tally()
    var engine: Engine?
    let spell = NSSpellChecker.shared

    init(base: Decoder, variant: Variant) {
        self.base = base
        self.variant = variant
    }

    func makeEngine() -> Engine? {
        guard let mode = variant.mode else { return nil }
        var d = base
        d.config = variant.config
        d.channel = ChannelModel(params: variant.params)
        return Engine(decoder: d, mode: mode, personal: PersonalState(salt: 7))
    }

    /// A new typist: personal learning starts from nothing.
    func newParticipant() {
        engine = variant.learns ? makeEngine() : nil
    }

    func run(_ s: TypedSentence) {
        tally.sentences += 1
        var screen = ""
        if variant.spellChecker {
            for e in s.events { screen += e.text }
            screen = autocorrect(screen)
        } else if variant.mode == nil {
            for e in s.events { screen += e.text }
        } else {
            let engine = variant.learns ? (self.engine ?? makeEngine()!) : makeEngine()!
            if variant.learns { self.engine = engine }
            // Each sentence starts on a fresh line, as if Return had just been pressed.
            _ = engine.handle(KeyEvent(keyCode: 0x24, text: "\n", time: (s.events.first?.time ?? 0) - 500))
            for e in s.events + [KeyEvent(keyCode: 0x24, text: "\n", time: (s.events.last?.time ?? 0) + 300)] {
                let start = DispatchTime.now().uptimeNanoseconds
                let action = engine.handle(e)
                let dt = DispatchTime.now().uptimeNanoseconds - start
                tally.latencies.append(dt)
                if Alphabet.code(e.text.unicodeScalars.first ?? "0") == nil { tally.boundaryLatencies.append(dt) }
                switch action {
                case .pass: screen += e.text
                case .replace(let r): screen += r
                case .suppress: break
                case .rewrite(let delete, let insert):
                    screen.removeLast(min(delete, screen.count))
                    screen += insert
                }
            }
            engine.flush()
        }
        score(s, screen: screen)
    }

    func autocorrect(_ text: String) -> String {
        var out = text
        var search = out.startIndex
        // Word by word, left to right, with the sentence so far as context, as autocorrect sees it.
        while search < out.endIndex {
            guard let start = out[search...].firstIndex(where: { Alphabet.code($0) != nil }) else { break }
            let end = out[start...].firstIndex(where: { Alphabet.code($0) == nil }) ?? out.endIndex
            let range = NSRange(start..<end, in: out)
            let context = String(out[..<end])
            if let c = spell.correction(forWordRange: range, in: context, language: "en", inSpellDocumentWithTag: 0), !c.isEmpty {
                out.replaceSubrange(start..<end, with: c)
                search = out.index(start, offsetBy: c.count)
            } else {
                search = end
            }
        }
        return out
    }

    func score(_ s: TypedSentence, screen: String) {
        let pairs = zip(s.intended, s.typed).enumerated().filter { !normalizeWord($0.element.1).isEmpty }
        let out = screenWords(screen)
        guard out.count == pairs.count else { tally.skipped += 1; return }
        for (k, (offset, pair)) in pairs.enumerated() {
            let intended = normalizeWord(pair.0), typed = normalizeWord(pair.1), shown = out[k]
            guard !intended.isEmpty else { continue }
            tally.words += 1
            if typed != intended {
                let ti = Alphabet.codes(typed) ?? [], ii = Alphabet.codes(intended) ?? []
                guard Engine.editDistance(ti, ii) <= 2 else {
                    if shown != typed { tally.wrongOnSlip += 1 }
                    continue
                }
                tally.slips += 1
                tally.slipKeys += max(1, s.slipKeys[offset])
                if shown == intended { tally.fixed += 1; tally.fixedKeys += max(1, s.slipKeys[offset]) }
                else if shown == typed { tally.missed += 1; diagnose(typed: ti, intended: ii, raw: typed) }
                else { tally.wrongOnSlip += 1; note("slip \(typed) → \(shown), meant \(intended)") }
            } else if shown != intended {
                tally.wrongOnCorrect += 1
                note("changed \(typed) → \(shown)")
            }
        }
    }

    var missKinds: [String: Int] = [:]
    var missSamples: [String] = []

    /// Why a slip was left alone, for the dev split only.
    func diagnose(typed: [Code], intended: [Code], raw: String) {
        guard ProcessInfo.processInfo.environment["DIAGNOSE"] != nil else { return }
        let d = base
        let kind: String
        if d.words.id(of: typed) != nil || d.protected.contains(typed) || (d.validator?.isValid(raw) ?? false) {
            let src = d.words.id(of: typed) != nil ? "vocab" : d.protected.contains(typed) ? "web2" : "apple"
            kind = "typed slip is itself a word (\(src))"
            if ProcessInfo.processInfo.environment["DIAGNOSE"] == "words", missSamples.count < 80 { missSamples.append("\(raw)→\(Alphabet.string(intended)) [\(src)]") }
        } else if let id = d.words.id(of: intended), !d.fixTargets[Int(id)] {
            kind = "intended is not a fix target"
        } else if d.words.id(of: intended) == nil {
            kind = "intended outside the vocabulary"
        } else if !d.candidates(Keystroke.untimed(raw), maxEdits: typed.count <= d.config.shortWordLength ? 1 : 2)
                    .contains(where: { $0.id == d.words.id(of: intended) }) {
            kind = "intended out of reach (distant key or too many slips)"
        } else {
            kind = "reachable, held back by the thresholds"
        }
        missKinds[kind, default: 0] += 1
    }

    func note(_ s: String) { if tally.examples.count < (ProcessInfo.processInfo.environment["EXAMPLES"].flatMap(Int.init) ?? 12) { tally.examples.append(s) } }
}

// MARK: - Data sources

enum Synthetic {
    static func sentences(_ args: Arguments, limit: Int) throws -> [String] {
        let url = Models.directory(args).appendingPathComponent("heldout.txt")
        let all = try String(contentsOf: url, encoding: .utf8).split(separator: "\n").map(String.init)
        var rng = SplitMix64(seed: 2026)
        var picked = all
        for i in stride(from: picked.count - 1, to: 0, by: -1) { picked.swapAt(i, Int(rng.next() % UInt64(i + 1))) }
        return Array(picked.prefix(limit))
    }

    static func typed(_ sentences: [String], seed: UInt64) -> [TypedSentence] {
        var sim = SlipSimulator(seed: seed)
        return sentences.map { sim.type($0) }
    }
}

struct AaltoParticipant {
    var id: String
    var sentences: [(intended: String, raw: [KeyEvent], uncorrected: TypedSentence?)]
}

enum Aalto {
    /// Reads one participant file into sentences of raw key events (backspaces included).
    static func load(_ url: URL) -> AaltoParticipant? {
        guard let text = try? String(contentsOf: url, encoding: .utf8) else {
            guard let data = try? Data(contentsOf: url), let t = String(data: data, encoding: .isoLatin1) else { return nil }
            return parse(t, id: url.lastPathComponent)
        }
        return parse(text, id: url.lastPathComponent)
    }

    static func parse(_ text: String, id: String) -> AaltoParticipant? {
        var order: [String] = []
        var bySection: [String: (String, [(Double, String)])] = [:]
        for line in text.split(separator: "\n").dropFirst() {
            let f = line.split(separator: "\t", omittingEmptySubsequences: false)
            guard f.count >= 9, let press = Double(f[5]) else { continue }
            let section = String(f[1])
            if bySection[section] == nil { order.append(section); bySection[section] = (String(f[2]), []) }
            bySection[section]!.1.append((press, String(f[7])))
        }
        var p = AaltoParticipant(id: id, sentences: [])
        for section in order {
            guard let (sentence, keys) = bySection[section] else { continue }
            var events: [KeyEvent] = []
            for (time, letter) in keys.sorted(by: { $0.0 < $1.0 }) {
                if letter == "BKSP" { events.append(.backspace(at: time)); continue }
                if letter.count == 1 {
                    let ch = Character(letter)
                    events.append(KeyEvent(keyCode: 0, text: letter, time: time, shift: ch.isUppercase))
                } else if letter.hasPrefix("ARW") || letter == "HOME" || letter == "END" || letter == "DEL" {
                    events.append(KeyEvent(keyCode: 0x7B, text: "", time: time))
                }
                // SHIFT, CAPS_LOCK and other modifiers are already reflected in the letters.
            }
            p.sentences.append((sentence, events, uncorrected(intended: sentence, raw: events)))
        }
        return p
    }

    /// What the fingers produced before any correction: replay the log, and put back each run of
    /// erased keys in place of what was retyped for it (aligned by length, ±1 for a dropped or extra key).
    static func uncorrected(intended: String, raw: [KeyEvent]) -> TypedSentence? {
        struct K { var e: KeyEvent; var slip: Bool }
        var stack: [K] = []
        var episodes: [(pos: Int, erased: [K])] = []
        var i = 0
        while i < raw.count {
            let e = raw[i]
            if e.keyCode == KeyEvent.backspaceKeyCode {
                var erased: [K] = []
                while i < raw.count && raw[i].keyCode == KeyEvent.backspaceKeyCode {
                    if let k = stack.popLast() { erased.insert(k, at: 0) }
                    i += 1
                }
                if !erased.isEmpty { episodes.append((stack.count, erased)) }
                continue
            }
            if KeyEvent.navigationKeyCodes.contains(e.keyCode) { return nil }
            stack.append(K(e: e, slip: false))
            i += 1
        }
        var w = stack
        for ep in episodes.reversed() {
            guard ep.pos <= w.count else { return nil }
            let k = ep.erased.count
            let tail = Array(w[ep.pos...])
            let erasedText = ep.erased.map(\.e.text).joined()
            var bestLen = min(k, tail.count), bestDist = Int.max, bestScore = Int.max
            for len in [k, k + 1, k - 1] where len >= 0 && len <= tail.count {
                let retyped = tail.prefix(len).map(\.e.text).joined()
                let d = Engine.editDistance(Array(erasedText.utf8), Array(retyped.utf8))
                // Same tie-break as the engine: retyped keys ending with the erased ones mean a dropped letter.
                let score = d * 2 - (len > k && retyped.hasSuffix(erasedText) ? 1 : 0)
                if score < bestScore { bestScore = score; bestDist = d; bestLen = len }
            }
            if bestDist == 0 { continue }
            let restored = ep.erased.map { K(e: $0.e, slip: true) }
            w = Array(w[..<ep.pos]) + restored + Array(tail[bestLen...])
        }
        // Keys keep their own times; drop any later key that now sits before an earlier one.
        var events: [KeyEvent] = []
        var typedWords: [String] = [], slipKeys: [Int] = []
        var cur = "", curSlips = 0
        var last = -Double.infinity
        for k in w {
            var e = k.e
            if e.time < last { e.time = last + 120 }
            last = e.time
            events.append(e)
            if Alphabet.code(e.text.unicodeScalars.first ?? " ") != nil, e.text.unicodeScalars.count == 1 {
                cur += e.text; if k.slip { curSlips += 1 }
            } else if !cur.isEmpty {
                typedWords.append(cur); slipKeys.append(curSlips); cur = ""; curSlips = 0
            }
        }
        if !cur.isEmpty { typedWords.append(cur); slipKeys.append(curSlips) }
        let intendedWords = screenWords(intended)
        let typedNorm = typedWords.map(normalizeWord)
        // A slipped or doubled space changes the word count; those sentences can't be aligned word by word.
        guard intendedWords.count == typedNorm.filter({ !$0.isEmpty }).count, typedNorm.allSatisfy({ !$0.isEmpty }) else { return nil }
        return TypedSentence(events: events, intended: intendedWords, typed: typedWords, slipKeys: slipKeys)
    }
}

// MARK: - Command

enum BenchCommand {
    static func run(_ args: Arguments) throws {
        let source = args.positional.dropFirst().first ?? "synthetic"
        var config = DecoderConfig()
        if let path = args.value("--config"), let data = FileManager.default.contents(atPath: path) {
            config = try JSONDecoder().decode(DecoderConfig.self, from: data)
        }
        let base = try Models.load(args, config: config)
        let rss = Memory.residentMB()
        let wanted = args.value("--variants").map { Set($0.split(separator: ",").map(String.init)) }
        var all = Variant.all(tuned: config)
        let presetsURL = Models.directory(args).appendingPathComponent("presets.json")
        if let data = FileManager.default.contents(atPath: presetsURL.path),
           let presets = try? JSONDecoder().decode([String: DecoderConfig].self, from: data) {
            for (name, id) in [("balanced", "V4·B"), ("eager", "V4·E")] {
                if let c = presets[name] { all.append(Variant(id: id, label: "V4, \(name) preset", mode: .wordEnd, config: c, params: ChannelParams())) }
            }
        }
        let variants = all.filter { wanted?.contains($0.id) ?? true }
        let limit = Int(args.value("--limit") ?? "") ?? 0

        if args.has("--tune") { try Tune.run(args, base: base); return }
        if args.has("--select") { try Select.run(args, base: base); return }

        let runners = variants.map { Runner(base: base, variant: $0) }
        var dataset: [String: Any] = [:]
        var shadow = EngineStats()
        var shadowTruth = Tally()

        switch source {
        case "aalto":
            let dir = URL(fileURLWithPath: args.value("--aalto") ?? "data/aalto/files", isDirectory: true)
            var files = try FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)
                .filter { $0.lastPathComponent.hasSuffix("_keystrokes.txt") }.sorted { $0.path < $1.path }
            if let only = args.value("--only") { files = files.filter { $0.lastPathComponent.hasPrefix(only) } }
            // Participants split by id: "dev" is for looking at errors, "test" is only ever reported.
            let split = args.value("--split") ?? "test"
            if split != "all" {
                files = files.filter { f in
                    let id = UInt64(f.lastPathComponent.split(separator: "_").first ?? "0") ?? 0
                    let dev = ((id &* 0x9E3779B97F4A7C15) >> 33) % 2 == 0
                    return split == "dev" ? dev : !dev
                }
            }
            if limit > 0 { files = Array(files.prefix(limit)) }
            var participants = 0, sentences = 0, aligned = 0
            let trace = ProcessInfo.processInfo.environment["TRACE_FILES"] != nil
            for (n, f) in files.enumerated() {
                if trace { FileHandle.standardError.write("\(f.lastPathComponent)\n".data(using: .utf8)!) }
                guard let p = Aalto.load(f) else { continue }
                participants += 1
                for r in runners { r.newParticipant() }
                // The shadow-mode check: the app's own estimate, from the raw log with its backspaces.
                var d = base; d.channel = ChannelModel(params: ChannelParams())
                let shadowEngine = Engine(decoder: d, mode: .shadow, personal: PersonalState(salt: 7))
                for s in p.sentences {
                    sentences += 1
                    _ = shadowEngine.handle(KeyEvent(keyCode: 0x24, text: "\n", time: (s.raw.first?.time ?? 0) - 500))
                    for e in s.raw { _ = shadowEngine.handle(e) }
                    _ = shadowEngine.handle(KeyEvent(keyCode: 0x24, text: "\n", time: (s.raw.last?.time ?? 0) + 300))
                    guard let u = s.uncorrected else { continue }
                    aligned += 1
                    for r in runners { r.run(u) }
                }
                shadowEngine.flush()
                shadow.add(shadowEngine.stats)
                if n % 200 == 199 { FileHandle.standardError.write("  \(n + 1) participants…\n".data(using: .utf8)!) }
            }
            if let v4 = runners.first(where: { $0.variant.id == "V4" }) { shadowTruth = v4.tally }
            dataset = ["name": "Aalto 136M Keystrokes (laptop, QWERTY sample, \(args.value("--split") ?? "test") split)", "participants": participants,
                       "sentences": sentences, "alignedSentences": aligned]
        default:
            let sents = try Synthetic.sentences(args, limit: limit > 0 ? limit : 8_000)
            let typed = Synthetic.typed(sents, seed: 11)
            for (i, s) in typed.enumerated() {
                if i % 15 == 0 { for r in runners { r.newParticipant() } }
                for r in runners { r.run(s) }
            }
            dataset = ["name": "Synthetic slips on held-out Tatoeba sentences", "sentences": typed.count]
        }

        let report = Report(dataset: dataset, runners: runners, memoryMB: rss, shadow: source == "aalto" ? (shadow, shadowTruth) : nil, config: config)
        print(report.markdown)
        if let out = args.value("--json") { try report.json().write(to: URL(fileURLWithPath: out)) }
        if let out = args.value("--markdown") { try report.markdown.write(toFile: out, atomically: true, encoding: .utf8) }
    }
}

enum Memory {
    static func residentMB() -> Double {
        var info = mach_task_basic_info()
        var count = mach_msg_type_number_t(MemoryLayout<mach_task_basic_info>.size / MemoryLayout<natural_t>.size)
        let kr = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), $0, &count) }
        }
        return kr == KERN_SUCCESS ? Double(info.resident_size) / 1_048_576 : 0
    }
}

struct Report {
    let dataset: [String: Any]
    let runners: [Runner]
    let memoryMB: Double
    let shadow: (EngineStats, Tally)?
    let config: DecoderConfig

    var markdown: String {
        var s = "### \(dataset["name"] ?? "")\n\n"
        let meta = dataset.filter { $0.key != "name" }.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)" }.joined(separator: " · ")
        s += meta + "\n\n"
        s += "| ID | Variant | Mode | Slips fixed | Slip keys fixed | Wrong fixes / 1,000 words | Missed | p99 latency | Words |\n"
        s += "| --- | --- | --- | ---: | ---: | ---: | ---: | ---: | ---: |\n"
        for r in runners {
            let t = r.tally
            let p99 = r.variant.mode == nil ? "–" : String(format: "%.0f µs", Tally.percentile(t.latencies, 0.99))
            s += String(format: "| %@ | %@ | %@ | %.1f%% | %.1f%% | %.2f | %d | %@ | %d |\n",
                        r.variant.id, r.variant.label, r.variant.modeLabel, t.fixedShare * 100, t.keyShare * 100,
                        t.wrongPerThousand, t.missed, p99, t.words)
        }
        for (id, label, reason) in Variant.notRun { s += "| \(id) | \(label) | – | not run | | | | | \(reason) |\n" }
        s += String(format: "\nResident memory with both models loaded: %.0f MB.\n", memoryMB)
        if let (sh, truth) = shadow {
            s += String(format: "\nShadow-mode check (V4 settings, raw logs with backspaces): the app's own estimate is %.1f%% of slips caught, %.2f confirmed wrong fixes per 1,000 words and %.2f more it can't confirm (non-words the typist kept), over %d words. The reconstructed ground truth says %.1f%% and %.2f.\n",
                        sh.caughtShare * 100, sh.confirmedWrongPerThousand, Double(sh.unconfirmed) * 1000 / Double(max(sh.words, 1)), sh.words, truth.fixedShare * 100, truth.wrongPerThousand)
        }
        for r in runners where !r.missKinds.isEmpty {
            s += "\n\(r.variant.id) misses: " + r.missKinds.sorted { $0.value > $1.value }.map { "\($0.key) \($0.value)" }.joined(separator: " · ") + "\n"
            if !r.missSamples.isEmpty { s += r.missSamples.joined(separator: "  ") + "\n" }
        }
        for r in runners where !r.tally.examples.isEmpty {
            s += "\n<details><summary>\(r.variant.id) wrong-fix examples</summary>\n\n" + r.tally.examples.map { "- \($0)" }.joined(separator: "\n") + "\n\n</details>\n"
        }
        return s
    }

    func json() throws -> Data {
        var variants: [[String: Any]] = []
        for r in runners {
            let t = r.tally
            variants.append([
                "id": r.variant.id, "label": r.variant.label, "mode": r.variant.modeLabel,
                "words": t.words, "slips": t.slips, "fixed": t.fixed, "missed": t.missed,
                "wrongOnSlip": t.wrongOnSlip, "wrongOnCorrect": t.wrongOnCorrect,
                "fixedShare": t.fixedShare, "keyShare": t.keyShare, "wrongPer1000": t.wrongPerThousand,
                "latencyP50us": r.variant.mode == nil ? NSNull() : Tally.percentile(t.latencies, 0.5),
                "latencyP99us": r.variant.mode == nil ? NSNull() : Tally.percentile(t.latencies, 0.99),
                "latencyMaxUs": r.variant.mode == nil ? NSNull() : Tally.percentile(t.latencies, 1.0),
                "boundaryP99us": r.variant.mode == nil ? NSNull() : Tally.percentile(t.boundaryLatencies, 0.99),
                "skippedSentences": t.skipped
            ])
        }
        var root: [String: Any] = [
            "generated": ISO8601DateFormatter().string(from: Date()),
            "dataset": dataset,
            "memoryMB": memoryMB,
            "variants": variants,
            "notRun": Variant.notRun.map { ["id": $0.0, "label": $0.1, "reason": $0.2] }
        ]
        if let (sh, truth) = shadow {
            root["shadowCheck"] = ["estimatedCaughtShare": sh.caughtShare, "estimatedWrongPer1000": sh.confirmedWrongPerThousand,
                                   "unconfirmedPer1000": Double(sh.unconfirmed) * 1000 / Double(max(sh.words, 1)),
                                   "words": sh.words, "truthCaughtShare": truth.fixedShare, "truthWrongPer1000": truth.wrongPerThousand]
        }
        let enc = JSONEncoder(); enc.outputFormatting = [.sortedKeys]
        root["config"] = (try? JSONSerialization.jsonObject(with: enc.encode(config))) ?? [:]
        return try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys])
    }
}


/// Chooses the presets on the Aalto *dev* split: every setting in a small grid is scored on real typing,
/// and each preset is the best catch rate under its wrong-fix cap. The test split is never read here.
enum Select {
    static func run(_ args: Arguments, base: Decoder) throws {
        let dir = URL(fileURLWithPath: args.value("--aalto") ?? "data/aalto/files", isDirectory: true)
        let files = try FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)
            .filter { $0.lastPathComponent.hasSuffix("_keystrokes.txt") }.sorted { $0.path < $1.path }
            .filter { f in
                let id = UInt64(f.lastPathComponent.split(separator: "_").first ?? "0") ?? 0
                return ((id &* 0x9E3779B97F4A7C15) >> 33) % 2 == 0
            }
        let sentences: [TypedSentence] = files.compactMap { Aalto.load($0) }.flatMap { $0.sentences.compactMap(\.uncorrected) }
        print("Dev split: \(files.count) people, \(sentences.count) aligned sentences")

        var grid: [DecoderConfig] = []
        for lambda in [0.6, 0.8, 1.0] {
            for margin in [2.0, 4.0, 6.0] {
                for posterior in [0.9, 0.95, 0.97, 0.98, 0.99] {
                    for distant in [log(0.003), log(0.006), log(0.015)] {
                        var c = base.config
                        c.lambda = lambda; c.wordEndMargin = margin; c.minPosterior = posterior
                        c.distantLogRate = distant; c.unexplainedLogScore = -21; c.twoEditExtraMargin = 3
                        grid.append(c)
                    }
                }
            }
        }
        let all = concurrentMap(grid) { config -> (DecoderConfig, Tally) in
            let r = Runner(base: base, variant: Variant(id: "S", label: "select", mode: .wordEnd, config: config, params: ChannelParams()))
            for s in sentences { r.run(s) }
            return (config, r.tally)
        }
        var frontier: [(DecoderConfig, Tally)] = []
        for r in all.sorted(by: { $0.1.wrongPerThousand < $1.1.wrongPerThousand }) where r.1.fixedShare > (frontier.last?.1.fixedShare ?? -1) {
            frontier.append(r)
        }
        for (c, t) in frontier {
            print(String(format: "    %.2f wrong / 1,000 → %.1f%% fixed  (λ %.1f, margin %.1f, posterior %.2f, distant %.3f)",
                         t.wrongPerThousand, t.fixedShare * 100, c.lambda, c.wordEndMargin, c.minPosterior, exp(c.distantLogRate)))
        }
        var presets: [String: DecoderConfig] = [:]
        for (name, cap) in [("careful", 0.7), ("balanced", 1.5), ("eager", 3.0)] {
            if let best = all.filter({ $0.1.wrongPerThousand <= cap }).max(by: { $0.1.fixedShare < $1.1.fixedShare }) {
                presets[name] = best.0
                print(String(format: "  %@ (≤ %.1f on dev): %.1f%% fixed, %.2f wrong / 1,000", name, cap, best.1.fixedShare * 100, best.1.wrongPerThousand))
            }
        }
        guard let careful = presets["careful"] else { print("Nothing met the careful cap; presets unchanged."); return }
        let enc = JSONEncoder(); enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        try enc.encode(careful).write(to: Models.directory(args).appendingPathComponent("config.json"))
        try enc.encode(presets).write(to: Models.directory(args).appendingPathComponent("presets.json"))
        print("Wrote config.json and presets.json")
    }
}
