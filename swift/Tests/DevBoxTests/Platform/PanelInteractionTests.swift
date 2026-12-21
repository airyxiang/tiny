import AppKit
import XCTest
@testable import DevBox

@MainActor
final class PanelInteractionTests: XCTestCase {
    private func key(_ code: UInt16, _ flags: NSEvent.ModifierFlags = []) -> NSEvent {
        NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0,
                         windowNumber: 0, context: nil, characters: "\r", charactersIgnoringModifiers: "\r",
                         isARepeat: false, keyCode: code)!
    }

    func testOnlyUnmodifiedReturnAndKeypadEnterSubmit() {
        XCTAssertTrue(DialogReturnKey.accepts(key(36), responder: nil))
        XCTAssertTrue(DialogReturnKey.accepts(key(76, .numericPad), responder: nil))
        XCTAssertFalse(DialogReturnKey.accepts(key(53), responder: nil))
        for modifier: NSEvent.ModifierFlags in [.command, .shift, .control, .option] {
            XCTAssertFalse(DialogReturnKey.accepts(key(36, modifier), responder: nil))
        }
    }

    func testReturnPreservesMultilineEditingAndComposition() {
        let editor = NSTextView(frame: .zero)
        XCTAssertFalse(DialogReturnKey.accepts(key(36), responder: editor))
        editor.isFieldEditor = true
        XCTAssertTrue(DialogReturnKey.accepts(key(36), responder: editor))
        editor.setMarkedText("ni", selectedRange: NSRange(location: 2, length: 0),
                             replacementRange: NSRange(location: NSNotFound, length: 0))
        XCTAssertTrue(editor.hasMarkedText())
        XCTAssertFalse(DialogReturnKey.accepts(key(36), responder: editor))
    }

    func testToggleBringsBackgroundPanelForward() {
        XCTAssertFalse(WindowController.shouldHideOnToggle(visible: true, active: false, key: false, hasSheet: false))
        XCTAssertFalse(WindowController.shouldHideOnToggle(visible: true, active: true, key: false, hasSheet: false))
        XCTAssertFalse(WindowController.shouldHideOnToggle(visible: false, active: true, key: true, hasSheet: false))
        XCTAssertTrue(WindowController.shouldHideOnToggle(visible: true, active: true, key: true, hasSheet: false))
        XCTAssertTrue(WindowController.shouldHideOnToggle(visible: true, active: true, key: false, hasSheet: true))
    }

    func testCancelledAuthenticationLeavesCardLockedAndRetryable() async {
        var accepted = false
        let session = MFASession(authenticate: { accepted })
        let controller = WindowController()
        await controller.unlockMFA(session)
        XCTAssertFalse(session.unlocked)
        XCTAssertFalse(session.authenticating)
        accepted = true
        await controller.unlockMFA(session)
        XCTAssertTrue(session.authorized)
        XCTAssertFalse(session.authenticating)
        session.lock()
    }
}
