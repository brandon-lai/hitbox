import Foundation
import SQLite3

/// Everything Hitbox keeps, in one local SQLite file: counts, hashes, and the words you've made yours.
/// No typed text, no network. The file and its folder are readable by you alone.
public final class PersonalStore: @unchecked Sendable {
    private var db: OpaquePointer?
    private let lock = NSLock()
    public let url: URL

    public struct Day: Sendable, Equatable {
        public var day: String
        public var mode: String
        public var preset: String
        public var stats: EngineStats

        public init(day: String, mode: String, preset: String, stats: EngineStats) {
            self.day = day
            self.mode = mode
            self.preset = preset
            self.stats = stats
        }
    }

    public init(url: URL) throws {
        self.url = url
        let dir = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        guard sqlite3_open_v2(url.path, &db, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX, nil) == SQLITE_OK else {
            throw NSError(domain: "Hitbox.Store", code: 1, userInfo: [NSLocalizedDescriptionKey: "Couldn't open \(url.path)"])
        }
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        exec("""
        PRAGMA journal_mode = WAL;
        CREATE TABLE IF NOT EXISTS state (key TEXT PRIMARY KEY, value BLOB NOT NULL);
        CREATE TABLE IF NOT EXISTS your_words (word TEXT PRIMARY KEY, added REAL NOT NULL);
        CREATE TABLE IF NOT EXISTS daily (day TEXT NOT NULL, mode TEXT NOT NULL, preset TEXT NOT NULL, stats BLOB NOT NULL,
                                          PRIMARY KEY (day, mode, preset));
        """)
    }

    deinit { sqlite3_close(db) }

    @discardableResult
    private func exec(_ sql: String) -> Bool {
        sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK
    }

    private func withStatement<T>(_ sql: String, _ body: (OpaquePointer) -> T) -> T? {
        lock.lock(); defer { lock.unlock() }
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else { return nil }
        defer { sqlite3_finalize(stmt) }
        return body(stmt)
    }

    private static let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    private func bind(_ stmt: OpaquePointer, _ i: Int32, _ s: String) { sqlite3_bind_text(stmt, i, s, -1, Self.transient) }
    private func bind(_ stmt: OpaquePointer, _ i: Int32, _ d: Data) {
        _ = d.withUnsafeBytes { sqlite3_bind_blob(stmt, i, $0.baseAddress, Int32(d.count), Self.transient) }
    }

    private func blob(_ stmt: OpaquePointer, _ i: Int32) -> Data {
        guard let p = sqlite3_column_blob(stmt, i) else { return Data() }
        return Data(bytes: p, count: Int(sqlite3_column_bytes(stmt, i)))
    }

    private func text(_ stmt: OpaquePointer, _ i: Int32) -> String {
        sqlite3_column_text(stmt, i).map { String(cString: $0) } ?? ""
    }

    // MARK: Personal model

    public func loadPersonal() -> PersonalState? {
        withStatement("SELECT value FROM state WHERE key = 'personal'") { stmt in
            sqlite3_step(stmt) == SQLITE_ROW ? try? JSONDecoder().decode(PersonalState.self, from: blob(stmt, 0)) : nil
        } ?? nil
    }

    public func savePersonal(_ p: PersonalState) {
        guard let data = try? JSONEncoder().encode(p) else { return }
        _ = withStatement("INSERT OR REPLACE INTO state (key, value) VALUES ('personal', ?)") { stmt in
            bind(stmt, 1, data)
            return sqlite3_step(stmt)
        }
    }

    // MARK: Your words

    public func yourWords() -> [String] {
        withStatement("SELECT word FROM your_words ORDER BY word COLLATE NOCASE") { stmt in
            var out: [String] = []
            while sqlite3_step(stmt) == SQLITE_ROW { out.append(text(stmt, 0)) }
            return out
        } ?? []
    }

    public func addYourWord(_ word: String) {
        _ = withStatement("INSERT OR IGNORE INTO your_words (word, added) VALUES (?, ?)") { stmt in
            bind(stmt, 1, word)
            sqlite3_bind_double(stmt, 2, Date().timeIntervalSince1970)
            return sqlite3_step(stmt)
        }
    }

    public func removeYourWord(_ word: String) {
        _ = withStatement("DELETE FROM your_words WHERE word = ?") { stmt in
            bind(stmt, 1, word)
            return sqlite3_step(stmt)
        }
    }

    // MARK: Daily numbers

    public func saveDay(_ d: Day) {
        guard let data = try? JSONEncoder().encode(d.stats) else { return }
        _ = withStatement("INSERT OR REPLACE INTO daily (day, mode, preset, stats) VALUES (?, ?, ?, ?)") { stmt in
            bind(stmt, 1, d.day); bind(stmt, 2, d.mode); bind(stmt, 3, d.preset); bind(stmt, 4, data)
            return sqlite3_step(stmt)
        }
    }

    public func days() -> [Day] {
        withStatement("SELECT day, mode, preset, stats FROM daily ORDER BY day") { stmt in
            var out: [Day] = []
            while sqlite3_step(stmt) == SQLITE_ROW {
                if let stats = try? JSONDecoder().decode(EngineStats.self, from: blob(stmt, 3)) {
                    out.append(Day(day: text(stmt, 0), mode: text(stmt, 1), preset: text(stmt, 2), stats: stats))
                }
            }
            return out
        } ?? []
    }

    public func day(_ day: String, mode: String, preset: String) -> EngineStats? {
        days().first { $0.day == day && $0.mode == mode && $0.preset == preset }?.stats
    }

    /// Totals per mode and preset across every day kept.
    public func totals() -> [String: EngineStats] {
        var out: [String: EngineStats] = [:]
        for d in days() { out["\(d.mode)/\(d.preset)", default: EngineStats()].add(d.stats) }
        return out
    }

    // MARK: Your data

    public func export() -> Data {
        struct Export: Encodable {
            let note = "Everything Hitbox keeps on this Mac. Counts and hashes only, plus the words you made yours."
            let yourWords: [String]
            let days: [DayExport]
            let personal: PersonalState?
        }
        struct DayExport: Encodable { let day, mode, preset: String; let stats: EngineStats }
        let e = Export(yourWords: yourWords(), days: days().map { DayExport(day: $0.day, mode: $0.mode, preset: $0.preset, stats: $0.stats) },
                       personal: loadPersonal())
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        return (try? enc.encode(e)) ?? Data()
    }

    public func eraseEverything() {
        lock.lock(); defer { lock.unlock() }
        exec("DELETE FROM state; DELETE FROM your_words; DELETE FROM daily; VACUUM;")
    }
}
