import Foundation
import SQLCipher
import XCTest
@testable import DevBox

final class MigrationTests: XCTestCase {
    private let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    private var old: URL { root.appendingPathComponent("devbox.db") }
    private var new: URL { root.appendingPathComponent("tiny.db") }
    private let legacy = Data(repeating: 37, count: 32)
    private let store = ClipboardKeyStore(lookup: { .found(Data(repeating: 11, count: 32)) }, add: { _ in false })

    private func fixture() throws {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        var db: OpaquePointer?
        XCTAssertEqual(sqlite3_open(old.path, &db), SQLITE_OK)
        defer { sqlite3_close(db) }
        let token = try XCTUnwrap(FernetCompat.encrypt("hidden history", key: legacy))
        let sql = """
        CREATE TABLE clipboard_items(id INTEGER PRIMARY KEY,content TEXT,content_type TEXT,timestamp TEXT,tags TEXT,pinned INTEGER,encrypted INTEGER,content_hash TEXT);
        CREATE TABLE favorite_items AS SELECT * FROM clipboard_items;
        CREATE TABLE clipboard_blobs(item_id INTEGER PRIMARY KEY,payload TEXT);
        CREATE TABLE two_factor_secrets(id INTEGER PRIMARY KEY,name TEXT,secret TEXT,issuer TEXT,create_at DATETIME);
        CREATE TABLE image_text_extractions(content_hash TEXT PRIMARY KEY,extracted_text TEXT,engine TEXT,engine_version TEXT,updated_at TEXT);
        CREATE TABLE app_settings(key TEXT PRIMARY KEY,value TEXT);
        INSERT INTO clipboard_items VALUES(8,'\(token)','text','2026-01-01','[]',1,1,'fixture');
        INSERT INTO favorite_items SELECT * FROM clipboard_items;
        INSERT INTO clipboard_items VALUES(9,'','image','2026-01-01','[]',0,0,'img');
        INSERT INTO clipboard_blobs VALUES(9,'image-fixture');
        INSERT INTO app_settings VALUES('sample','setting-fixture');
        INSERT INTO two_factor_secrets VALUES(1,'fixture','mfa-fixture',NULL,'2026-01-02');
        INSERT INTO image_text_extractions VALUES('img','ocr-fixture','test','1','2026-01-01');
        """
        XCTAssertEqual(sqlite3_exec(db, sql, nil, nil, nil), SQLITE_OK)
    }

    func testFullMigrationReopenAndRollbackCopy() throws {
        try fixture()
        let before = try Data(contentsOf: old)
        let db = try Database(target: new, source: old, keyStore: store, legacyKey: { legacy })
        XCTAssertEqual(try Data(contentsOf: old), before)
        XCTAssertEqual(try db.loadItems().first?.content, "hidden history")
        XCTAssertEqual(try db.loadItems(favorites: true).first?.content, "hidden history")
        XCTAssertEqual(try db.imagePayload(9), "image-fixture")
        var migrated = ""
        try db.query("SELECT secret FROM two_factor_secrets") { migrated = Database.columnString($0, 0) }
        XCTAssertEqual(migrated, "mfa-fixture")
        XCTAssertEqual(try db.setting("sample"), "setting-fixture")
        XCTAssertEqual(db.imageTextExtraction(hash: "img")?.text, "ocr-fixture")
        let raw = try Data(contentsOf: new)
        for text in ["SQLite format 3", "hidden history", "mfa-fixture", "ocr-fixture", "image-fixture", "setting-fixture"] {
            XCTAssertNil(raw.range(of: Data(text.utf8)))
        }
        let backup = root.appendingPathComponent("migration-backup.db")
        XCTAssertEqual(try Data(contentsOf: backup), raw)
        try db.setSetting("sample", "after")
        let reopened = try Database(target: new, source: old, keyStore: store, legacyKey: { XCTFail(); return nil })
        XCTAssertEqual(try reopened.setting("sample"), "after")
        XCTAssertEqual(try Database(path: backup, keyStore: store).setting("sample"), "setting-fixture")
        let wrong = ClipboardKeyStore(lookup: { .found(self.legacy) }, add: { _ in false })
        XCTAssertThrowsError(try Database(path: new, keyStore: wrong))
        try db.checkIntegrity()
    }

    func testFailedMigrationNeverPublishesAndCanRetry() throws {
        try fixture()
        let before = try Data(contentsOf: old)
        for bad in [nil, Data(repeating: 0, count: 32)] {
            XCTAssertThrowsError(try Database(target: new, source: old, keyStore: store, legacyKey: { bad }))
            XCTAssertFalse(FileManager.default.fileExists(atPath: new.path))
            XCTAssertEqual(try Data(contentsOf: old), before)
        }
        let db = try Database(target: new, source: old, keyStore: store, legacyKey: { legacy })
        XCTAssertEqual(try db.count(), 2)
    }
}
