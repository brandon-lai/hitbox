import AppKit
import HitboxCore

/// Apple's spell checker as the last word on whether something you typed is already a word.
/// It also knows the words you've taught macOS. Only consulted when a fix is about to happen.
final class SpellCheckValidator: WordValidator, @unchecked Sendable {
    private let lock = NSLock()
    private var cache: [String: Bool] = [:]

    init() { _ = NSSpellChecker.shared }

    func isValid(_ word: String) -> Bool {
        lock.lock(); defer { lock.unlock() }
        if let hit = cache[word] { return hit }
        let miss = NSSpellChecker.shared.checkSpelling(of: word, startingAt: 0, language: "en", wrap: false, inSpellDocumentWithTag: 0, wordCount: nil)
        let ok = miss.location == NSNotFound
        if cache.count > 20_000 { cache.removeAll() }
        cache[word] = ok
        return ok
    }
}

/// Owns the engine. The event-tap thread calls `handle`; the main thread reads snapshots and changes settings.
final class EngineHost {
    struct Snapshot {
        var mode: Mode
        var preset: String
        var stats: EngineStats
        var presets: [String: EngineStats]
        var loaded: Bool
    }

    enum Inactive: Equatable { case paused, app(String), secureInput, layout(String) }

    private let lock = NSLock()
    private var engine: Engine?
    private let queue = DispatchQueue(label: "hitbox.shadow", qos: .userInitiated)
    private var paused = Settings.shared.paused
    private var offInFront: String?
    private var secureInput = false
    private var unsupportedLayout: String?
    private(set) var presets: [String: DecoderConfig] = [:]
    private var today = EngineHost.dayKey()
    /// Words learned on the key path, not yet written. Guarded by `lock`.
    private var learned: [String] = []
    /// What was last written, so an idle Mac doesn't rewrite the same rows every 30 seconds. Main thread only.
    private var savedDays: [String: EngineStats] = [:]
    private var savedPersonal: PersonalState?
    let store: PersonalStore?
    /// Called on the main thread after a word is rewritten, with the word as now shown.
    var onFix: ((String) -> Void)?
    var onLoaded: (() -> Void)?

    static let presetOrder = ["careful", "balanced", "eager"]

    convenience init() {
        // The self-test and the renderer never touch your real store.
        let test = ProcessInfo.processInfo.environment["HITBOX_SELFTEST"] != nil
        self.init(storeURL: test ? FileManager.default.temporaryDirectory.appendingPathComponent("hitbox-test-\(UUID().uuidString).sqlite") : nil)
    }

    init(storeURL: URL?) {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Hitbox", isDirectory: true)
        store = try? PersonalStore(url: storeURL ?? dir.appendingPathComponent("hitbox.sqlite"))
    }

