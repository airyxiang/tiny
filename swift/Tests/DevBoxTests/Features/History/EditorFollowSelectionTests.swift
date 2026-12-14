import AppKit
import SwiftUI
import XCTest
@testable import DevBox

@MainActor
final class EditorFollowSelectionTests: XCTestCase {
    private func makeState() throws -> AppState {
        let dir = NSTemporaryDirectory() + "devbox-ui-\(UUID().uuidString)"
        setenv("CLIP_PANEL_DB_PATH", dir + "/devbox.db", 1)
        let state = AppState(database: try Database())
        state.monitor.stop()
        return state
    }

    private func item(_ text: String) -> ClipboardItem {
        ClipboardItem(id: 0, content: text, contentType: .text, timestamp: Date(), tags: [], pinned: false, encrypted: false, contentHash: nil)
    }

    private func pump(_ seconds: TimeInterval = 0.25) {
        RunLoop.main.run(until: Date().addingTimeInterval(seconds))
    }

    private func textViews(in view: NSView) -> [NSTextView] {
        var found: [NSTextView] = []
        if let tv = view as? NSTextView { found.append(tv) }
        for sub in view.subviews { found += textViews(in: sub) }
        return found
    }

    private func hosted<V: View>(_ view: V, size: NSSize) -> (NSHostingView<V>, NSWindow) {
        let host = NSHostingView(rootView: view)
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled], backing: .buffered, defer: false)
        window.contentView = host
        window.orderFront(nil)
        return (host, window)
    }

    func testEditorFollowsHistorySelection() async throws {
        let state = try makeState()
        for text in ["AAA", "BBB", "CCC"] { await state.record(item(text)).value }
        let (host, window) = hosted(CalculatorPanel().environmentObject(state), size: NSSize(width: 900, height: 500))
        defer { window.orderOut(nil) }
        try await Task.sleep(for: .milliseconds(250))

        let texts = state.visibleItems.filter { $0.contentType == .text }
        XCTAssertGreaterThanOrEqual(texts.count, 3)
        state.select(texts[0])
        try await Task.sleep(for: .milliseconds(250))
        XCTAssertEqual(textViews(in: host).first(where: \.isEditable)?.string, texts[0].content)
        state.select(texts[2])
        try await Task.sleep(for: .milliseconds(250))
        XCTAssertEqual(textViews(in: host).first(where: \.isEditable)?.string, texts[2].content)
    }

    func testProgrammaticApplyDoesNotReportUserEdit() {
        var edits = 0
        let (host, window) = hosted(CalcCodeEditor(text: "x", revision: 1, onUserEdit: { _ in edits += 1 }), size: NSSize(width: 400, height: 300))
        defer { window.orderOut(nil) }
        pump()
        host.rootView = CalcCodeEditor(text: "y", revision: 2, onUserEdit: { _ in edits += 1 })
        pump()
        XCTAssertEqual(textViews(in: host).first?.string, "y")
        window.makeFirstResponder(textViews(in: host).first)
        host.rootView = CalcCodeEditor(text: "z", revision: 3, onUserEdit: { _ in edits += 1 })
        pump()
        XCTAssertEqual(textViews(in: host).first?.string, "z")
        XCTAssertEqual(edits, 0)
    }

    /// Regression: the line-number ruler used to paint its gutter over the whole editor, hiding the text.
    func testTextIsNotCoveredByLineNumberGutter() {
        let (host, window) = hosted(CalcCodeEditor(text: "WWWW", revision: 1), size: NSSize(width: 400, height: 300))
        defer { window.orderOut(nil) }
        pump()
        let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds)!
        host.cacheDisplay(in: host.bounds, to: rep)
        let scale = CGFloat(rep.pixelsWide) / host.bounds.width
        let gutter = (host.subviews.compactMap { $0 as? NSScrollView }.first?.verticalRulerView?.ruleThickness ?? 0) * scale
        var bright = 0
        for x in Int(gutter)..<min(rep.pixelsWide, Int(gutter + 80 * scale)) {
            for y in 0..<Int(30 * scale) {
                if let color = rep.colorAt(x: x, y: y), color.brightnessComponent > 0.8 { bright += 1 }
            }
        }
        XCTAssertGreaterThan(bright, 0, "editor text should be drawn to the right of the gutter")
    }
}
