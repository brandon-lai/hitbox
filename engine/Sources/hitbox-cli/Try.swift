import AppKit
import Foundation
import HitboxCore

/// Apple's spell checker as the last word on whether something you typed is already a word.
final class SpellCheckValidator: WordValidator, @unchecked Sendable {
    private let lock = NSLock()
    private var cache: [String: Bool] = [:]

    init() { _ = NSSpellChecker.shared }

    func isValid(_ word: String) -> Bool {
        lock.lock(); defer { lock.unlock() }
        if let hit = cache[word] { return hit }
        let miss = NSSpellChecker.shared.checkSpelling(of: word, startingAt: 0, language: "en", wrap: false, inSpellDocumentWithTag: 0, wordCount: nil)
        let ok = miss.location == NSNotFound
        if cache.count > 50_000 { cache.removeAll() }
        cache[word] = ok
        return ok
    }
}

enum Models {
    static func directory(_ args: Arguments) -> URL {
        URL(fileURLWithPath: args.value("--models") ?? "engine/Models", isDirectory: true)
    }

    static func load(_ args: Arguments, config: DecoderConfig = DecoderConfig(), params: ChannelParams = ChannelParams()) throws -> Decoder {
        let dir = directory(args)
        let words = try WordModel.load(from: dir.appendingPathComponent("words.bin"))
        let chars = try CharModel.load(from: dir.appendingPathComponent("chars.bin"))
        var d = Decoder(words: words, chars: chars, config: config, channel: ChannelModel(params: params))
        if !args.has("--no-spellcheck") { d.validator = SpellCheckValidator() }
        return d
    }
}

/// `hitbox-cli try "teh qiuck brwon fox"`: run text through a live-mode engine and print what it would show.
enum TryCommand {
    static func run(_ args: Arguments) throws {
        var config = DecoderConfig()
        if let path = args.value("--config"), let data = FileManager.default.contents(atPath: path) {
            config = try JSONDecoder().decode(DecoderConfig.self, from: data)
        }
        let decoder = try Models.load(args, config: config)
        let mode = Mode(rawValue: args.value("--mode") ?? "wordEnd") ?? .wordEnd
        let engine = Engine(decoder: decoder, mode: mode)
        var screen = ""
        var t = 0.0
        let input = args.positional.dropFirst().joined(separator: " ")
        // Start as if the field were empty and the caret had just landed at the start of a sentence.
        _ = engine.handle(KeyEvent(keyCode: 0x24, text: "\n", time: t))
        for ch in input + " " {
            t += 140
            let e = KeyEvent(keyCode: 0, text: String(ch), time: t, shift: ch.isUppercase)
            apply(engine.handle(e), typed: String(ch), to: &screen)
        }
        print(screen.trimmingCharacters(in: .whitespaces))
        if args.has("--explain") {
            var prev: Int32? = WordModel.sentenceStart
            for word in input.split(separator: " ").map(String.init) {
                let keys = Keystroke.untimed(word.lowercased())
                let typed = keys.map(\.code)
                let ctx = WordContext(previous: prev, typedText: word)
                let d = decoder
                let typedScore = d.channel.logLikelihood(typed: keys, intended: typed) + d.config.lambda * d.languageScore(id: d.words.id(of: typed), codes: typed, context: ctx)
                let cands = d.candidates(keys, maxEdits: typed.count <= d.config.shortWordLength ? 1 : 2).filter { d.fixTargets[Int($0.id)] }
                let scored = cands.map { c -> (String, Double) in
                    let codes = d.words.words[Int(c.id)]
                    return (d.words.string(c.id), d.channel.logLikelihood(typed: keys, intended: codes) + d.config.lambda * d.languageScore(id: c.id, codes: codes, context: ctx))
                }.sorted { $0.1 > $1.1 }.prefix(4)
                print(String(format: "%@  typed %.1f  ", word, typedScore) + scored.map { String(format: "%@ %.1f", $0.0, $0.1) }.joined(separator: " · "))
                prev = d.words.id(of: (d.decodeWord(keys, context: ctx)?.word) ?? typed)
            }
        }
        let s = engine.stats
        print("fixes \(s.fixes), key swaps \(s.keySwaps)")
    }

    static func apply(_ action: EngineAction, typed: String, to screen: inout String) {
        switch action {
        case .pass: screen += typed
        case .replace(let s): screen += s
        case .suppress: break
        case .rewrite(let delete, let insert):
            screen.removeLast(min(delete, screen.count))
            screen += insert
        }
    }
}
