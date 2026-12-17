import Foundation
import Security
import XCTest
@testable import DevBox

final class KeyBackupTests: XCTestCase {
    private let password = "local test phrase only"
    private let key = Data(repeating: 0x37, count: 32)

    private final class Vault {
        var entry: ClipboardKeyStore.Lookup = .missing
        var writes = 0
        var store: ClipboardKeyStore {
            ClipboardKeyStore(lookup: { self.entry }, add: { key in
                self.writes += 1
                self.entry = .found(key)
                return true
            })
        }
    }

    private func url() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    }

    private func item() -> ClipboardItem {
        ClipboardItem(id: 0, content: "fixture", contentType: .text, timestamp: Date(),
                      tags: [], pinned: false, encrypted: true, contentHash: nil)
    }

    func testPasswordAndAuthenticatedFormat() throws {
        XCTAssertThrowsError(try KeyBackup.seal(key, password: "short"))
        let a = try KeyBackup.seal(key, password: password)
        let b = try KeyBackup.seal(key, password: password)
        XCTAssertNotEqual(a, b)
        XCTAssertNil(a.range(of: key))
        XCTAssertEqual(try KeyBackup.open(a, password: password), key)
        XCTAssertThrowsError(try KeyBackup.open(a, password: password + "!"))
        for index in [0, 10, 40, a.count - 1] {
            var broken = a
            broken[index] ^= 1
            XCTAssertThrowsError(try KeyBackup.open(broken, password: password))
        }
        XCTAssertThrowsError(try KeyBackup.open(a.dropLast(), password: password))
        XCTAssertThrowsError(try KeyBackup.open(a + Data([0]), password: password))
    }

    func testDatabaseKeyRestoreWithOnlyFavorites() throws {
        let vault = Vault()
        let db = try Database(path: url(), keyStore: vault.store)
        let id = try db.save(item())
        try db.addFavorite(from: id, tags: ["fixture"])
        _ = try db.removeItems([id])
        let file = url()
        try db.exportClipboardKey(password: password, to: file)
        XCTAssertEqual(vault.writes, 1)
        XCTAssertEqual(try db.verifiedDatabaseKey(), vault.store.existingKey())
        XCTAssertThrowsError(try db.exportClipboardKey(password: password, to: file))
        vault.entry = .missing
        XCTAssertThrowsError(try db.verifiedDatabaseKey()) { XCTAssertEqual($0 as? KeyFailure, .missing) }
        XCTAssertThrowsError(try db.restoreClipboardKey(password: "other", from: file))
        let other = url()
        try KeyBackup.seal(Data(repeating: 1, count: 32), password: password).write(to: other)
        XCTAssertThrowsError(try db.restoreClipboardKey(password: password, from: other)) {
            XCTAssertEqual($0 as? KeyFailure, .mismatch)
        }
        XCTAssertEqual(vault.writes, 1)
        try db.restoreClipboardKey(password: password, from: file)
        try db.restoreClipboardKey(password: password, from: file)
        XCTAssertEqual(vault.writes, 2)
        XCTAssertEqual(try db.loadItems(favorites: true).first?.content, "fixture")
    }

    func testNewMacAndConflictingLocalKey() throws {
        let source = Vault()
        let db = try Database(path: url(), keyStore: source.store)
        XCTAssertEqual(try db.verifiedDatabaseKey().count, 32)
        let file = url()
        XCTAssertThrowsError(try db.exportClipboardKey(password: "weak", to: file))
        XCTAssertEqual(source.writes, 1)
        try db.exportClipboardKey(password: password, to: file)
        let target = Vault()
        let copy = url()
        try FileManager.default.copyItem(at: db.path, to: copy)
        XCTAssertThrowsError(try Database(path: copy, keyStore: target.store))
        XCTAssertEqual(target.writes, 0)
        let wrong = url()
        try KeyBackup.seal(key, password: password).write(to: wrong)
        XCTAssertThrowsError(try Database.recover(at: copy, from: wrong, password: password, keyStore: target.store))
        XCTAssertEqual(target.writes, 0)
        try Database.recover(at: copy, from: file, password: password, keyStore: target.store)
        let newDB = try Database(path: copy, keyStore: target.store)
        XCTAssertEqual(target.store.existingKey(), source.store.existingKey())
        target.entry = .found(key)
        XCTAssertThrowsError(try newDB.restoreClipboardKey(password: password, from: file)) {
            XCTAssertEqual($0 as? KeyFailure, .conflict)
        }
        XCTAssertEqual(target.writes, 1)
        XCTAssertEqual(target.store.existingKey(), key)
    }

    func testLegacyMismatchBlocksAdoptionAndNewWrites() throws {
        let vault = Vault()
        vault.entry = .found(key)
        let db = try Database(path: url(), keyStore: vault.store)
        _ = try db.save(item())
        vault.entry = .legacy(Data(repeating: 0, count: 32))
        XCTAssertThrowsError(try db.save(item()))
        XCTAssertThrowsError(try db.verifiedDatabaseKey())
        XCTAssertEqual(vault.writes, 0)
        XCTAssertEqual(try db.count(), 1)
    }

    func testKeychainFailuresAndReadback() throws {
        let errors: [(OSStatus, KeyFailure)] = [(errSecInteractionNotAllowed, .locked),
            (errSecAuthFailed, .denied), (errSecUserCanceled, .denied), (errSecNotAvailable, .unavailable)]
        for (status, expected) in errors {
            XCTAssertThrowsError(try ClipboardKeyStore.result(status: status, data: nil).value()) {
                XCTAssertEqual($0 as? KeyFailure, expected)
            }
        }
        XCTAssertNil(try ClipboardKeyStore.result(status: errSecItemNotFound, data: nil).value())
        let broken = ClipboardKeyStore(lookup: { .missing }, add: { _ in true })
        XCTAssertThrowsError(try broken.install(key))
        let encoded = Data(key.base64EncodedString().utf8)
        XCTAssertEqual(try ClipboardKeyStore.result(status: errSecSuccess, data: encoded, legacy: true).value(), key)
    }
}
