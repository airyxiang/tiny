import AppKit
import XCTest
@testable import DevBox

final class MFASecurityTests: XCTestCase {
    private let fixture = "JBSWY3DPEHPK3PXP"
    private let second = "GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ"
    private let password = "backup fixture only"

    private final class Vault {
        var entries: [String: String] = [:]
        var failing = false
        var reads = 0
        var store: MFAKeyStore {
            MFAKeyStore(read: { id in
                self.reads += 1
                return self.entries[id]
            }, add: { id, seed in
                if self.failing && !self.entries.isEmpty { throw KeyFailure.unavailable }
                guard self.entries[id] == nil else { throw KeyFailure.conflict }
                self.entries[id] = seed
            }, remove: { id in
                guard !self.failing else { throw KeyFailure.denied }
                self.entries[id] = nil
            })
        }
    }

    private func fixtureDatabase() throws -> Database {
        let db = try isolatedDatabase()
        for seed in [fixture, second] {
            try db.exec("INSERT INTO two_factor_secrets(name,secret) VALUES('test',?)", bindings: [Database.text(1, seed)])
        }
        return db
    }

    private func seedsInDB(_ db: Database) throws -> [String] {
        var result: [String] = []
        try db.query("SELECT secret FROM two_factor_secrets ORDER BY id") { result.append(Database.columnString($0, 0)) }
        return result
    }

