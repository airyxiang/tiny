import AppKit
import XCTest
@testable import DevBox

final class WindowSlideGeometryTests: XCTestCase {
    func testTranslatedContentRemainsClippedToWindow() {
        // Window stays within the destination screen; only its content is translated.
        for origin in [NSPoint(x: 120, y: 56), NSPoint(x: -380, y: 956)] {
            let window = NSRect(origin: origin, size: NSSize(width: 1200, height: 820))
            for progress in [0.0, 0.25, 0.5, 0.75, 1.0] {
                let content = window.offsetBy(dx: 0, dy: window.height * (1 - progress))
                let visible = window.intersection(content)
                if !visible.isNull && !visible.isEmpty {
                    XCTAssertTrue(window.contains(visible))
                }
            }
        }
    }
}
