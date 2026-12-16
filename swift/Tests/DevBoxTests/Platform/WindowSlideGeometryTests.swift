import AppKit
import XCTest
@testable import DevBox

final class WindowSlideGeometryTests: XCTestCase {
    @MainActor
    func testMinimalPositionAcrossScreensAndRegularMode() {
        let main = NSRect(x: 0, y: 40, width: 1440, height: 900)
        let left = NSRect(x: -1280, y: 0, width: 1280, height: 800)
        let moved = NSRect(x: -950, y: 125, width: 420, height: 360)
        XCTAssertEqual(WindowController.panelFrame(minimal: true, previous: moved, fallback: main,
                                                   screens: [main, left]), moved)
        XCTAssertEqual(WindowController.panelFrame(minimal: true, previous: moved, fallback: main,
                                                   screens: [main]), NSRect(x: 510, y: 580, width: 420, height: 360))
        XCTAssertEqual(WindowController.panelFrame(minimal: true, previous: moved.offsetBy(dx: 0, dy: 400),
                                                   fallback: main, screens: [main, left]).maxY, left.maxY)
        XCTAssertEqual(WindowController.panelFrame(minimal: false, previous: moved, fallback: left,
                                                   screens: [main, left]), NSRect(x: -1240, y: 0, width: 1200, height: 800))
    }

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
