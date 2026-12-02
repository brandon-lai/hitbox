import SQLite3
import XCTest
@testable import HitboxCore

/// A small, fixed model so every test is deterministic and needs no downloads.
enum Fixture {
    static let corpus = """
    The quick brown fox jumps over the lazy dog.
    I think the report is ready for you to send.
    Can you send me the report by tomorrow morning?
    We went to the store because we were hungry.
    She said that the meeting was moved to Monday.
    Thank you for the help with the project this week.
    The weather is nice and the sun is out today.
    He wants to know what time the train leaves.
    They were happy because the team won the game.
    Please let me know if you have any questions about this.
    I will call you when I get home tonight.
    The book is on the table next to the window.
    We need to finish the work before the end of the day.
    It was the best day of the year for the whole family.
    Do you want to have dinner with us on Friday?
    The children played in the garden all afternoon.
    My friends and I watched a movie last night.
    The letter arrived this morning with good news.
    Your message was clear and the answer is yes.
    I have been waiting for the bus for an hour.
    """

    static let model: (WordModel, CharModel) = {
        var words = WordModelBuilder()
        var chars = CharModelBuilder(order: 5)
        for _ in 0..<4 {
            for line in corpus.split(separator: "\n") {
                words.add(sentence: String(line))
                chars.add(text: String(line))
            }
        }
        return (words.build(minCount: 2, minPairCount: 1), chars.build(minCount: { _ in 1 }))
    }()

    static func decoder(_ tweak: (inout DecoderConfig) -> Void = { _ in }) -> Decoder {
        var config = DecoderConfig()
        config.minTargetCount = 1
        config.unlistedTargetCount = 1
        config.unexplainedLogScore = DecoderConfig.off
        tweak(&config)
        return Decoder(words: model.0, chars: model.1, config: config)
    }

    static func engine(_ mode: Mode = .wordEnd, _ tweak: (inout DecoderConfig) -> Void = { _ in }) -> Engine {
        let e = Engine(decoder: decoder(tweak), mode: mode, personal: PersonalState(salt: 1))
        // A caret at the start of a fresh line: the next word's start is known.
        _ = e.handle(KeyEvent(keyCode: 0x24, text: "\n", time: 0))
        return e
    }
}

/// Plays text into an engine and keeps the screen the way an app would show it.
final class Screen {
    let engine: Engine
    var text = ""
    var time = 1_000.0
    var actions: [EngineAction] = []

    init(_ engine: Engine) { self.engine = engine }

    @discardableResult
    func type(_ s: String, gap: Double = 150) -> Screen {
        for ch in s {
            time += gap
            press(KeyEvent(keyCode: 0, text: String(ch), time: time, shift: ch.isUppercase), typed: String(ch))
        }
        return self
    }

    @discardableResult
    func backspace() -> Screen {
        time += 150
        press(.backspace(at: time), typed: nil)
        return self
    }

    func press(_ e: KeyEvent, typed: String?) {
        let a = engine.handle(e)
        actions.append(a)
        switch a {
        case .pass:
            if let typed { text += typed } else if !text.isEmpty { text.removeLast() }
        case .replace(let r): text += r
        case .suppress: break
        case .rewrite(let delete, let insert):
            text.removeLast(min(delete, text.count))
            text += insert
        }
    }
}

final class LayoutTests: XCTestCase {
    let layout = KeyboardLayout.macBookUS

    func code(_ c: Character) -> Code { Alphabet.code(c)! }

    func testNeighboursFollowTheStaggeredRows() {
        let e = Set(layout.neighbors[Int(code("e"))].map { Character(Alphabet.scalar($0)) })
        XCTAssertEqual(e, ["w", "r", "s", "d"])
        XCTAssertTrue(layout.areNeighbors(code("g"), code("b")))
        XCTAssertFalse(layout.areNeighbors(code("q"), code("t")), "the anchor rule: distant keys are never swapped")
        XCTAssertFalse(layout.areNeighbors(code("a"), code("l")))
    }

