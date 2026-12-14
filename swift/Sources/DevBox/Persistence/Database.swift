import Foundation
import CSQLite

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

    init(path: URL? = nil) throws {
        let env = ProcessInfo.processInfo.environment
        if let custom = env["CLIP_PANEL_DB_PATH"] {
            self.path = URL(fileURLWithPath: NSString(string: custom).expandingTildeInPath)
        } else if let directory = env["CLIP_PANEL_DATA_DIR"] {
            self.path = URL(fileURLWithPath: NSString(string: directory).expandingTildeInPath)
                .appendingPathComponent("devbox.db")
        } else {
            self.path = path ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("DevBox", isDirectory: true)
                .appendingPathComponent("devbox.db")
        }
        try FileManager.default.createDirectory(at: self.path.deletingLastPathComponent(), withIntermediateDirectories: true)
        let targetExisted = FileManager.default.fileExists(atPath: self.path.path)
        if !targetExisted {
            let home = FileManager.default.homeDirectoryForCurrentUser
            let candidates = [
                home.appendingPathComponent("Library/Application Support/clip-panel/devbox.db"),
                self.path.deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("instance/devbox.db")
            ]
            if let source = candidates.first(where: { FileManager.default.fileExists(atPath: $0.path) }) {
                try? FileManager.default.copyItem(at: source, to: self.path)
            }
        }
        if sqlite3_open(self.path.path, &handle) != SQLITE_OK {
            throw DatabaseError.open(String(cString: sqlite3_errmsg(handle)))
        }
        try initializeSchema()
        if targetExisted { try migrateLegacyIfNeeded() }
    }

    deinit { sqlite3_close(handle) }

    private func migrateLegacyIfNeeded() throws {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let candidates = [
            home.appendingPathComponent("Library/Application Support/clip-panel/devbox.db"),
            path.deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("instance/devbox.db")
        ]
        guard let source = candidates.first(where: {
            FileManager.default.fileExists(atPath: $0.path) && $0.path != path.path
        }) else { return }
        let marker = "legacy_favorites_migrated_v1"
        if try setting(marker) != nil { return }

        var sourceHandle: OpaquePointer?
        guard sqlite3_open_v2(source.path, &sourceHandle, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else {
            if let sourceHandle { sqlite3_close(sourceHandle) }
            return
        }
        defer { sqlite3_close(sourceHandle) }

        var statement: OpaquePointer?
        let sql = "SELECT content,content_type,timestamp,tags,pinned,encrypted,content_hash FROM favorite_items"
        guard sqlite3_prepare_v2(sourceHandle, sql, -1, &statement, nil) == SQLITE_OK else { return }
        defer { sqlite3_finalize(statement) }
        while sqlite3_step(statement) == SQLITE_ROW {
            let content = Self.columnString(statement!, 0)
            let contentType = Self.columnString(statement!, 1)
            let timestamp = Self.columnString(statement!, 2)
            let tags = Self.columnString(statement!, 3)
            let pinned = sqlite3_column_int(statement!, 4)
            let encrypted = sqlite3_column_int(statement!, 5)
            let contentHash = sqlite3_column_text(statement!, 6).map { String(cString: $0) }
            var exists = false
            if let contentHash {
                try query("SELECT 1 FROM favorite_items WHERE content_hash=? LIMIT 1", bindings: [Self.text(1, contentHash)]) { _ in exists = true }
            } else {
                try query("SELECT 1 FROM favorite_items WHERE content=? AND content_type=? AND timestamp=? AND tags=? LIMIT 1", bindings: [Self.text(1, content), Self.text(2, contentType), Self.text(3, timestamp), Self.text(4, tags)]) { _ in exists = true }
            }
            if exists { continue }
            _ = try exec("INSERT INTO favorite_items(content,content_type,timestamp,tags,pinned,encrypted,content_hash) VALUES(?,?,?,?,?,?,?)", bindings: [Self.text(1, content), Self.text(2, contentType), Self.text(3, timestamp), Self.text(4, tags), Self.int(5, Int64(pinned)), Self.int(6, Int64(encrypted)), Self.text(7, contentHash)])
        }
        try setSetting(marker, "1")
    }

    private func initializeSchema() throws {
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
        try? execute("ALTER TABLE clipboard_items ADD COLUMN encrypted INTEGER DEFAULT 0")
        try? execute("ALTER TABLE favorite_items ADD COLUMN encrypted INTEGER DEFAULT 0")
        try? execute("ALTER TABLE clipboard_items ADD COLUMN content_hash TEXT")
        try? execute("ALTER TABLE favorite_items ADD COLUMN content_hash TEXT")
        try execute("""
        CREATE INDEX IF NOT EXISTS history_order ON clipboard_items(CASE WHEN pinned=1 THEN 0 ELSE 1 END,timestamp DESC);
        CREATE INDEX IF NOT EXISTS favorites_order ON favorite_items(timestamp DESC);
        CREATE INDEX IF NOT EXISTS favorites_hash ON favorite_items(content_hash);
        """)
        try? execute("INSERT OR IGNORE INTO clipboard_blobs(item_id,payload) SELECT id,content FROM clipboard_items WHERE content_type='image' AND content <> ''")
        try? execute("UPDATE clipboard_items SET content='' WHERE content_type='image' AND content <> ''")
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
        while sqlite3_step(statement) == SQLITE_ROW { row(statement!) }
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
        { statement in sqlite3_bind_text(statement, index, value ?? "", -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self)) }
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
            let storedContent = Self.columnString(s, 1)
            let encrypted = sqlite3_column_int(s, 6) != 0
            let content = encrypted ? (FernetCompat.decrypt(storedContent) ?? "") : storedContent
            let type = ClipboardContentType(rawValue: Self.columnString(s, 2)) ?? .text
            let tags = Self.decodeTags(Self.columnString(s, 4))
            result.append(ClipboardItem(
                id: sqlite3_column_int64(s, 0),
                content: (type == .image && !favorites) ? "" : content,
                contentType: type,
                timestamp: Self.parseTimestamp(Self.columnString(s, 3)),
                tags: tags,
                pinned: sqlite3_column_int(s, 5) != 0,
                encrypted: encrypted,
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
            bindings: [Self.text(1, Self.formatTimestamp(item.timestamp)), Self.text(2, tags), Self.int(3, item.pinned ? 1 : 0), Self.int(4, item.encrypted ? 1 : 0), Self.text(5, item.contentHash), Self.int(6, item.id)]
        )
    }

    func imagePayload(_ id: Int64) throws -> String? {
        var result: String?; try query("SELECT payload FROM clipboard_blobs WHERE item_id=?", bindings:[Self.int(1,id)]) { result = String(cString:sqlite3_column_text($0,0)) }; return result
    }

    static func columnString(_ statement: OpaquePointer, _ index: Int32) -> String {
        guard let value = sqlite3_column_text(statement, index) else { return "" }
        return String(cString: value)
    }

    func save(_ item: ClipboardItem) throws -> Int64 {
        if item.contentType == .image { return try transaction { try insert(item) } }
        return try insert(item)
    }

    private func insert(_ item: ClipboardItem) throws -> Int64 {
        let stored = item.contentType == .image ? "" : (item.encrypted ? (FernetCompat.encrypt(item.content) ?? item.content) : item.content)
        let tags = String(data: try JSONEncoder().encode(item.tags), encoding: .utf8) ?? "[]"
        let id: Int64
        if item.id == 0 {
            id = try exec("INSERT INTO clipboard_items(content,content_type,timestamp,tags,pinned,encrypted,content_hash) VALUES(?,?,?,?,?,?,?)", bindings:[Self.text(1,stored),Self.text(2,item.contentType.rawValue),Self.text(3,Self.formatTimestamp(item.timestamp)),Self.text(4,tags),Self.int(5,item.pinned ? 1:0),Self.int(6,item.encrypted ? 1:0),Self.text(7,item.contentHash)])
        } else {
            id = try exec("INSERT OR REPLACE INTO clipboard_items(id,content,content_type,timestamp,tags,pinned,encrypted,content_hash) VALUES(?,?,?,?,?,?,?,?)", bindings:[Self.int(1,item.id),Self.text(2,stored),Self.text(3,item.contentType.rawValue),Self.text(4,Self.formatTimestamp(item.timestamp)),Self.text(5,tags),Self.int(6,item.pinned ? 1:0),Self.int(7,item.encrypted ? 1:0),Self.text(8,item.contentHash)])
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
            return deleted
        }
    }

    func addFavorite(from id: Int64, tags: [String]) throws { _ = try exec("INSERT INTO favorite_items(content,content_type,timestamp,tags,pinned,encrypted,content_hash) SELECT CASE WHEN content_type='image' THEN COALESCE((SELECT payload FROM clipboard_blobs WHERE item_id=clipboard_items.id),'') ELSE content END,content_type,timestamp,?,pinned,encrypted,content_hash FROM clipboard_items WHERE id=?", bindings:[Self.text(1,String(data:try JSONEncoder().encode(tags),encoding:.utf8) ?? "[]"),Self.int(2,id)]) }
    func removeFavorite(_ id: Int64) throws { _ = try exec("DELETE FROM favorite_items WHERE id=?", bindings:[Self.int(1,id)]) }
    func loadMFA() throws -> [MFASecret] { var result:[MFASecret]=[]; try query("SELECT id,name,secret,issuer FROM two_factor_secrets ORDER BY name") { s in result.append(MFASecret(id:sqlite3_column_int64(s,0),name:Self.columnString(s,1),secret:Self.columnString(s,2),issuer:sqlite3_column_text(s,3).map{String(cString:$0)})) }; return result }
    func addMFA(name:String,secret:String,issuer:String?) throws { _ = try exec("INSERT INTO two_factor_secrets(name,secret,issuer) VALUES(?,?,?)", bindings:[Self.text(1,name),Self.text(2,secret),Self.text(3,issuer)]) }
    func removeMFA(_ id:Int64) throws { _ = try exec("DELETE FROM two_factor_secrets WHERE id=?", bindings:[Self.int(1,id)]) }
}
