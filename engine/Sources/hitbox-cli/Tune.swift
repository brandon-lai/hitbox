import Foundation
import HitboxCore

/// Grid search on the synthetic held-out set only. The real-typing benchmark (Aalto) never informs a
/// threshold, so its numbers stay an honest test, and the shipped defaults owe nothing to its licence.
enum Tune {
    static func run(_ args: Arguments, base: Decoder) throws {
        let sents = try Synthetic.sentences(args, limit: Int(args.value("--limit") ?? "") ?? 3_000)
        let typed = Synthetic.typed(sents, seed: 5)
        let budget = Double(args.value("--wrong-budget") ?? "") ?? 0.5

        func evaluate(_ config: DecoderConfig, mode: Mode) -> Tally {
            let v = Variant(id: "T", label: "tune", mode: mode, config: config, params: ChannelParams())
            let r = Runner(base: base, variant: v)
            for s in typed { r.run(s) }
            return r.tally
        }

        func search(_ grid: [DecoderConfig], mode: Mode) -> (DecoderConfig, Tally)? {
            var results = [(DecoderConfig, Tally)?](repeating: nil, count: grid.count)
            let lock = NSLock()
            DispatchQueue.concurrentPerform(iterations: grid.count) { i in
                let t = evaluate(grid[i], mode: mode)
                lock.lock(); results[i] = (grid[i], t); lock.unlock()
            }
            let all = results.compactMap { $0 }
            // The trade-off: the best fix rate reachable at each wrong-fix rate.
            var frontier: [(DecoderConfig, Tally)] = []
            for r in all.sorted(by: { $0.1.wrongPerThousand < $1.1.wrongPerThousand }) where r.1.fixedShare > (frontier.last?.1.fixedShare ?? -1) {
                frontier.append(r)
            }
            for (c, t) in frontier.prefix(12) {
                print(String(format: "    %.2f wrong / 1,000 → %.1f%% fixed  (λ %.1f, margin %.1f, posterior %.2f, two-edit +%.1f, unexplained %.0f, distant %.1f)",
                             t.wrongPerThousand, t.fixedShare * 100, c.lambda, c.wordEndMargin, c.minPosterior, c.twoEditExtraMargin, c.unexplainedLogScore, c.distantLogRate))
            }
            let ok = all.filter { $0.1.wrongPerThousand <= budget }
            return ok.max { a, b in a.1.fixedShare != b.1.fixedShare ? a.1.fixedShare < b.1.fixedShare : a.1.wrongPerThousand > b.1.wrongPerThousand }
        }

        var grid: [DecoderConfig] = []
        for lambda in [0.6, 0.8, 1.0, 1.3] {
            for margin in [2.0, 4.0, 6.0, 8.0, 10.0] {
                for posterior in [0.85, 0.95, 0.99] {
                    for twoEdit in [0.0, 3.0] {
                        for unexplained in [DecoderConfig.off, -21, -18] {
                            for distant in [DecoderConfig.off, log(0.002), log(0.006), log(0.015)] {
                                var c = base.config
                                c.lambda = lambda; c.wordEndMargin = margin; c.minPosterior = posterior
                                c.twoEditExtraMargin = twoEdit; c.unexplainedLogScore = unexplained; c.distantLogRate = distant
                                grid.append(c)
                            }
                        }
                    }
                }
            }
        }
        print("Word end: \(grid.count) settings on \(typed.count) synthetic sentences, wrong-fix budget \(budget) per 1,000 words")
        // Presets: the same search at a looser budget each, so shadow mode can show the trade-off on your typing.
        var presets: [String: DecoderConfig] = [:]
        var results = [(DecoderConfig, Tally)?](repeating: nil, count: grid.count)
        let lock = NSLock()
        DispatchQueue.concurrentPerform(iterations: grid.count) { i in
            let t = evaluate(grid[i], mode: .wordEnd)
            lock.lock(); results[i] = (grid[i], t); lock.unlock()
        }
        for (name, b) in [("careful", budget), ("balanced", budget * 2), ("eager", budget * 4)] {
            let ok = results.compactMap { $0 }.filter { $0.1.wrongPerThousand <= b }
            if let best = ok.max(by: { $0.1.fixedShare < $1.1.fixedShare }) {
                presets[name] = best.0
                print(String(format: "  preset %@ (≤ %.2f): %.1f%% fixed, %.2f wrong / 1,000", name, b, best.1.fixedShare * 100, best.1.wrongPerThousand))
            }
        }
        guard let (bestWord, wordTally) = search(grid, mode: .wordEnd) else { print("No setting met the budget."); return }
        print(String(format: "  λ %.1f, margin %.1f, posterior %.2f → %.1f%% slips fixed, %.2f wrong / 1,000",
                     bestWord.lambda, bestWord.wordEndMargin, bestWord.minPosterior, wordTally.fixedShare * 100, wordTally.wrongPerThousand))

        var kgrid: [DecoderConfig] = []
        for margin in [5.0, 8.0, 11.0, 14.0, 18.0] {
            for dead in [0.0005, 0.002, 0.01] {
                var c = bestWord
                c.keystrokeMargin = margin; c.keystrokeDeadPrefix = dead
                kgrid.append(c)
            }
        }
        var best = bestWord
        if let (bestKey, keyTally) = search(kgrid, mode: .keystroke) {
            best = bestKey
            print(String(format: "Keystroke: margin %.1f, dead prefix %.4f → %.1f%% slips fixed, %.2f wrong / 1,000",
                         bestKey.keystrokeMargin, bestKey.keystrokeDeadPrefix, keyTally.fixedShare * 100, keyTally.wrongPerThousand))
        } else {
            print("Keystroke: no setting met the budget; keeping defaults.")
        }
        // Real-word slips ("he" for "the") are the riskiest fixes: only on if they pay for themselves.
        var rgrid: [DecoderConfig] = []
        for margin in [6.0, 9.0, 12.0, 15.0, 18.0] {
            var c = best
            c.fixRealWords = true; c.realWordMargin = margin
            rgrid.append(c)
        }
        print("Real words:")
        if let (bestReal, realTally) = search(rgrid, mode: .wordEnd), realTally.fixedShare > wordTally.fixedShare + 0.01 {
            best.fixRealWords = true
            best.realWordMargin = bestReal.realWordMargin
            print(String(format: "  margin %.1f → %.1f%% slips fixed, %.2f wrong / 1,000", bestReal.realWordMargin, realTally.fixedShare * 100, realTally.wrongPerThousand))
        } else {
            print("  not worth it within the budget; off.")
        }
        best.keystrokeEnabled = false
        let enc = JSONEncoder(); enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        let out = Models.directory(args).appendingPathComponent("config.json")
        try enc.encode(best).write(to: out)
        presets["careful"] = best
        for k in presets.keys where k != "careful" { presets[k]!.keystrokeMargin = best.keystrokeMargin; presets[k]!.keystrokeEnabled = false }
        try enc.encode(presets).write(to: Models.directory(args).appendingPathComponent("presets.json"))
        print("Wrote \(out.path) and presets.json")
    }
}