    func testSubstitutionSharesFavourSideNeighbours() {
        let e = Int(code("e"))
        XCTAssertGreaterThan(layout.substitutionShare[e][Int(code("w"))], layout.substitutionShare[e][Int(code("s"))])
        XCTAssertEqual(layout.substitutionShare[e].reduce(0, +), 1, accuracy: 1e-9)
    }

    func testVirtualKeycodesRoundTrip() {
        XCTAssertEqual(layout.virtualKeycodes[Int(code("a"))], 0x00)
        XCTAssertEqual(layout.code(forVirtualKeycode: 0x0E), code("e"))
    }
}

final class ChannelTests: XCTestCase {
    let channel = ChannelModel()

    func testSwappedPairBeatsTwoSubstitutions() {
        let keys = Keystroke.untimed("teh")
        XCTAssertGreaterThan(channel.logLikelihood(typed: keys, intended: Alphabet.codes("the")!),
                             channel.logLikelihood(typed: keys, intended: Alphabet.codes("ten")!))
    }

    func testDistantKeysCannotExplainEachOther() {
        XCTAssertEqual(channel.logLikelihood(typed: Keystroke.untimed("qhat"), intended: Alphabet.codes("that")!), -.infinity)
    }

    func testAFastRepeatLooksLikeABounce() {
        let t = Alphabet.codes("the")!
        let fast = [Keystroke(t[0], down: 0), Keystroke(t[1], down: 150), Keystroke(t[1], down: 170), Keystroke(t[2], down: 320)]
        let slow = [Keystroke(t[0], down: 0), Keystroke(t[1], down: 150), Keystroke(t[1], down: 300), Keystroke(t[2], down: 450)]
        XCTAssertGreaterThan(channel.logLikelihood(typed: fast, intended: t), channel.logLikelihood(typed: slow, intended: t))
    }

    func testOrdinaryRolloverIsNotASlip() {
        // Keys held together but pressed 90 ms apart: normal fast typing, no timing boost.
        let t = Alphabet.codes("the")!
        let keys = [Keystroke(t[0], down: 0, up: 140), Keystroke(t[1], down: 90, up: 200), Keystroke(t[2], down: 180)]
        XCTAssertEqual(channel.logLikelihood(typed: keys, intended: t), 3 * channel.logMatchProbability, accuracy: 1e-9)
    }

    func testPersonalCountsShiftSubstitutionShares() {
        var counts = ConfusionCounts()
        for _ in 0..<40 { counts.record(typed: Alphabet.code(Character("s"))!, meant: Alphabet.code(Character("e"))!) }
        let learned = ChannelModel(personal: counts)
        let e = Alphabet.code(Character("e"))!, s = Alphabet.code(Character("s"))!
        XCTAssertGreaterThan(learned.logSubstitution(typed: s, intended: e), channel.logSubstitution(typed: s, intended: e))
    }
}

final class DecoderTests: XCTestCase {
    func fix(_ word: String, after previous: String? = nil, _ tweak: (inout DecoderConfig) -> Void = { _ in }) -> String? {
        let d = Fixture.decoder(tweak)
        let prev = previous.flatMap { d.words.id(of: Alphabet.codes($0)!) } ?? WordModel.sentenceStart
        return d.decodeWord(Keystroke.untimed(word), context: WordContext(previous: prev)).map { Alphabet.string($0.word) }
    }

    func testFixesTheFourKindsOfSlip() {
        XCTAssertEqual(fix("teh"), "the")            // swapped pair
        XCTAssertEqual(fix("becuase", after: "store"), "because")
        XCTAssertEqual(fix("repot", after: "the"), "report")   // dropped key
        XCTAssertEqual(fix("tooday", after: "out"), "today")   // extra key
        XCTAssertEqual(fix("morninf", after: "tomorrow"), "morning")   // neighbour
    }

    func testLeavesRealWordsAndProtectedWordsAlone() {
        XCTAssertNil(fix("form"), "real-word errors are off by default")
        var d = Fixture.decoder()
        d.protected.insert(Alphabet.codes("rhe")!)
        XCTAssertNil(d.decodeWord(Keystroke.untimed("rhe"), context: WordContext()))
    }

