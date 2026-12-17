import CryptoKit
import Foundation
import SQLCipher

extension Database {
    static let applicationID = 0x54494E59
    private static let tables = [
        "clipboard_items": "id", "favorite_items": "id", "clipboard_blobs": "item_id",
        "two_factor_secrets": "id", "app_settings": "key", "image_text_extractions": "content_hash"
    ]

    private struct Snapshot: Equatable {
        var counts: [String: Int] = [:]
        var hashes: [String: SHA256.Digest] = [:]
    }

    static func recover(at database: URL, from file: URL, password: String, keyStore: ClipboardKeyStore,
                        mfaStore: MFAKeyStore = .local, restoreMFA: Bool = true) throws {
        guard case .missing = keyStore.lookup() else { throw KeyFailure.conflict }
        let contents = try KeyBackup.read(file, password: password)
        let check = try Database(opening: database, key: contents.key, keyStore: keyStore, create: false)
        try check.checkIntegrity()
        if restoreMFA { try check.restoreSeeds(contents.seeds, store: mfaStore) }
        try keyStore.install(contents.key)
    }

    static func stage(at url: URL, source: URL?, key: Data, keyStore: ClipboardKeyStore,
                      legacyKey: () throws -> Data?) throws {
        let expected: Snapshot?
        do {
            let db = try Database(opening: url, key: key, keyStore: keyStore, create: true)
            try db.initializeSchema()
            try db.execute("PRAGMA application_id=\(applicationID)")
            if let source {
                expected = try db.importLegacy(source, legacyKey: legacyKey)
            } else {
                expected = nil
            }
        }
        // Reopen with the stored key. Publication happens only after readback succeeds.
        guard try keyStore.lookup().value() == key else { throw KeyFailure.mismatch }
        let check = try Database(opening: url, key: key, keyStore: keyStore, create: false)
        if let expected {
            try check.checkIntegrity()
            guard try check.snapshot(schema: "main", oldKey: nil) == expected else {
                throw DatabaseError.open("Migration verification failed")
            }
        }
    }

    private func importLegacy(_ url: URL, legacyKey: () throws -> Data?) throws -> Snapshot {
        try exec("ATTACH DATABASE ? AS old KEY ''", bindings: [Self.text(1, url.absoluteString + "?mode=ro")])
        try execute("BEGIN DEFERRED")
        var complete = false
        defer { if !complete { try? execute("ROLLBACK") } }
        try checkSQLite("old")
        var names = Set<String>()
        try query("SELECT name FROM old.sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%'") {
            names.insert(Self.columnString($0, 0))
        }
        guard names == Set(Self.tables.keys) else { throw DatabaseError.open("Unsupported legacy tables") }
        var needsKey = false
        try query("SELECT 1 FROM old.clipboard_items WHERE encrypted != 0 UNION ALL SELECT 1 FROM old.favorite_items WHERE encrypted != 0 LIMIT 1") { _ in needsKey = true }
        let oldKey = needsKey ? try legacyKey() : nil
        if needsKey && oldKey == nil { throw KeyFailure.missing }
        for table in Self.tables.keys {
            guard try columns("old", table) == columns("main", table) else {
                throw DatabaseError.open("Unsupported legacy columns in \(table)")
            }
        }
        let expected = try snapshot(schema: "old", oldKey: oldKey)
        for table in Self.tables.keys {
            try execute("INSERT INTO main.\(table) SELECT * FROM old.\(table)")
        }
        if let oldKey {
            for table in ["clipboard_items", "favorite_items"] {
                var tokens: [(Int64, String)] = []
                try query("SELECT id,content FROM old.\(table) WHERE encrypted != 0") { row in
                    tokens.append((sqlite3_column_int64(row, 0), Self.columnString(row, 1)))
                }
                for (id, token) in tokens {
                    guard let text = FernetCompat.decrypt(token, key: oldKey) else { throw KeyFailure.mismatch }
                    try exec("UPDATE main.\(table) SET content=?, encrypted=0 WHERE id=?",
                             bindings: [Self.text(1, text), Self.int(2, id)])
                }
            }
        }
        try execute("COMMIT")
        complete = true
        return expected
    }

    private func columns(_ schema: String, _ table: String) throws -> [String] {
        var names: [String] = []
        try query("PRAGMA \(schema).table_info(\(table))") { names.append(Self.columnString($0, 1)) }
        return names
    }

    // Compare types, lengths and exact bytes in primary-key order. Normalize only old Fernet fields.
    private func snapshot(schema: String, oldKey: Data?) throws -> Snapshot {
        var result = Snapshot()
        for (table, order) in Self.tables {
            let hasTokens = table == "clipboard_items" || table == "favorite_items"
            var digest = SHA256()
            var count = 0
            var invalid = false
            try query("SELECT * FROM \(schema).\(table) ORDER BY \(order)") { row in
                count += 1
                let encrypted = hasTokens && sqlite3_column_int(row, 6) != 0
                for index in 0..<sqlite3_column_count(row) {
                    let type = sqlite3_column_type(row, index)
                    var replacement: Data?
                    if encrypted && index == 1 {
                        guard let oldKey, let text = FernetCompat.decrypt(Self.columnString(row, index), key: oldKey)
                        else { invalid = true; return }
                        replacement = Data(text.utf8)
                    } else if encrypted && index == 6 {
                        replacement = Data("0".utf8)
                    }
                    let pointer = sqlite3_column_blob(row, index)
                    let length = replacement?.count ?? Int(sqlite3_column_bytes(row, index))
                    digest.update(data: Data("\(type):\(length):".utf8))
                    if let replacement { digest.update(data: replacement) }
                    else if let pointer { digest.update(bufferPointer: UnsafeRawBufferPointer(start: pointer, count: length)) }
                }
            }
            guard !invalid else { throw KeyFailure.mismatch }
            result.counts[table] = count
            result.hashes[table] = digest.finalize()
        }
        return result
    }

    private func checkSQLite(_ schema: String) throws {
        var rows: [String] = []
        try query("PRAGMA \(schema).integrity_check") { rows.append(Self.columnString($0, 0)) }
        guard rows == ["ok"] else { throw DatabaseError.open("SQLite integrity check failed") }
    }

    func checkIntegrity() throws {
        var invalid = false
        try query("PRAGMA cipher_integrity_check") { _ in invalid = true }
        guard !invalid else { throw DatabaseError.open("SQLCipher authentication failed") }
        try checkSQLite("main")
    }

    func verificationSummary() throws -> String {
        try checkIntegrity()
        var results: [String] = []
        try query("PRAGMA cipher_version") { results.append("SQLCipher " + Self.columnString($0, 0)) }
        for table in Self.tables.keys.sorted() {
            try query("SELECT count(*) FROM \(table)") { results.append("\(table)=\(sqlite3_column_int64($0, 0))") }
        }
        return results.joined(separator: " ")
    }
}