    private func url() -> URL { FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString) }

    func testUnsupportedLegacySeedIsPreservedButCannotGenerateCode() throws {
        let db = try fixtureDatabase()
        try db.exec("INSERT INTO two_factor_secrets(name,secret) VALUES('another','invalid!')", bindings: [])
        let vault = Vault()
        XCTAssertEqual(try db.mfaPreflight().unsupported, 1)
        XCTAssertEqual(try db.migrateMFA(store: vault.store), 3)
        XCTAssertEqual(try db.verifyMFA(store: vault.store), 2)
        XCTAssertTrue(vault.entries.values.contains("invalid!"))
        XCTAssertEqual(try seedsInDB(db), ["", "", ""])
        let other = Vault()
        try db.restoreSeeds(db.backupSeeds(store: vault.store), store: other.store)
        XCTAssertEqual(vault.entries, other.entries)
    }

    func testInterruptedMigrationRetainsAllSeedsAndReusesReferences() throws {
        let db = try fixtureDatabase()
        let vault = Vault()
        vault.failing = true
        XCTAssertThrowsError(try db.migrateMFA(store: vault.store))
        XCTAssertEqual(try seedsInDB(db), [fixture, second])
        XCTAssertEqual(vault.entries.count, 1)
        let original = try db.loadMFA()
        vault.failing = false
        XCTAssertEqual(try db.migrateMFA(store: vault.store), 2)
        XCTAssertEqual(try db.loadMFA(), original)
        XCTAssertEqual(vault.entries.count, 2)
        XCTAssertEqual(try seedsInDB(db), ["", ""])
        try db.verifyMFA(store: vault.store)
        vault.reads = 0
        XCTAssertEqual(try db.migrateMFA(store: vault.store), 0)
        XCTAssertEqual(vault.reads, 0)
    }

    func testReadbackMismatchAndDeleteFailure() throws {
        let db = try fixtureDatabase()
        let invalid = MFAKeyStore(read: { _ in nil }, add: { _,_ in }, remove: { _ in })
        XCTAssertThrowsError(try db.migrateMFA(store: invalid))
        XCTAssertEqual(try seedsInDB(db), [fixture, second])
        let vault = Vault()
        try db.migrateMFA(store: vault.store)
        let account = try XCTUnwrap(db.loadMFA().first)
        vault.failing = true
        XCTAssertThrowsError(try db.removeMFA(account, store: vault.store))
        XCTAssertEqual(try db.loadMFA().count, 2)
        vault.failing = false
        try db.removeMFA(account, store: vault.store)
        XCTAssertNil(vault.entries[account.keychainID])
        XCTAssertThrowsError(try db.addMFA(name: "bad", secret: "?", issuer: nil, store: vault.store))
        XCTAssertEqual(try db.loadMFA().count, 1)
        try db.addMFA(name: "valid", secret: fixture, issuer: "test", store: vault.store)
        XCTAssertEqual(try seedsInDB(db), ["", ""])
        try db.verifyMFA(store: vault.store)
    }

    func testOfflineSnapshotRestoresAllDataWithEmptyKeyStores() throws {
        let source = Vault(), destination = Vault()
        let original: URL
        let backup = url(), snapshot = url()
        do {
            let db = try fixtureDatabase()
            original = db.path
            try db.migrateMFA(store: source.store)
            let id = try db.save(ClipboardItem(id: 0, content: "aW1hZ2U=", contentType: .image, timestamp: Date(),
                                             tags: [], pinned: false, encrypted: false, contentHash: "image"))
            try db.addFavorite(from: id, tags: ["saved"])
            try db.setSetting("fixture", "setting")
            db.saveImageTextExtraction(ImageTextExtraction(contentHash: "image", text: "recognized",
                                                           engine: "fixture", engineVersion: "1", updatedAt: Date()))
            try db.exportClipboardKey(password: password, to: backup, includeMFA: true, mfaStore: source.store)
        }
        try FileManager.default.copyItem(at: original, to: snapshot)
        var key: Data?
        let keys = ClipboardKeyStore(lookup: { key.map(ClipboardKeyStore.Lookup.found) ?? .missing },
                                     add: { key = $0; return true })
        try Database.recover(at: snapshot, from: backup, password: password, keyStore: keys, mfaStore: destination.store)
        let restored = try Database(path: snapshot, keyStore: keys)
        try restored.maintainOCR()
        try restored.checkIntegrity()
        let history = try XCTUnwrap(restored.loadItems().first)
        XCTAssertEqual(try restored.imagePayload(history.id), "aW1hZ2U=")
        let favorite = try XCTUnwrap(restored.loadItems(favorites: true).first)
        XCTAssertEqual(favorite.content, "aW1hZ2U=")
        XCTAssertEqual(favorite.tags, ["saved"])
        XCTAssertEqual(restored.imageTextExtraction(hash: "image")?.text, "recognized")
        XCTAssertEqual(try restored.setting("fixture"), "setting")
        XCTAssertEqual(destination.entries, source.entries)
        XCTAssertEqual(try restored.verifyMFA(store: destination.store), 2)
    }

    func testOptionalBackupAndStartupRecovery() throws {
        let db = try fixtureDatabase()
        let source = Vault(), destination = Vault()
        try db.migrateMFA(store: source.store)
        let basic = url(), full = url()
        source.reads = 0
        try db.exportClipboardKey(password: password, to: basic, mfaStore: source.store)
        XCTAssertEqual(source.reads, 0)
        XCTAssertNil(try KeyBackup.read(basic, password: password).seeds)
        try db.exportClipboardKey(password: password, to: full, includeMFA: true, mfaStore: source.store)
        let data = try Data(contentsOf: full)
        XCTAssertNil(data.range(of: Data(fixture.utf8)))
        XCTAssertThrowsError(try KeyBackup.decode(data.dropLast(), password: password))
        let copy = url()
        try FileManager.default.copyItem(at: db.path, to: copy)
        var key: Data?
        let keys = ClipboardKeyStore(lookup: { key.map(ClipboardKeyStore.Lookup.found) ?? .missing },
                                     add: { key = $0; return true })
        XCTAssertThrowsError(try Database.recover(at: copy, from: full, password: "wrong", keyStore: keys, mfaStore: destination.store))
        XCTAssertNil(key)
        XCTAssertTrue(destination.entries.isEmpty)
        try Database.recover(at: copy, from: full, password: password, keyStore: keys, mfaStore: destination.store)
        XCTAssertEqual(destination.entries, source.entries)
        let restored = try Database(path: copy, keyStore: keys)
        try restored.verifyMFA(store: destination.store)
        let conflict = Vault()
        let id = try XCTUnwrap(source.entries.keys.first)
        conflict.entries[id] = "AAAAAAAAAAAAAAAA"
        XCTAssertThrowsError(try restored.restoreClipboardKey(password: password, from: full, mfaStore: conflict.store))
        XCTAssertEqual(conflict.entries, [id: "AAAAAAAAAAAAAAAA"])
    }

    func testStaleBundleCanRecoverDatabaseOnly() throws {
        let db = try fixtureDatabase()
        let vault = Vault()
        try db.migrateMFA(store: vault.store)
        let backup = url()
        try db.exportClipboardKey(password: password, to: backup, includeMFA: true, mfaStore: vault.store)
        try db.addMFA(name: "later", secret: second, issuer: nil, store: vault.store)
        let target = Vault()
        var installed: Data?
        let keys = ClipboardKeyStore(lookup: { installed.map(ClipboardKeyStore.Lookup.found) ?? .missing },
                                     add: { installed = $0; return true })
        XCTAssertThrowsError(try Database.recover(at: db.path, from: backup, password: password, keyStore: keys, mfaStore: target.store))
        XCTAssertNil(installed)
        try Database.recover(at: db.path, from: backup, password: password, keyStore: keys,
                             mfaStore: target.store, restoreMFA: false)
        XCTAssertEqual(try db.verifiedDatabaseKey(), installed)
        XCTAssertTrue(target.entries.isEmpty)
    }

    @MainActor
    func testLockedSessionBlocksReadCopyAndManagementAndClearsOnTimeout() async throws {
        let db = try fixtureDatabase()
        let vault = Vault()
        try db.migrateMFA(store: vault.store)
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        var allowed = false
        let session = MFASession(store: vault.store, lifetime: .milliseconds(180), authenticate: { allowed })
        let state = AppState(database: db, monitor: ClipboardMonitor(board: board), mfaSession: session)
        state.monitor.stop()
        let account = try XCTUnwrap(state.mfa.first)
        vault.reads = 0
        await session.unlock()
        XCTAssertFalse(session.authorized)
        XCTAssertNil(session.code(for: account))
        state.copyMFACode(account)
        state.removeMFASecret(account)
        XCTAssertThrowsError(try state.addMFASecret(issuer: "test", secret: fixture, name: "test"))
        XCTAssertEqual(vault.reads, 0)
        XCTAssertEqual(try db.loadMFA().count, 2)
        allowed = true
        await session.unlock()
        XCTAssertTrue(session.authorized)
        state.copyMFACode(account)
        XCTAssertEqual(board.string(forType: .string)?.count, 6)
        try await Task.sleep(for: .milliseconds(320))
        XCTAssertFalse(session.authorized)
        XCTAssertNil(session.code(for: account))
        XCTAssertNil(board.string(forType: .string))
        await session.unlock()
        session.lock()
        XCTAssertFalse(session.authorized)
    }

    @MainActor
    func testLockDuringAuthenticationInvalidatesResult() async {
        var pending: CheckedContinuation<Bool, Never>?
        let session = MFASession(authenticate: { await withCheckedContinuation { pending = $0 } })
        let request = Task { await session.unlock() }
        while pending == nil { await Task.yield() }
        session.lock()
        pending?.resume(returning: true)
        await request.value
        XCTAssertFalse(session.authorized)
    }
}