    func testNeverReachesPastTheNeighbours() {
        let found = Fixture.decoder().candidates(Keystroke.untimed("qhat"), maxEdits: 1).map { Fixture.model.0.string($0.id) }
        XCTAssertFalse(found.contains("that"))
        XCTAssertTrue(found.contains("what"))
    }

    func testTheValidatorHasTheLastWord() {
        struct Everything: WordValidator { func isValid(_ word: String) -> Bool { true } }
        var d = Fixture.decoder()
        d.validator = Everything()
        XCTAssertNil(d.decodeWord(Keystroke.untimed("teh"), context: WordContext()))
    }

    func testRevertsRaiseTheBar() {
        struct Reverted: PersonalView {
            func isYourWord(_ hash: UInt64) -> Bool { false }
            func reverts(of typed: UInt64, to fix: UInt64) -> Int { 5 }
        }
        let d = Fixture.decoder()
        XCTAssertNotNil(d.decodeWord(Keystroke.untimed("teh"), context: WordContext()))
        XCTAssertNil(d.decodeWord(Keystroke.untimed("teh"), context: WordContext(), personal: Reverted()))
    }

    func testWordsOnlyADistantKeyAwayHoldAFixBack() {
        // "pook" is one neighbour away from "book", but one distant key away from "took" and "look"…
        let d = Fixture.decoder { $0.distantLogRate = log(0.5); $0.minPosterior = 0.9 }
        XCTAssertNotNil(d.distantScore(Keystroke.untimed("pook"), context: WordContext()))
        XCTAssertNil(d.distantScore(Keystroke.untimed("qiuck"), context: WordContext()), "nothing a distant key away")
    }

    func testCapitalisedWordsMidSentenceNeedMore() {
        let d = Fixture.decoder { $0.capitalizedExtraMargin = 100 }
        XCTAssertNil(d.decodeWord(Keystroke.untimed("teh"), context: WordContext(capitalizedMidSentence: true)))
    }

    func testDecisionIsWellUnderTheLatencyBudget() throws {
        let d = Fixture.decoder()
        let keys = Keystroke.untimed("becuase")
        // Measured as the app runs it, at the event tap's user-interactive QoS, and by the budget's own
        // statistic, p99. CPU time, not wall time: a busy machine can pause any thread mid-decision, which
        // says nothing about the decoder. Up to five rounds of 200 absorb the rest of the noise.
        let qos = qos_class_self()
        pthread_set_qos_class_self_np(QOS_CLASS_USER_INTERACTIVE, 0)
        defer { pthread_set_qos_class_self_np(qos == QOS_CLASS_UNSPECIFIED ? QOS_CLASS_DEFAULT : qos, 0) }
        for _ in 0..<20 { _ = d.decodeWord(keys, context: WordContext()) }
        var best = UInt64.max, cpu: UInt64 = 0, wall: UInt64 = 0
        for _ in 0..<5 where best >= 2_000_000 {
            var times: [UInt64] = []
            let start = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
            for _ in 0..<200 {
                let t = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
                _ = d.decodeWord(keys, context: WordContext())
                times.append(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - t)
            }
            wall += clock_gettime_nsec_np(CLOCK_UPTIME_RAW) - start
            cpu += times.reduce(0, +)
            best = min(best, times.sorted()[Int(Double(times.count) * 0.99)])
        }
        // A thread kept off the CPU most of the time shares its core with so much work that every decision
        // slows as well, so the timing says nothing about the decoder.
        try XCTSkipIf(best >= 2_000_000 && cpu * 2 < wall,
                      "Too busy to time the decoder: this thread ran \(cpu * 100 / max(wall, 1))% of the time.")
        XCTAssertLessThan(Double(best) / 1e6, 2.0)
    }
}

final class EngineTests: XCTestCase {
    func testFixesAtWordEndAndKeepsTheBoundary() {
        let s = Screen(Fixture.engine()).type("teh ")
        XCTAssertEqual(s.text, "the ")
        XCTAssertEqual(s.actions.last, .rewrite(delete: 3, insert: "the "))
        XCTAssertEqual(s.engine.stats.fixes, 1)
    }