/// `hitbox-cli latency`: the Phase 1 gate. Every key's decision time, word ends included.
enum LatencyCommand {
    static func run(_ args: Arguments) throws {
        let t0 = Date()
        var config = DecoderConfig()
        let configURL = Models.directory(args).appendingPathComponent("config.json")
        if let data = FileManager.default.contents(atPath: configURL.path) { config = try JSONDecoder().decode(DecoderConfig.self, from: data) }
        let base = try Models.load(args, config: config)
        let load = Date().timeIntervalSince(t0)
        let typed = Synthetic.typed(try Synthetic.sentences(args, limit: 2_000), seed: 3)
        for mode in [Mode.shadow, .wordEnd, .keystroke] {
            let r = Runner(base: base, variant: Variant(id: "L", label: "latency", mode: mode, config: config, params: ChannelParams()))
            for s in typed { r.run(s) }
            let t = r.tally
            print(String(format: "%@: %d keys · p50 %.1f µs · p99 %.1f µs · max %.0f µs · word ends p99 %.1f µs",
                         mode.rawValue, t.latencies.count, Tally.percentile(t.latencies, 0.5), Tally.percentile(t.latencies, 0.99),
                         Tally.percentile(t.latencies, 1.0), Tally.percentile(t.boundaryLatencies, 0.99)))
        }
        print(String(format: "Models loaded in %.2f s · resident %.0f MB", load, Memory.residentMB()))
    }
}
