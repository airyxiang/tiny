import Foundation
import SQLCipher
import CryptoKit

enum DatabaseError: Error, LocalizedError {
    case open(String)
    case statement(String)
    var errorDescription: String? {
        switch self { case .open(let s), .statement(let s): s }
    }
}

final class Database {
    private var handle: OpaquePointer?
    let path: URL
    private let lock = NSRecursiveLock()

    private let keyStore: ClipboardKeyStore
    private let keyDigest: SHA256.Digest

    static var defaultPath: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Tiny/tiny.db")
    }

    convenience init(path: URL? = nil, keyStore: ClipboardKeyStore = .database,
                     environment env: [String: String] = ProcessInfo.processInfo.environment) throws {
        let target: URL
        let source: URL?
        if let path {
            target = path
            source = nil
        } else if let custom = env["CLIP_PANEL_DB_PATH"] {
            target = URL(fileURLWithPath: NSString(string: custom).expandingTildeInPath)
            source = nil
        } else if let directory = env["CLIP_PANEL_DATA_DIR"] {
            target = URL(fileURLWithPath: NSString(string: directory).expandingTildeInPath).appendingPathComponent("tiny.db")
            source = nil
        } else {
            target = Self.defaultPath
            source = target.deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("DevBox/devbox.db")
        }
        try self.init(target: target, source: source, keyStore: keyStore,
                      legacyKey: { try ClipboardKeyStore.legacyClipboardKey().value() })
    }

    convenience init(target: URL, source: URL?, keyStore: ClipboardKeyStore,
                     legacyKey: () throws -> Data?) throws {
        let manager = FileManager.default
        let directory = target.deletingLastPathComponent()
        try manager.createDirectory(at: directory, withIntermediateDirectories: true,
                                    attributes: [.posixPermissions: 0o700])
        let exists = manager.fileExists(atPath: target.path)
        let backup = directory.appendingPathComponent("migration-backup.db")
        if !exists && source != nil && manager.fileExists(atPath: backup.path) {
            throw DatabaseError.open("Encrypted database missing. Restore tiny.db from a protected backup.")
        }
        let key: Data
        if let existing = try keyStore.lookup().value() {
            key = existing
        } else {
            guard !exists else { throw KeyFailure.missing }
            key = SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) }
            try keyStore.install(key)
        }
        if !exists {
            let staging = directory.appendingPathComponent(".tiny-\(UUID()).migrating")
            let legacy = source.flatMap { manager.fileExists(atPath: $0.path) ? $0 : nil }
            try Self.stage(at: staging, source: legacy, key: key, keyStore: keyStore, legacyKey: legacyKey)
            if legacy != nil { try manager.copyItem(at: staging, to: backup) }
            try manager.moveItem(at: staging, to: target)
        }
        try self.init(opening: target, key: key, keyStore: keyStore, create: false)
    }

    init(opening url: URL, key: Data, keyStore: ClipboardKeyStore, create: Bool) throws {
        path = url
        self.keyStore = keyStore
        keyDigest = SHA256.hash(data: key)
        guard key.count == 32 else { throw KeyFailure.unavailable }
        if create {
            let fd = Darwin.open(url.path, O_CREAT | O_EXCL | O_WRONLY, 0o600)
            guard fd >= 0 else { throw DatabaseError.open("Cannot create staging database") }
            Darwin.close(fd)
        }
        guard sqlite3_open_v2(url.path, &handle, SQLITE_OPEN_READWRITE | SQLITE_OPEN_URI | SQLITE_OPEN_FULLMUTEX, nil) == SQLITE_OK,
              key.withUnsafeBytes({ sqlite3_key(handle, $0.baseAddress, Int32($0.count)) }) == SQLITE_OK else {
            throw DatabaseError.open("Cannot open encrypted database")
        }
        var cipher = ""
        try query("PRAGMA cipher_version") { cipher = Self.columnString($0, 0) }
        guard !cipher.isEmpty else { throw DatabaseError.open("SQLCipher required") }
        try execute("PRAGMA temp_store=MEMORY; PRAGMA trusted_schema=OFF; PRAGMA synchronous=FULL; PRAGMA secure_delete=ON")
        if !create {
            var version = 0
            try query("PRAGMA application_id") { version = Int(sqlite3_column_int($0, 0)) }
            guard version == Self.applicationID else { throw DatabaseError.open("Unexpected database format") }
        }
    }

    deinit { sqlite3_close(handle) }

    func initializeSchema() throws {
        try execute("""
        CREATE TABLE IF NOT EXISTS clipboard_items (
          id INTEGER PRIMARY KEY, content TEXT NOT NULL, content_type TEXT NOT NULL,
          timestamp TEXT NOT NULL, tags TEXT, pinned INTEGER DEFAULT 0,
          encrypted INTEGER DEFAULT 0, content_hash TEXT
        );
        CREATE TABLE IF NOT EXISTS favorite_items (
          id INTEGER PRIMARY KEY, content TEXT NOT NULL, content_type TEXT NOT NULL,
          timestamp TEXT NOT NULL, tags TEXT, pinned INTEGER DEFAULT 0,
          encrypted INTEGER DEFAULT 0, content_hash TEXT
        );
        CREATE TABLE IF NOT EXISTS two_factor_secrets (
          id INTEGER PRIMARY KEY, name TEXT NOT NULL, secret TEXT NOT NULL,
          issuer TEXT, create_at DATETIME DEFAULT CURRENT_TIMESTAMP
        );
        CREATE TABLE IF NOT EXISTS app_settings (key TEXT PRIMARY KEY, value TEXT NOT NULL);
        CREATE TABLE IF NOT EXISTS clipboard_blobs (item_id INTEGER PRIMARY KEY, payload TEXT NOT NULL);
        CREATE TABLE IF NOT EXISTS image_text_extractions (
          content_hash TEXT PRIMARY KEY, extracted_text TEXT NOT NULL, engine TEXT NOT NULL,
          engine_version TEXT NOT NULL, updated_at TEXT NOT NULL
        );
        """)
        try execute("""
        CREATE INDEX IF NOT EXISTS history_order ON clipboard_items(CASE WHEN pinned=1 THEN 0 ELSE 1 END,timestamp DESC);
        CREATE INDEX IF NOT EXISTS favorites_order ON favorite_items(timestamp DESC);
        CREATE INDEX IF NOT EXISTS favorites_hash ON favorite_items(content_hash);
        """)
    }

    func transaction<T>(_ body: () throws -> T) throws -> T {
        lock.lock()
        defer { lock.unlock() }
        try execute("BEGIN IMMEDIATE")
        var committed = false
        defer { if !committed { try? execute("ROLLBACK") } }
        let result = try body()
        try execute("COMMIT")
        committed = true
        return result
    }

    func execute(_ sql: String) throws {
        lock.lock(); defer { lock.unlock() }
        var error: UnsafeMutablePointer<Int8>?
        guard sqlite3_exec(handle, sql, nil, nil, &error) == SQLITE_OK else {
            let message = error.map { String(cString: $0) } ?? "SQLite error"
            sqlite3_free(error)
            throw DatabaseError.statement(message)
        }
    }

    func query(_ sql: String, bindings: [(OpaquePointer) -> Void] = [], row: (OpaquePointer) -> Void) throws {
        lock.lock(); defer { lock.unlock() }
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &statement, nil) == SQLITE_OK else {
            throw DatabaseError.statement(String(cString: sqlite3_errmsg(handle)))
        }
        defer { sqlite3_finalize(statement) }
        for binding in bindings { binding(statement!) }
        var status = sqlite3_step(statement)
        while status == SQLITE_ROW {
            row(statement!)
            status = sqlite3_step(statement)
        }
        guard status == SQLITE_DONE else { throw DatabaseError.statement(String(cString: sqlite3_errmsg(handle))) }
    }

    @discardableResult func exec(_ sql: String, bindings: [(OpaquePointer) -> Void]) throws -> Int64 {
        lock.lock(); defer { lock.unlock() }
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &statement, nil) == SQLITE_OK else { throw DatabaseError.statement(String(cString: sqlite3_errmsg(handle))) }
        defer { sqlite3_finalize(statement) }
        for binding in bindings { binding(statement!) }
        guard sqlite3_step(statement) == SQLITE_DONE else { throw DatabaseError.statement(String(cString: sqlite3_errmsg(handle))) }
        return sqlite3_last_insert_rowid(handle)
    }

    static func text(_ index: Int32, _ value: String?) -> (OpaquePointer) -> Void {
        { statement in sqlite3_bind_text(statement, index, value ?? "", Int32(value?.utf8.count ?? 0), unsafeBitCast(-1, to: sqlite3_destructor_type.self)) }
    }
    static func int(_ index: Int32, _ value: Int64) -> (OpaquePointer) -> Void { { sqlite3_bind_int64($0, index, value) } }

    func setting(_ key: String) throws -> String? {
        var result: String?
        try query("SELECT value FROM app_settings WHERE key=?", bindings: [Self.text(1, key)]) { result = String(cString: sqlite3_column_text($0, 0)) }
        return result
    }
    func setSetting(_ key: String, _ value: String) throws { _ = try exec("INSERT INTO app_settings(key,value) VALUES(?,?) ON CONFLICT(key) DO UPDATE SET value=excluded.value", bindings: [Self.text(1,key), Self.text(2,value)]) }

    /// Python stores naive local-time `datetime.isoformat()` (microseconds omitted when zero).
    private static let timestampFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ss.SSSSSS"
        return formatter
    }()
    private static let timestampFormatterNoFraction: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
        return formatter
    }()

    static func formatTimestamp(_ date: Date) -> String { timestampFormatter.string(from: date) }

    private static let isoFormatter = ISO8601DateFormatter()
    private static let tagDecoder = JSONDecoder()

    static func parseTimestamp(_ text: String) -> Date {
        timestampFormatter.date(from: text)
            ?? timestampFormatterNoFraction.date(from: text)
            ?? isoFormatter.date(from: text)
            ?? Date()
    }

    static func decodeTags(_ stored: String) -> [String] {
        guard let data = stored.data(using: .utf8) else { return [] }
        if let tags = try? tagDecoder.decode([String].self, from: data) {
            return tags
        }
        if let tag = try? tagDecoder.decode(String.self, from: data) {
            return [tag]
        }
        return []
    }

    func loadItems(favorites: Bool = false, limit: Int? = nil, offset: Int = 0) throws -> [ClipboardItem] {
        let table = favorites ? "favorite_items" : "clipboard_items"
        let order = favorites ? "timestamp DESC" : "CASE WHEN pinned=1 THEN 0 ELSE 1 END,timestamp DESC"
        var result: [ClipboardItem] = []
        var sql = "SELECT id,content,content_type,timestamp,tags,pinned,encrypted,content_hash FROM \(table) ORDER BY \(order)"
        if let limit { sql += " LIMIT \(limit) OFFSET \(offset)" }
        try query(sql) { s in
            let content = Self.columnString(s, 1)
            let type = ClipboardContentType(rawValue: Self.columnString(s, 2)) ?? .text
            let tags = Self.decodeTags(Self.columnString(s, 4))
            result.append(ClipboardItem(
                id: sqlite3_column_int64(s, 0),
                content: (type == .image && !favorites) ? "" : content,
                contentType: type,
                timestamp: Self.parseTimestamp(Self.columnString(s, 3)),
                tags: tags,
                pinned: sqlite3_column_int(s, 5) != 0,
                encrypted: false,
                contentHash: sqlite3_column_text(s, 7).map { String(cString: $0) }
            ))
        }
        return result
    }

    func count(favorites: Bool = false) throws -> Int {
        var total = 0
        try query("SELECT COUNT(*) FROM \(favorites ? "favorite_items" : "clipboard_items")") { total = Int(sqlite3_column_int64($0, 0)) }
        return total
    }

    /// Updates metadata only; image payloads in `clipboard_blobs` are left untouched.
    func refreshTimestamp(_ item: ClipboardItem) throws {
        try exec("UPDATE clipboard_items SET timestamp=?,content_hash=? WHERE id=?",
                 bindings: [Self.text(1, Self.formatTimestamp(item.timestamp)), Self.text(2, item.contentHash), Self.int(3, item.id)])
    }

    func update(_ item: ClipboardItem) throws {
        let tags = String(data: try JSONEncoder().encode(item.tags), encoding: .utf8) ?? "[]"
        try exec(
            "UPDATE clipboard_items SET timestamp=?,tags=?,pinned=?,encrypted=?,content_hash=? WHERE id=?",
            bindings: [Self.text(1, Self.formatTimestamp(item.timestamp)), Self.text(2, tags), Self.int(3, item.pinned ? 1 : 0), Self.int(4, 0), Self.text(5, item.contentHash), Self.int(6, item.id)]
        )
    }

    func imagePayload(_ id: Int64) throws -> String? {
        var result: String?; try query("SELECT payload FROM clipboard_blobs WHERE item_id=?", bindings:[Self.int(1,id)]) { result = String(cString:sqlite3_column_text($0,0)) }; return result
    }

    static func columnString(_ statement: OpaquePointer, _ index: Int32) -> String {
        guard let value = sqlite3_column_text(statement, index) else { return "" }
        return String(decoding: UnsafeBufferPointer(start: value, count: Int(sqlite3_column_bytes(statement, index))), as: UTF8.self)
    }

    func save(_ item: ClipboardItem) throws -> Int64 {
        if item.contentType == .image { return try transaction { try insert(item) } }
        return try insert(item)
    }

    private func insert(_ item: ClipboardItem) throws -> Int64 {
        if item.encrypted { _ = try verifiedDatabaseKey() }
        let stored = item.contentType == .image ? "" : item.content
        let tags = String(data: try JSONEncoder().encode(item.tags), encoding: .utf8) ?? "[]"
        let id: Int64
        if item.id == 0 {
            id = try exec("INSERT INTO clipboard_items(content,content_type,timestamp,tags,pinned,encrypted,content_hash) VALUES(?,?,?,?,?,?,?)", bindings:[Self.text(1,stored),Self.text(2,item.contentType.rawValue),Self.text(3,Self.formatTimestamp(item.timestamp)),Self.text(4,tags),Self.int(5,item.pinned ? 1:0),Self.int(6,0),Self.text(7,item.contentHash)])
        } else {
            id = try exec("INSERT OR REPLACE INTO clipboard_items(id,content,content_type,timestamp,tags,pinned,encrypted,content_hash) VALUES(?,?,?,?,?,?,?,?)", bindings:[Self.int(1,item.id),Self.text(2,stored),Self.text(3,item.contentType.rawValue),Self.text(4,Self.formatTimestamp(item.timestamp)),Self.text(5,tags),Self.int(6,item.pinned ? 1:0),Self.int(7,0),Self.text(8,item.contentHash)])
        }
        if item.contentType == .image { _ = try exec("INSERT OR REPLACE INTO clipboard_blobs(item_id,payload) VALUES(?,?)", bindings:[Self.int(1,id),Self.text(2,item.content)]) }
        return id
    }
    func removeItems(_ ids: [Int64]) throws -> Int {
        try transaction {
            var deleted = 0
            for id in ids {
                try exec("DELETE FROM clipboard_items WHERE id=?", bindings: [Self.int(1, id)])
                deleted += Int(sqlite3_changes(handle))
                try exec("DELETE FROM clipboard_blobs WHERE item_id=?", bindings: [Self.int(1, id)])
            }
            if deleted > 0 { try pruneOrphanOCR() }
            return deleted
        }
    }

    func addFavorite(from id: Int64, tags: [String]) throws { _ = try exec("INSERT INTO favorite_items(content,content_type,timestamp,tags,pinned,encrypted,content_hash) SELECT CASE WHEN content_type='image' THEN COALESCE((SELECT payload FROM clipboard_blobs WHERE item_id=clipboard_items.id),'') ELSE content END,content_type,timestamp,?,pinned,encrypted,content_hash FROM clipboard_items WHERE id=?", bindings:[Self.text(1,String(data:try JSONEncoder().encode(tags),encoding:.utf8) ?? "[]"),Self.int(2,id)]) }
    func removeFavorite(_ id: Int64) throws {
        try transaction {
            try exec("DELETE FROM favorite_items WHERE id=?", bindings: [Self.int(1, id)])
            try pruneOrphanOCR()
        }
    }

}

