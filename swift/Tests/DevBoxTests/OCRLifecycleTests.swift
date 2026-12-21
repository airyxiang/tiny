import AppKit
import Carbon
import XCTest
@testable import DevBox

final class OCRLifecycleTests: XCTestCase {
    private let sample = ImageTextExtraction(contentHash: "shared", text: "sample", engine: "fixture",
                                             engineVersion: "1", updatedAt: Date())

    func testOnlyLastImageRemovalPrunesAndLateWritesAreIgnored() throws {
        for favoriteFirst in [true, false] {
            let db = try isolatedDatabase()
            let item = ClipboardItem(id: 0, content: "aW1hZ2U=", contentType: .image, timestamp: Date(),
                                     tags: [], pinned: false, encrypted: false, contentHash: sample.contentHash)
            let first = try db.save(item)
            let second = try db.save(item)
            try db.addFavorite(from: first, tags: [])
            let favorite = try XCTUnwrap(db.loadItems(favorites: true).first)
            try db.execute("INSERT INTO clipboard_items(content,content_type,timestamp,content_hash) VALUES('same','text','','shared')")
            db.saveImageTextExtraction(sample)
            XCTAssertEqual(try db.removeItems([first]), 1)
            if favoriteFirst { try db.removeFavorite(favorite.id) }
            else { _ = try db.removeItems([second]) }
            XCTAssertEqual(db.imageTextExtraction(hash: "shared")?.text, "sample")
            if favoriteFirst { _ = try db.removeItems([second]) }
            else { try db.removeFavorite(favorite.id) }
            XCTAssertNil(db.imageTextExtraction(hash: "shared"))
            db.saveImageTextExtraction(sample)
            XCTAssertNil(db.imageTextExtraction(hash: "shared"))
        }
    }

    func testStartupRepairsMissingHashesAndOnlyPrunesOrphans() throws {
        let db = try isolatedDatabase()
        try db.execute("""
            INSERT INTO clipboard_items(id,content,content_type,timestamp) VALUES(1,'','image','');
            INSERT INTO clipboard_blobs VALUES(1,'history');
            INSERT INTO favorite_items(content,content_type,timestamp,content_hash) VALUES('favorite','image','','');
            INSERT INTO image_text_extractions VALUES('orphan','unused','test','1','');
            """)
        for payload in ["history", "favorite"] {
            try db.exec("INSERT INTO image_text_extractions VALUES(?,'keep','test','1','')",
                        bindings: [Database.text(1, AppState.sha256(payload))])
        }
        for _ in 0..<2 {
            try db.maintainOCR()
            XCTAssertNil(db.imageTextExtraction(hash: "orphan"))
            for payload in ["history", "favorite"] {
                XCTAssertEqual(db.imageTextExtraction(hash: AppState.sha256(payload))?.text, "keep")
            }
        }
    }

    func testExternalEditorArguments() throws {
        let text = "\"\nend tell\n中文 🔑"
        let args = try XCTUnwrap(SubEthaEditLauncher.event(for: text).paramDescriptor(forKeyword: AEKeyword(keyDirectObject)))
        XCTAssertEqual(args.atIndex(1)?.stringValue, text)
        XCTAssertEqual(args.atIndex(2)?.booleanValue, false)
        XCTAssertFalse(SubEthaEditLauncher.scriptSource.contains(text))
        XCTAssertEqual(SubEthaEditLauncher.event(for: "[]").paramDescriptor(forKeyword: AEKeyword(keyDirectObject))?.atIndex(2)?.booleanValue, true)
    }

    @MainActor func testEditorScriptCompilesWhenInstalled() throws {
        try XCTSkipUnless(SubEthaEditLauncher().isInstalled)
        let script = try XCTUnwrap(NSAppleScript(source: SubEthaEditLauncher.scriptSource))
        var error: NSDictionary?
        XCTAssertTrue(script.compileAndReturnError(&error), "\(String(describing: error))")
    }

    func testBuildStampOnlyAppearsInDetails() {
        let stamp = "2026-12-17 11:32:10 +0800 · abc123+dirty"
        let info = BuildInfo(version: "1.0.0", stamp: stamp)
        XCTAssertEqual(info.label, "Tiny 1.0.0")
        XCTAssertEqual(info.details, "2026-12-17 11:32:10 +0800\nabc123+dirty\n\n" + Bundle.main.bundleURL.path)
    }
}
