import Foundation
import SQLCipher

extension Database {
    func mfaPreflight() throws -> (pending: Int, unsupported: Int) {
        var pending = 0
        var unsupported = 0
        try query("SELECT secret FROM two_factor_secrets WHERE secret<>''") { row in
            pending += 1
            if TOTP.code(secret: Self.columnString(row, 0)) == nil {
                unsupported += 1
            }
        }
        return (pending, unsupported)
    }

    /// Persist the references before touching Keychain so retries reuse the same entries.
    @discardableResult
    func migrateMFA(store: MFAKeyStore = .local) throws -> Int {
        var hasReferences = false
        try query("PRAGMA table_info(two_factor_secrets)") {
            if Self.columnString($0, 1) == "keychain_id" { hasReferences = true }
        }
        if !hasReferences {
            try transaction {
                try execute("ALTER TABLE two_factor_secrets ADD COLUMN keychain_id TEXT")
                try execute("CREATE UNIQUE INDEX mfa_reference ON two_factor_secrets(keychain_id)")
                var ids: [Int64] = []
                try query("SELECT id FROM two_factor_secrets") { ids.append(sqlite3_column_int64($0, 0)) }
                for id in ids {
                    try exec("UPDATE two_factor_secrets SET keychain_id=? WHERE id=?",
                             bindings: [Self.text(1, UUID().uuidString), Self.int(2, id)])
                }
            }
        }
        var pending: [(String, String)] = []
        try query("SELECT keychain_id,secret FROM two_factor_secrets WHERE secret<>''") {
            pending.append((Self.columnString($0, 0), Self.columnString($0, 1)))
        }
        guard !pending.isEmpty else { return 0 }
        for (id, seed) in pending { try store.install(seed, for: id, preserveLegacy: true) }
        try transaction {
            for (id, seed) in pending {
                try exec("UPDATE two_factor_secrets SET secret='' WHERE keychain_id=? AND secret=?",
                         bindings: [Self.text(1, id), Self.text(2, seed)])
                var changed = false
                try query("SELECT changes()") { changed = sqlite3_column_int($0, 0) == 1 }
                guard changed else { throw KeyFailure.conflict }
            }
        }
        return pending.count
    }

    func loadMFA() throws -> [MFASecret] {
        var result: [MFASecret] = []
        try query("SELECT id,name,keychain_id,issuer FROM two_factor_secrets ORDER BY name") { s in
            result.append(MFASecret(id: sqlite3_column_int64(s, 0), name: Self.columnString(s, 1),
                                    keychainID: Self.columnString(s, 2),
                                    issuer: sqlite3_column_text(s, 3).map { String(cString: $0) }))
        }
        return result
    }

    @discardableResult
    func verifyMFA(store: MFAKeyStore = .local) throws -> Int {
        var pending = false
        try query("SELECT 1 FROM two_factor_secrets WHERE secret<>'' LIMIT 1") { _ in pending = true }
        guard !pending else { throw KeyFailure.mismatch }
        var usable = 0
        for account in try loadMFA() {
            guard let seed = try store.read(account.keychainID), !seed.isEmpty else { throw KeyFailure.mismatch }
            if TOTP.code(secret: seed) != nil { usable += 1 }
        }
        return usable
    }

    func addMFA(name: String, secret: String, issuer: String?, store: MFAKeyStore = .local) throws {
        let id = UUID().uuidString
        try transaction {
            try exec("INSERT INTO two_factor_secrets(name,secret,issuer,keychain_id) VALUES(?,'',?,?)",
                     bindings: [Self.text(1, name), Self.text(2, issuer), Self.text(3, id)])
            try store.install(secret, for: id)
        }
    }

    func removeMFA(_ account: MFASecret, store: MFAKeyStore = .local) throws {
        try transaction {
            try exec("DELETE FROM two_factor_secrets WHERE id=? AND keychain_id=?",
                     bindings: [Self.int(1, account.id), Self.text(2, account.keychainID)])
            var changed = false
            try query("SELECT changes()") { changed = sqlite3_column_int($0, 0) == 1 }
            guard changed else { throw KeyFailure.conflict }
            try store.remove(account.keychainID)
        }
    }

    func backupSeeds(store: MFAKeyStore) throws -> [String: String] {
        var seeds: [String: String] = [:]
        for account in try loadMFA() {
            guard let seed = try store.read(account.keychainID), !seed.isEmpty else {
                throw KeyFailure.missing
            }
            seeds[account.keychainID] = seed
        }
        return seeds
    }

    func restoreSeeds(_ seeds: [String: String]?, store: MFAKeyStore) throws {
        guard let seeds else { return }
        let accounts = try loadMFA()
        let ids = Set(accounts.map(\.keychainID))
        guard Set(seeds.keys) == ids else { throw KeyFailure.mismatch }
        for (id, seed) in seeds {
            guard UUID(uuidString: id) != nil, !seed.isEmpty else { throw KeyFailure.invalidBackup }
            if let existing = try store.read(id), existing != seed { throw KeyFailure.conflict }
        }
        for (id, seed) in seeds { try store.install(seed, for: id, preserveLegacy: true) }
    }
}