    static var storeFolder: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Hitbox", isDirectory: true)
    }

    static func dayKey(_ date: Date = Date()) -> String {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: date)
    }

    static func modelDirectory() -> URL {
        if let env = ProcessInfo.processInfo.environment["HITBOX_MODELS"] { return URL(fileURLWithPath: env, isDirectory: true) }
        return Bundle.main.resourceURL ?? URL(fileURLWithPath: ".")
    }

    /// Models load off the main thread so the first keystroke after login is never held up.
    func load() {
        DispatchQueue.global(qos: .userInitiated).async { [self] in loadNow() }
    }

    func loadNow() {
        do {
            let dir = Self.modelDirectory()
                let words = try WordModel.load(from: dir.appendingPathComponent("words.bin"))
                let chars = try CharModel.load(from: dir.appendingPathComponent("chars.bin"))
                var presets: [String: DecoderConfig] = [:]
                if let data = FileManager.default.contents(atPath: dir.appendingPathComponent("presets.json").path) {
                    presets = (try? JSONDecoder().decode([String: DecoderConfig].self, from: data)) ?? [:]
                }
                if presets["careful"] == nil { presets["careful"] = DecoderConfig() }
                let settings = Settings.shared
                let preset = presets[settings.preset] != nil ? settings.preset : "careful"
                var decoder = Decoder(words: words, chars: chars, config: presets[preset]!)
                decoder.validator = SpellCheckValidator()
                var personal = store?.openPersonal() ?? PersonalState()
                personal.trim()
                decoder.channel = ChannelModel(personal: personal.confusion)
                let engine = Engine(decoder: decoder, mode: settings.mode, personal: personal)
                engine.setAlternates(Self.presetOrder.compactMap { name in presets[name].map { (name, $0) } })
                engine.onLearn = { [weak self] event in
                    guard let self, case .yourWord(let w) = event else { return }
                    // Called on the key path, under `lock`: the disk write waits for the main thread.
                    learned.append(w)
                    DispatchQueue.main.async { self.writeLearned() }
                }
                lock.lock()
                self.presets = presets
                self.engine = engine
                restoreToday(engine)
                lock.unlock()
                DispatchQueue.main.async { self.onLoaded?() }
        } catch {
            NSLog("Hitbox: couldn't load models from \(Self.modelDirectory().path): \(error)")
        }
    }

    private func restoreToday(_ engine: Engine) {
        guard let store else { return }
        let mode = engine.mode.rawValue, preset = Settings.shared.preset
        var alt: [String: EngineStats] = [:]
        for p in Self.presetOrder { alt[p] = store.day(today, mode: "shadow-preset", preset: p) }
        engine.restore(stats: store.day(today, mode: mode, preset: preset) ?? EngineStats(), alternates: alt)
    }

    // MARK: The hot path

    private var inactiveLocked: Inactive? {
        if paused { return .paused }
        if secureInput { return .secureInput }
        if let app = offInFront { return .app(app) }
        if let l = unsupportedLayout { return .layout(l) }
        return nil
    }

    /// Called on the event-tap thread for every key. In shadow mode the key goes straight through and the
    /// engine looks at a copy afterwards, so watching adds no input lag at all.
    func handle(_ e: KeyEvent) -> EngineAction {
        lock.lock()
        guard let engine else { lock.unlock(); return .pass }
        if inactiveLocked != nil { engine.reset(); lock.unlock(); return .pass }
        if engine.mode == .shadow {
            lock.unlock()
            queue.async { [self] in
                lock.lock()
                // Queued just before a switch to fixing: where this key landed is no longer known.
                if engine.mode == .shadow { _ = engine.handle(e) } else { engine.reset() }
                lock.unlock()
            }
            return .pass
        }
        let action = engine.handle(e)
        lock.unlock()
        if case .rewrite(_, let insert) = action, let onFix {
            let word = String(insert.prefix { $0.isLetter || $0 == "'" })
            if !word.isEmpty { DispatchQueue.main.async { onFix(word) } }
        }
        return action
    }

    /// Waits for shadow-mode work already queued (the self-test reads counts right after typing).
    func sync() { queue.sync {} }

    /// The caret moved or focus changed: forget the word in progress. When fixing, that happens before the
    /// next key is handled, so a fix can never land at the new caret. Shadow mode queues it behind its keys.
    func reset() {
        lock.lock()
        if let engine, engine.mode != .shadow {
            engine.reset()
            lock.unlock()
            return
        }
        lock.unlock()
        queue.async { [self] in
            lock.lock(); engine?.reset(); lock.unlock()
        }
    }

    private func writeLearned() {
        lock.lock(); let words = learned; learned = []; lock.unlock()
        for w in words { store?.addYourWord(w) }
    }

    // MARK: Settings from the main thread

    func set(paused: Bool) { lock.lock(); self.paused = paused; lock.unlock(); Settings.shared.paused = paused }
    func set(offInFront: String?) { lock.lock(); self.offInFront = offInFront; lock.unlock(); reset() }
    func set(secureInput: Bool) { lock.lock(); self.secureInput = secureInput; lock.unlock() }
    func set(unsupportedLayout: String?) { lock.lock(); self.unsupportedLayout = unsupportedLayout; lock.unlock() }

    var inactive: Inactive? { lock.lock(); defer { lock.unlock() }; return inactiveLocked }

    func setMode(_ mode: Mode) {
        sync()
        persist()
        lock.lock()
        if let engine {
            engine.setMode(mode)
            restoreToday(engine)
        }
        lock.unlock()
        Settings.shared.mode = mode
    }

    func setPreset(_ name: String) {
        persist()
        lock.lock()
        if let engine, let config = presets[name] {
            engine.decoder.config = config
            engine.setMode(engine.mode)
            Settings.shared.preset = name
            restoreToday(engine)
        }
        lock.unlock()
    }

    func snapshot() -> Snapshot {
        lock.lock(); defer { lock.unlock() }
        return Snapshot(mode: engine?.mode ?? Settings.shared.mode, preset: Settings.shared.preset,
                        stats: engine?.stats ?? EngineStats(), presets: engine?.alternateStats ?? [:], loaded: engine != nil)
    }

    /// Saves today's counts and your personal model when they changed. Rolls over at midnight. Main thread.
    func persist() {
        lock.lock()
        guard let engine, let store else { lock.unlock(); return }
        engine.personal.trim()
        let stats = engine.stats, alternates = engine.alternateStats, personal = engine.personal, mode = engine.mode
        let preset = Settings.shared.preset
        let day = today
        let now = Self.dayKey()
        if now != today {
            // Words still in memory count toward the new day when they settle. Settling them now would
            // split the word being typed, and its tail could be "fixed" as a word of its own.
            engine.resetStats()
            today = now
        }
        lock.unlock()
        var rows = [PersonalStore.Day(day: day, mode: mode.rawValue, preset: preset, stats: stats)]
        if mode == .shadow {
            rows += alternates.map { PersonalStore.Day(day: day, mode: "shadow-preset", preset: $0.key, stats: $0.value) }
        }
        for row in rows {
            let key = "\(row.day)|\(row.mode)|\(row.preset)"
            if savedDays[key] != row.stats, store.saveDay(row) { savedDays[key] = row.stats }
        }
        if now != day { savedDays = [:] }
        if personal != savedPersonal, store.savePersonal(personal) { savedPersonal = personal }
    }

    func forget(word: String) {
        lock.lock(); engine?.forget(word: word); let p = engine?.personal; lock.unlock()
        store?.removeYourWord(word)
        if let p, store?.savePersonal(p) == true { savedPersonal = p }
    }

    func adopt(word: String) {
        lock.lock(); engine?.adopt(word: word); let p = engine?.personal; lock.unlock()
        store?.addYourWord(word.lowercased())
        if let p, store?.savePersonal(p) == true { savedPersonal = p }
    }

    func eraseEverything() {
        sync()
        lock.lock()
        learned = []
        if let engine {
            engine.discard()
            engine.personal = PersonalState()
            engine.resetStats()
            engine.decoder.channel = ChannelModel()
            engine.setAlternates(Self.presetOrder.compactMap { name in presets[name].map { (name, $0) } })
        }
        lock.unlock()
        store?.eraseEverything()
        savedDays = [:]
        savedPersonal = nil
    }
}