    func testKeepsTheTypedCase() {
        XCTAssertEqual(Screen(Fixture.engine()).type("Teh ").text, "The ")
        XCTAssertEqual(Screen(Fixture.engine()).type("TEH ").text, "THE ")
    }

    func testOneBackspaceUndoesAFixAndLocksTheWord() {
        let s = Screen(Fixture.engine()).type("teh ").backspace()
        XCTAssertEqual(s.text, "teh")
        XCTAssertEqual(s.actions.last, .rewrite(delete: 4, insert: "teh"))
        s.type(" ")
        XCTAssertEqual(s.text, "teh ", "a word you restored is never fixed again in place")
        XCTAssertEqual(s.engine.stats.reverts, 1)
    }

    func testABackspaceLaterIsJustABackspace() {
        let s = Screen(Fixture.engine()).type("teh d").backspace()
        XCTAssertEqual(s.text, "the ")
        XCTAssertEqual(s.engine.stats.reverts, 0)
    }

    func testHandsOffWhileAModifierIsHeld() {
        let e = Fixture.engine()
        let s = Screen(e)
        s.time += 100
        XCTAssertEqual(e.handle(KeyEvent(keyCode: 0, text: "t", time: s.time, command: true)), .pass)
        // The shortcut may have moved the caret, so the next word's start is unknown: no fix.
        s.type("teh ")
        XCTAssertEqual(s.text, "teh ")
        s.type("teh ")
        XCTAssertEqual(s.text, "teh the ", "fixes resume once a new word starts")
    }

    func testCaretMovesResetTheWord() {
        let e = Fixture.engine()
        let s = Screen(e).type("te")
        _ = e.handle(KeyEvent(keyCode: 0x7B, text: "", time: s.time + 100))
        s.type("h ")
        XCTAssertEqual(s.text, "teh ")
    }

    func testShadowModeChangesNothingAndCountsWhatItWouldHaveDone() {
        let e = Fixture.engine(.shadow)
        let s = Screen(e)
        s.type("I think teh")
        s.backspace().backspace().type("he report is ready ")
        e.flush()
        XCTAssertTrue(s.actions.allSatisfy { $0 == .pass })
        XCTAssertEqual(s.text, "I think the report is ready ")
        XCTAssertEqual(e.stats.slips, 1)
        XCTAssertEqual(e.stats.caught, 1, "you fixed teh by hand; the decoder would have fixed it")
        XCTAssertEqual(e.stats.wouldBeWrong, 0)
    }

    func testShadowCountsAWouldBeFixOfAWordYouKept() {
        let e = Fixture.engine(.shadow)
        Screen(e).type("we went to teh store ")
        e.flush()
        XCTAssertEqual(e.stats.wouldBeWrong, 0)
        XCTAssertEqual(e.stats.unconfirmed, 1, "you kept teh: maybe a slip you missed, maybe a word you meant")
        XCTAssertGreaterThan(e.stats.wrongPerThousand(shadow: true), 0, "the gate counts it as wrong, to be safe")
    }

    func testShadowScoresOtherPresetsSideBySide() {
        let e = Fixture.engine(.shadow)
        var never = e.decoder.config
        never.wordEndMargin = 1_000
        e.setAlternates([("never", never), ("same", e.decoder.config)])
        Screen(e).type("I think teh").backspace().backspace().type("he report ")
        e.flush()
        XCTAssertEqual(e.alternateStats["same"]?.caught, 1)
        XCTAssertEqual(e.alternateStats["never"]?.missed, 1)
    }

    func testUncorrectedReconstruction() {
        let k = { (c: Character) in Engine.Edit.key(Keystroke(Alphabet.code(c)!)) }
        let final = Keystroke.untimed("the")
        let (u, wrong) = Engine.uncorrected(edits: [k("t"), k("w"), .erase, k("h"), k("e")], final: final)
        XCTAssertEqual(Alphabet.string(u.map(\.code)), "twe")
        XCTAssertEqual(wrong, 1)
        let (dropped, _) = Engine.uncorrected(edits: [k("t"), k("e"), .erase, k("h"), k("e")], final: final)
        XCTAssertEqual(Alphabet.string(dropped.map(\.code)), "te")
    }

