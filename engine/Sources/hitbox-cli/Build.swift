import AppKit
import Foundation
import HitboxCore

/// `hitbox-cli build`: word and character models from the Tatoeba English sentences.
enum BuildCommand {
    static func run(_ args: Arguments) throws {
        let source = URL(fileURLWithPath: args.value("--tatoeba") ?? "data/raw/eng_sentences.tsv")
        let out = URL(fileURLWithPath: args.value("--out") ?? "engine/Models", isDirectory: true)
        let order = Int(args.value("--char-order") ?? "") ?? 7
        let maxVocabulary = Int(args.value("--vocabulary") ?? "") ?? 60_000
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)

        let started = Date()
        let text = try String(contentsOf: source, encoding: .utf8)
        var words = WordModelBuilder()
        var chars = CharModelBuilder(order: order)
        var held: [String] = []
        var trained = 0
        for line in text.split(separator: "\n", omittingEmptySubsequences: true) {
            let parts = line.split(separator: "\t", maxSplits: 2)
            guard parts.count == 3, let id = Int(parts[0]) else { continue }
            let sentence = String(parts[2])
            // A fixed 2% of sentences never reach the models: they are the synthetic tuning set.
            if Split.isHeldOut(id) { held.append(sentence); continue }
            words.add(sentence: sentence)
            chars.add(text: sentence)
            trained += 1
        }
        // Ask Apple's spell checker once per word, so corpus noise ("khea", "wordp") never becomes a fix.
        let built = words.build(maxVocabulary: maxVocabulary)
        let checker = NSSpellChecker.shared
        checker.setLanguage("en")
        var listed = [UInt8](repeating: 0, count: built.words.count)
        for id in 1..<built.words.count {
            let w = built.string(Int32(id))
            let miss = checker.checkSpelling(of: w, startingAt: 0, language: "en", wrap: false, inSpellDocumentWithTag: 0, wordCount: nil)
            listed[id] = miss.location == NSNotFound ? 1 : 0
        }
        let wordModel = built.withListed(listed)
        let charModel = chars.build()
        try wordModel.write(to: out.appendingPathComponent("words.bin"))
        try charModel.write(to: out.appendingPathComponent("chars.bin"))
        try held.joined(separator: "\n").write(to: out.appendingPathComponent("heldout.txt"), atomically: true, encoding: .utf8)

        let size = { (name: String) -> String in
            let bytes = (try? FileManager.default.attributesOfItem(atPath: out.appendingPathComponent(name).path)[.size] as? Int) ?? 0
            return String(format: "%.1f MB", Double(bytes) / 1_048_576)
        }
        print("Trained on \(trained) sentences, held out \(held.count).")
        print("words.bin: \(wordModel.vocabularySize) words (\(listed.filter { $0 == 1 }.count) in Apple's dictionary), \(size("words.bin"))")
        print("chars.bin: order \(order), \(charModel.entryCount) n-grams, \(size("chars.bin"))")
        print(String(format: "Built in %.1fs", Date().timeIntervalSince(started)))
    }
}

enum Split {
    static func isHeldOut(_ id: Int) -> Bool {
        var h = UInt64(id) &* 0x9E3779B97F4A7C15
        h ^= h >> 29
        return h % 50 == 0
    }
}