extension Database {
    func verifiedDatabaseKey() throws -> Data {
        guard let key = try keyStore.lookup().value() else { throw KeyFailure.missing }
        guard SHA256.hash(data: key) == keyDigest else { throw KeyFailure.mismatch }
        return key
    }

    func exportClipboardKey(password: String, to url: URL, includeMFA: Bool = false, mfaStore: MFAKeyStore = .local) throws {
        try KeyBackup.validatePassword(password)
        guard url.isFileURL, !FileManager.default.fileExists(atPath: url.path) else { throw KeyFailure.file }
        let key = try verifiedDatabaseKey()
        let seeds = includeMFA ? try backupSeeds(store: mfaStore) : nil
        let backup = try KeyBackup.seal(key, password: password, seeds: seeds)
        guard try KeyBackup.decode(backup, password: password) == KeyBackup.Contents(key: key, seeds: seeds) else {
            throw KeyFailure.invalidBackup
        }
        try backup.write(to: url, options: .withoutOverwriting)
    }

    func restoreClipboardKey(password: String, from url: URL, mfaStore: MFAKeyStore = .local) throws {
        let contents = try KeyBackup.read(url, password: password)
        let candidate = contents.key
        lock.lock(); defer { lock.unlock() }
        let current = keyStore.lookup()
        if let existing = try current.value(), existing != candidate { throw KeyFailure.conflict }
        guard SHA256.hash(data: candidate) == keyDigest else { throw KeyFailure.mismatch }
        try restoreSeeds(contents.seeds, store: mfaStore)
        if case .found = current { return }
        try keyStore.install(candidate)
    }
}