    func testWordsYouKeepTypingBecomeYours() {
        let e = Fixture.engine(.shadow)
        var learned: [String] = []
        e.onLearn = { if case .yourWord(let w) = $0 { learned.append(w) } }
        Screen(e).type("we need zorbix today. we need zorbix today. we need zorbix today. ")
        e.flush()
        XCTAssertEqual(learned, ["zorbix"])
        XCTAssertTrue(e.personal.isYourWord(wordHash(Alphabet.codes("zorbix")!, salt: 1)))
    }

    func testUndoingTheSameFixTwiceMakesTheWordYours() {
        let e = Fixture.engine()
        var learned: [String] = []
        e.onLearn = { if case .yourWord(let w) = $0 { learned.append(w) } }
        let s = Screen(e)
        s.type("teh ").backspace().type(". teh ").backspace()
        XCTAssertEqual(learned, ["teh"])
        s.type(". teh ")
        XCTAssertTrue(s.text.hasSuffix("teh "))
    }

    func testKeystrokeModeDropsABounceAndUndoesWithOneBackspace() {
        let e = Fixture.engine(.keystroke) { $0.keystrokeDeadPrefix = 0.01 }
        let s = Screen(e).type("th")
        s.time += 20
        s.press(KeyEvent(keyCode: 0, text: "h", time: s.time), typed: "h")
        XCTAssertEqual(s.actions.last, .suppress)
        XCTAssertEqual(s.text, "th")
        s.type("e ")
        XCTAssertEqual(s.text, "the ")
    }

    func testKeystrokeModeSwapsADeadPrefixToALiveNeighbour() {
        let e = Fixture.engine(.keystroke) { $0.keystrokeMargin = 1; $0.keystrokeDeadPrefix = 0.01 }
        let s = Screen(e).type("th")
        s.type("w")
        XCTAssertEqual(s.actions.last, .replace("e"))
        s.backspace()
        XCTAssertEqual(s.text, "thw", "one backspace puts back the key you pressed")
    }

    func testASymbolAfterASwapNeverReachesTheDecoder() {
        let e = Fixture.engine(.keystroke) { $0.keystrokeMargin = 1; $0.keystrokeDeadPrefix = 0.01 }
        let s = Screen(e).type("thw4 ")
        XCTAssertEqual(s.actions.last, .pass)
    }

    func testStatsStayCountsOnly() throws {
        let e = Fixture.engine()
        Screen(e).type("teh report ")
        let data = try JSONEncoder().encode(e.stats) + JSONEncoder().encode(e.personal)
        let text = String(decoding: data, as: UTF8.self)
        XCTAssertFalse(text.contains("report"))
        XCTAssertFalse(text.contains("teh"))
    }

    func testSwitchingModesMidWordNeverFixesItsTail() {
        for (head, tail) in [("r", "eport"), ("w", "ent")] {
            let e = Fixture.engine()
            let s = Screen(e).type("we \(head)")
            e.setMode(.wordEnd)
            s.type("\(tail) ")
            XCTAssertEqual(s.text, "we \(head)\(tail) ", "the rest of a word is not a word")
        }
    }

    func testErasingDropsTheWordsInMemoryWithoutLearningThem() {
        let e = Fixture.engine(.shadow)
        var learned: [String] = []
        e.onLearn = { if case .yourWord(let w) = $0 { learned.append(w) } }
        Screen(e).type("we need zorbix today. we need zorbix today. we need zorbix")
        e.discard()
        e.flush()
        XCTAssertEqual(learned, [])
    }
}

