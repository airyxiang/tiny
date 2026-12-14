import AppKit
import XCTest
@testable import DevBox

@MainActor
final class FavoriteClickTargetTests: XCTestCase {
    func testOnlyHitTagReceivesClicksAfterScrolling() throws {
        _ = NSApplication.shared
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 240, height: 80))
        let document = NSView(frame: NSRect(x: 0, y: 0, width: 240, height: 300))
        scroll.documentView = document
        var calls: [(Int, Int)] = []
        for index in 0..<4 {
            let tag = FavoriteClickTarget.ClickView(frame: NSRect(x: 10, y: 20 + index * 65, width: 100, height: 30))
            tag.onClick = { calls.append((index, $0)) }
            document.addSubview(tag)
        }
        for index in [0, 2, 1, 3] {
            scroll.contentView.scroll(to: NSPoint(x: 0, y: 20 + index * 65))
            let point = NSPoint(x: 30, y: 15)
            let hit = try XCTUnwrap(scroll.hitTest(point) as? FavoriteClickTarget.ClickView)
            for count in [1, 2] {
                let event = try XCTUnwrap(NSEvent.mouseEvent(with: .leftMouseDown, location: point,
                    modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
                    eventNumber: 0, clickCount: count, pressure: 1))
                hit.mouseDown(with: event)
                XCTAssertEqual(calls.last?.0, index)
                XCTAssertEqual(calls.last?.1, count)
            }
        }
        XCTAssertEqual(calls.count, 8)
    }
}
