import Foundation
import HitboxCore

/// `hitbox-cli export-web --out site/public/model.bin --fixtures site/tests/parity.json`
///
/// Writes smaller models for the in-browser demo, plus decisions the Swift decoder makes with exactly those
/// models. The TypeScript port must reproduce every one of them (site/tests/parity.test.ts).
enum ExportWeb {
    static func run(_ args: Arguments) throws {
        let dir = Models.directory(args)
        let full = try WordModel.load(from: dir.appendingPathComponent("words.bin"))
        let fullChars = try CharModel.load(from: dir.appendingPathComponent("chars.bin"))
        let keep = min(Int(args.value("--words") ?? "") ?? 20_000, full.vocabularySize)
        let minPair = UInt32(args.value("--min-pair") ?? "") ?? 10
        let charOrder = Int(args.value("--char-order") ?? "") ?? 5
        let presets = try JSONDecoder().decode([String: DecoderConfig].self, from: Data(contentsOf: dir.appendingPathComponent("presets.json")))

        // Words: the most frequent `keep`, with their full-corpus statistics.
        let n = keep + 1
        let words = Array(full.words[0..<n])
        var keys: [UInt64] = [], counts: [UInt32] = []
        for (i, k) in full.bigramKeysForExport.enumerated() {
            let v = Int(k >> 32), w = Int(k & 0xFFFF_FFFF)
            if v < n && w < n && full.bigramCountsForExport[i] >= minPair { keys.append(k); counts.append(full.bigramCountsForExport[i]) }
        }
        let small = WordModel.make(words: words, unigram: Array(full.unigram[0..<n]), continuation: Array(full.continuationCounts[0..<n]),
                                   contextTotal: Array(full.contextTotals[0..<n]), contextFollowers: Array(full.contextFollowerCounts[0..<n]),
                                   bigramKeys: keys, bigramCounts: counts, listed: Array(full.listed[0..<n]))

        // Characters: the shorter contexts of the full model, recounted.
        let smallChars = fullChars.truncated(order: charOrder, minCount: { $0 >= 3 ? 12 : 1 })

        var out = BinaryBlob()
        out.add("wordsText", Array(words.dropFirst().map { Alphabet.string($0) }.joined(separator: "\n").utf8))
        out.add("unigram", small.unigram)
        out.add("continuation", small.continuationCounts)
        out.add("contextTotal", small.contextTotals)
        out.add("contextFollowers", small.contextFollowerCounts)
        out.add("bigramV", small.bigramKeysForExport.map { UInt32($0 >> 32) })
        out.add("bigramW", small.bigramKeysForExport.map { UInt32($0 & 0xFFFF_FFFF) })
        out.add("bigramCount", small.bigramCountsForExport)
        out.add("listed", small.listed)
        // Web char keys fit 32 bits: (length << 20 | packed context) << 5 | next symbol.
        out.add("charKey", smallChars.webKeys)
        out.add("charCount", smallChars.webCounts)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let meta: [String: Any] = [
            "version": 1, "charOrder": charOrder, "words": keep,
            "presets": try JSONSerialization.jsonObject(with: encoder.encode(presets))
        ]
        let path = URL(fileURLWithPath: args.value("--out") ?? "site/public/model.bin")
        try FileManager.default.createDirectory(at: path.deletingLastPathComponent(), withIntermediateDirectories: true)
        try out.data(meta: meta).write(to: path)
        print(String(format: "Wrote %@: %d words, %d word pairs, %d character n-grams, %.2f MB",
                     path.path, keep, keys.count, smallChars.entryCount, Double(try Data(contentsOf: path).count) / 1_048_576))

        // Parity fixtures: synthetic slips over held-out sentences, decided by Swift with the small models.
        if let fixturePath = args.value("--fixtures") {
            let sentences = try Synthetic.sentences(args, limit: 300)
            let typed = Synthetic.typed(sentences, seed: 99)
            var cases: [[String: Any]] = []
            for preset in ["careful", "eager"] {
                let decoder = Decoder(words: small, chars: smallChars, config: presets[preset]!)
                for s in typed {
                    var previous: Int32? = WordModel.sentenceStart
                    var left: [Code] = [CharModel.space]
                    var keysSoFar: [Keystroke] = []
                    var start = true
                    for e in s.events {
                        if let scalar = e.text.unicodeScalars.first, let c = Alphabet.code(scalar) {
                            keysSoFar.append(Keystroke(c, down: e.time))
                            continue
                        }
                        if !keysSoFar.isEmpty {
                            let ctx = WordContext(previous: previous, left: Array(left.suffix(10)), capitalizedMidSentence: false)
                            let fix = decoder.decodeWord(keysSoFar, context: ctx)
                            let typedWord = Alphabet.string(keysSoFar.map(\.code))
                            cases.append([
                                "preset": preset, "typed": typedWord, "times": keysSoFar.map(\.down),
                                "previous": previous.map { Int($0) } ?? -1, "left": left.suffix(10).map { Int($0) },
                                "fix": fix.map { Alphabet.string($0.word) } ?? NSNull()
                            ])
                            let shown = fix?.word ?? keysSoFar.map(\.code)
                            previous = small.id(of: shown)
                            left += shown + [CharModel.space]
                            keysSoFar.removeAll()
                            _ = start
                            start = false
                        }
                        if [".", "!", "?"].contains(e.text) { previous = WordModel.sentenceStart }
                    }
                }
            }
            let data = try JSONSerialization.data(withJSONObject: ["cases": cases], options: [.sortedKeys])
            try data.write(to: URL(fileURLWithPath: fixturePath))
            let fixes = cases.filter { !($0["fix"] is NSNull) }.count
            print("Wrote \(cases.count) parity cases (\(fixes) with a fix) to \(fixturePath)")
        }
    }
}

/// A tiny container: a JSON header naming each section, then 4-byte-aligned little-endian arrays.
struct BinaryBlob {
    private var sections: [(String, String, Data)] = []

    mutating func add(_ name: String, _ values: [UInt32]) {
        sections.append((name, "u32", values.withUnsafeBufferPointer { Data(buffer: $0) }))
    }

    mutating func add(_ name: String, _ values: [UInt8]) {
        sections.append((name, "u8", Data(values)))
    }

    func data(meta: [String: Any]) throws -> Data {
        var body = Data()
        var index: [[String: Any]] = []
        for (name, type, bytes) in sections {
            while body.count % 4 != 0 { body.append(0) }
            index.append(["name": name, "type": type, "offset": body.count, "length": bytes.count])
            body.append(bytes)
        }
        var header = meta
        header["sections"] = index
        var json = try JSONSerialization.data(withJSONObject: header, options: [.sortedKeys])
        while (json.count + 4) % 4 != 0 { json.append(0x20) }
        var out = Data()
        var length = UInt32(json.count).littleEndian
        withUnsafeBytes(of: &length) { out.append(contentsOf: $0) }
        out.append(json)
        out.append(body)
        return out
    }
}