/// Raw SQLite: builds stores the way older versions wrote them, and reads what is really on disk.
enum SQL {
    static func run(_ url: URL, _ sql: String) throws {
        var db: OpaquePointer?
        defer { sqlite3_close(db) }
        var error: UnsafeMutablePointer<CChar>?
        guard sqlite3_open(url.path, &db) == SQLITE_OK, sqlite3_exec(db, sql, nil, nil, &error) == SQLITE_OK else {
            let message = error.map { String(cString: $0) } ?? "open failed"
            sqlite3_free(error)
            throw NSError(domain: "SQL", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
        }
    }

    static func rows(_ url: URL, _ sql: String) -> [[Data]] {
        var db: OpaquePointer?, stmt: OpaquePointer?
        defer { sqlite3_finalize(stmt); sqlite3_close(db) }
        guard sqlite3_open(url.path, &db) == SQLITE_OK, sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
        var out: [[Data]] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            out.append((0..<sqlite3_column_count(stmt)).map { i in
                guard let p = sqlite3_column_blob(stmt, i) else { return Data() }
                return Data(bytes: p, count: Int(sqlite3_column_bytes(stmt, i)))
            })
        }
        return out
    }

    static func int(_ url: URL, _ sql: String) -> Int? {
        rows(url, sql).first?.first.flatMap { Int(String(decoding: $0, as: UTF8.self)) }
    }
}


final class StoreTests: XCTestCase {
    func testRoundTripsCountsAndYourWords() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let url = dir.appendingPathComponent("hitbox.sqlite")
        let store = try PersonalStore(url: url)
        var p = PersonalState(salt: 9)
        p.yourWords.insert(42)
        p.confusion.record(typed: 1, meant: 2)
        store.savePersonal(p)
        store.addYourWord("zorbix")
        var stats = EngineStats(); stats.words = 12; stats.caught = 3
        store.saveDay(.init(day: "2026-11-28", mode: "shadow", preset: "careful", stats: stats))

        let again = try PersonalStore(url: url)
        XCTAssertEqual(again.loadPersonal(), p)
        XCTAssertEqual(again.yourWords(), ["zorbix"])
        XCTAssertEqual(again.day("2026-11-28", mode: "shadow", preset: "careful")?.caught, 3)
        let mode = try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int
        XCTAssertEqual(mode, 0o600, "only you can read it")

        again.eraseEverything()
        XCTAssertNil(again.loadPersonal())
        XCTAssertTrue(again.yourWords().isEmpty)
        try? FileManager.default.removeItem(at: dir)
    }

    func testErasingLeavesNoCopyInAnyFile() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("hitbox.sqlite")
        // One word already checkpointed into the database file, one still only in the write-ahead log.
        do { try PersonalStore(url: url).addYourWord("quixotrel") }
        let store = try PersonalStore(url: url)
        store.addYourWord("zanzibark")
        let files = ["", "-wal", "-shm"].map { URL(fileURLWithPath: url.path + $0) }
        func everyByte() -> Data { files.reduce(into: Data()) { $0 += (try? Data(contentsOf: $1)) ?? Data() } }
        for word in ["quixotrel", "zanzibark"] {
            XCTAssertNotNil(everyByte().range(of: Data(word.utf8)), "the check can see \(word) before erasing")
        }
        for file in files where FileManager.default.fileExists(atPath: file.path) {
            let mode = try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int
            XCTAssertEqual(mode, 0o600, "\(file.lastPathComponent) is readable by you alone")
        }

        store.eraseEverything()
        let after = everyByte()
        for word in ["quixotrel", "zanzibark"] {
            XCTAssertNil(after.range(of: Data(word.utf8)), "\(word) is still on disk after erasing")
        }
    }

    /// A store exactly as Hitbox 0.1.0 wrote it: its tables, and JSON captured from its encoder.
    func testOpensAStoreWrittenBy0_1_0() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent("hitbox.sqlite")
        var rows = Array(repeating: Array(repeating: "0", count: 27), count: 27)
        rows[4][22] = "3"
        let counts: [String] = rows.map { "[" + $0.joined(separator: ",") + "]" }
        let personal = #"{"wordReverts":[5029296464651451395,1],"reverts":[16418831058349466584,1],"yourWords":[2603113503769251270,5672328168587495598],"pending":[5581236103131666096,2],"salt":18000000000000000001,"confusion":{"counts":["#
            + counts.joined(separator: ",") + #"]},"doubleIntervals":[88.5,120]}"#
        let stats = #"{"fixes":3,"caught":2,"slips":9,"caughtKeys":3,"words":240,"missed":4,"slipKeys":11,"keystrokes":1200,"keySwaps":1,"unconfirmed":2,"reverts":1,"wouldFix":5,"activeTypingMs":183250.5,"wouldBeWrong":1,"backspaces":61,"editedFixes":1}"#
        try SQL.run(url, """
        PRAGMA journal_mode = WAL;
        CREATE TABLE state (key TEXT PRIMARY KEY, value BLOB NOT NULL);
        CREATE TABLE your_words (word TEXT PRIMARY KEY, added REAL NOT NULL);
        CREATE TABLE daily (day TEXT NOT NULL, mode TEXT NOT NULL, preset TEXT NOT NULL, stats BLOB NOT NULL,
                            PRIMARY KEY (day, mode, preset));
        INSERT INTO state VALUES ('personal', CAST('\(personal)' AS BLOB));
        INSERT INTO your_words VALUES ('kubernetes', 1764369079.5), ('natalie', 1764369080.5);
        INSERT INTO daily VALUES ('2026-11-28', 'wordEnd', 'careful', CAST('\(stats)' AS BLOB)),
                                 ('2026-11-28', 'shadow-preset', 'eager', CAST('\(stats)' AS BLOB));
        """)
        XCTAssertEqual(SQL.int(url, "PRAGMA user_version"), 0)

        let store = try PersonalStore(url: url)
        var expected = PersonalState(salt: 18_000_000_000_000_000_001)
        let hash = { (w: String) in wordHash(Alphabet.codes(w)!, salt: expected.salt) }
        expected.yourWords = [hash("kubernetes"), hash("natalie")]
        expected.pending = [hash("zorblax"): 2]
        expected.reverts = [PersonalState.revertKey(hash("teh"), hash("the")): 1]
        expected.wordReverts = [hash("teh"): 1]
        for _ in 0..<3 { expected.confusion.record(typed: Alphabet.codes("w")![0], meant: Alphabet.codes("e")![0]) }
        expected.doubleIntervals = [88.5, 120]
        XCTAssertEqual(store.openPersonal(), expected, "same words, same hashes: the salt and the hash survive")
        XCTAssertEqual(store.loadPersonal(), expected, "opening it rewrote nothing")
        XCTAssertEqual(store.yourWords(), ["kubernetes", "natalie"])
        var day = EngineStats()
        day.keystrokes = 1200; day.backspaces = 61; day.words = 240; day.activeTypingMs = 183_250.5; day.fixes = 3
        day.keySwaps = 1; day.reverts = 1; day.editedFixes = 1; day.slips = 9; day.slipKeys = 11; day.caught = 2
        day.caughtKeys = 3; day.missed = 4; day.wouldBeWrong = 1; day.unconfirmed = 2; day.wouldFix = 5
        XCTAssertEqual(store.day("2026-11-28", mode: "wordEnd", preset: "careful"), day)
        XCTAssertEqual(store.totals()["shadow-preset/eager"], day)
        XCTAssertEqual(SQL.int(url, "PRAGMA user_version"), Int(PersonalStore.schemaVersion))
    }

    func testASaveThisVersionCantReadIsKeptAsideNotOverwritten() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("hitbox.sqlite")
        _ = try PersonalStore(url: url)
        let unreadable = #"{"yourWords":[42]}"#
        try SQL.run(url, "INSERT OR REPLACE INTO state VALUES ('personal', CAST('\(unreadable)' AS BLOB))")

        let store = try PersonalStore(url: url)
        let fresh = store.openPersonal()
        XCTAssertTrue(fresh.yourWords.isEmpty)
        XCTAssertEqual(store.loadPersonal(), fresh)
        XCTAssertEqual(Array(store.setAsidePersonal().values), [Data(unreadable.utf8)])
        let export = try JSONSerialization.jsonObject(with: store.export()) as? [String: Any]
        XCTAssertEqual((export?["unreadable"] as? [String: String])?.values.first, unreadable, "you can still see it")
        XCTAssertEqual(store.openPersonal(), fresh, "set aside once")
        XCTAssertEqual(store.setAsidePersonal().count, 1)
        store.eraseEverything()
        XCTAssertTrue(store.setAsidePersonal().isEmpty)
    }

    func testASaveThatCantBeSetAsideIsNeverOverwritten() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("hitbox.sqlite")
        _ = try PersonalStore(url: url)
        let unreadable = Data(#"{"yourWords":[42]}"#.utf8)
        // As if the disk were full: the copy that sets it aside can't be written.
        try SQL.run(url, """
        INSERT OR REPLACE INTO state VALUES ('personal', CAST('{"yourWords":[42]}' AS BLOB));
        CREATE TRIGGER no_room BEFORE INSERT ON state WHEN NEW.key LIKE 'personal.unreadable.%'
        BEGIN SELECT RAISE(ABORT, 'disk full'); END;
        """)
        let saved = { SQL.rows(url, "SELECT value FROM state WHERE key = 'personal'").first?.first }

        let store = try PersonalStore(url: url)
        var learned = store.openPersonal()
        learned.yourWords.insert(7)
        XCTAssertFalse(store.savePersonal(learned), "the only copy isn't overwritten")
        XCTAssertEqual(saved(), unreadable)

        try SQL.run(url, "DROP TRIGGER no_room")
        do {
            let nextLaunch = try PersonalStore(url: url)
            XCTAssertTrue(nextLaunch.openPersonal().yourWords.isEmpty)
            XCTAssertEqual(Array(nextLaunch.setAsidePersonal().values), [unreadable], "set aside once it can be")
            XCTAssertTrue(nextLaunch.savePersonal(learned))
        }
        store.eraseEverything()
        XCTAssertTrue(store.savePersonal(learned), "after erasing there's nothing left to protect")
        XCTAssertEqual(store.loadPersonal(), learned)
    }

    func testSavesFromOlderAndNewerVersionsDecode() throws {
        let decode = { (json: String) in Data(json.utf8) }
        let p = try JSONDecoder().decode(PersonalState.self, from: decode(#"{"salt":7,"yourWords":[42],"addedLater":{"x":1}}"#))
        XCTAssertEqual(p.salt, 7)
        XCTAssertEqual(p.yourWords, [42])
        XCTAssertTrue(p.pending.isEmpty)
        XCTAssertEqual(p.confusion, ConfusionCounts())
        let s = try JSONDecoder().decode(EngineStats.self, from: decode(#"{"words":5,"addedLater":true}"#))
        XCTAssertEqual(s.words, 5)
        XCTAssertEqual(s.activeTypingMs, 0)
        let odd = try JSONDecoder().decode(ConfusionCounts.self, from: decode(#"{"counts":[[0,9],[1]]}"#))
        XCTAssertEqual(odd.counts.count, Alphabet.size)
        XCTAssertTrue(odd.counts.allSatisfy { $0.count == Alphabet.size })
        XCTAssertEqual(odd.total, 10)
        _ = ChannelModel(personal: odd)
        XCTAssertThrowsError(try JSONDecoder().decode(PersonalState.self, from: decode(#"{"yourWords":[42]}"#)), "no salt, no meaning")
    }

    func testLearningTablesStayBounded() {
        var p = PersonalState(salt: 1)
        for i in 0..<12_000 { p.pending[UInt64(i)] = i < 1_000 ? 2 : 1 }
        p.doubleIntervals = Array(repeating: 80, count: 300)
        p.trim()
        XCTAssertEqual(p.pending.count, PersonalState.pendingLimit * 3 / 4)
        XCTAssertTrue((0..<1_000).allSatisfy { p.pending[UInt64($0)] == 2 }, "the words seen most stay")
        XCTAssertEqual(p.doubleIntervals.count, 200)
        p.trim()
        XCTAssertEqual(p.pending.count, PersonalState.pendingLimit * 3 / 4, "under the limit, nothing more goes")
    }

    func testForgettingAWordLetsItBeFixedAgain() {
        let e = Fixture.engine()
        e.adopt(word: "teh")
        XCTAssertEqual(Screen(e).type("teh ").text, "teh ")
        e.forget(word: "teh")
        XCTAssertEqual(Screen(e).type("teh ").text, "the ")
    }
}
