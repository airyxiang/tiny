"""macOS-specific NSWindow customization for a floating, non-activating panel.

Lifts the Qt window above fullscreen Spaces and prevents focus theft.
On non-Darwin platforms `configure_floating_panel` is a no-op that returns False.
"""
import logging
import os
import platform
from typing import Optional

logger = logging.getLogger(__name__)

_IS_DARWIN = platform.system() == "Darwin"

if _IS_DARWIN:
    try:
        import objc  # type: ignore
        from AppKit import (  # type: ignore
            NSApplication,
            NSRunningApplication,
            NSWorkspace,
            NSWindowCollectionBehaviorCanJoinAllSpaces,
            NSWindowCollectionBehaviorFullScreenAuxiliary,
            NSWindowCollectionBehaviorStationary,
        )
        # NSStatusWindowLevel = 25; defined here to avoid importing
        # NSStatusBar (which requires a running NSApp).
        NS_STATUS_WINDOW_LEVEL = 25
        # NSNormalWindowLevel = 0 (default level; can be covered by other apps).
        NS_NORMAL_WINDOW_LEVEL = 0
        # NSApplicationActivationPolicyAccessory = 1
        NS_APP_POLICY_ACCESSORY = 1
        # NSApplicationActivateIgnoringOtherApps = 1 << 1 = 2
        NS_APP_ACTIVATE_IGNORING_OTHER_APPS = 1 << 1
        _PYOBJC_AVAILABLE = True
    except Exception:
        logger.exception("pyobjc is unavailable; floating panel features disabled")
        _PYOBJC_AVAILABLE = False
else:
    _PYOBJC_AVAILABLE = False


def _ns_window_from_qt(widget):
    """Return the NSWindow backing a QWidget, or None if not available."""
    # Only the real Cocoa QPA backs winId() with a genuine NSView. Under other
    # platforms (e.g. "offscreen" in tests) the pointer is not an NSView and
    # wrapping it via pyobjc would crash, so bail out early.
    try:
        from PyQt6.QtGui import QGuiApplication

        if QGuiApplication.platformName() != "cocoa":
            return None
    except Exception:
        return None
    view_ptr = int(widget.winId())
    if not view_ptr:
        return None
    try:
        view = objc.objc_object(c_void_p=view_ptr)  # type: ignore[name-defined]
    except Exception:
        logger.exception("Failed to wrap NSView pointer via pyobjc")
        return None
    window = view.window()
    if window is None:
        logger.warning("NSView has no associated NSWindow yet")
    return window


def configure_floating_panel(widget) -> bool:
    """Promote the Qt window to a panel-like NSWindow that:
      - sits above all spaces and fullscreen apps
      - does not hide on app deactivation
      - does not steal focus from other apps when shown

    Must be called after the widget has been shown at least once
    so that its NSWindow exists.
    """
    if not _IS_DARWIN or not _PYOBJC_AVAILABLE:
        return False

    window = _ns_window_from_qt(widget)
    if window is None:
        return False

    try:
        window.setLevel_(NS_STATUS_WINDOW_LEVEL)

        behavior = (
            NSWindowCollectionBehaviorCanJoinAllSpaces
            | NSWindowCollectionBehaviorFullScreenAuxiliary
            | NSWindowCollectionBehaviorStationary
        )
        window.setCollectionBehavior_(behavior)

        window.setHidesOnDeactivate_(False)
        # NOTE: we intentionally do NOT apply NSWindowStyleMaskNonactivatingPanel.
        # The panel needs to fully activate when shown (so the search box's
        # text cursor and key navigation work). We restore focus to the
        # previously-frontmost app on hide instead (capture_frontmost_app /
        # restore_app_focus).
        return True
    except Exception:
        logger.exception("Failed to configure floating panel via pyobjc")
        return False


def set_accessory_activation_policy() -> bool:
    """Switch the running app to NSApplicationActivationPolicyAccessory.

    Must be called *before* QApplication.exec() to suppress the default
    "activate this app at launch" behavior macOS applies to Regular apps.
    Effect: no Dock icon, no menu bar takeover, no Space switch on launch.
    """
    if not _IS_DARWIN or not _PYOBJC_AVAILABLE:
        return False
    try:
        app = NSApplication.sharedApplication()
        app.setActivationPolicy_(NS_APP_POLICY_ACCESSORY)
        return True
    except Exception:
        logger.exception("Failed to set accessory activation policy")
        return False


def activate_window(widget) -> bool:
    """Activate this process and make the widget's native window key.

    A regular/tool NSWindow cannot receive keyboard events while its application
    is inactive. The caller captures the previously-frontmost application before
    invoking this helper so focus can be restored when an item is pasted.
    """
    if not _IS_DARWIN or not _PYOBJC_AVAILABLE:
        return False
    window = _ns_window_from_qt(widget)
    if window is None:
        return False
    try:
        app = NSRunningApplication.currentApplication()
        if app is None:
            return False
        activated = bool(
            app.activateWithOptions_(NS_APP_ACTIVATE_IGNORING_OTHER_APPS)
        )
        sync_native_window_frame(widget)
        window.makeKeyAndOrderFront_(None)
        return activated
    except Exception:
        logger.exception("Failed to activate native application window")
        return False


def sync_native_window_frame(widget) -> bool:
    """Mirror Qt's top-left frame position into the Cocoa window before ordering it."""
    if not _IS_DARWIN or not _PYOBJC_AVAILABLE:
        return False

    window = _ns_window_from_qt(widget)
    if window is None:
        return False

    try:
        from PyQt6.QtGui import QGuiApplication

        screens = QGuiApplication.screens()
        if not screens:
            return False

        virtual_top = min(screen.geometry().top() for screen in screens)
        virtual_bottom = max(
            screen.geometry().top() + screen.geometry().height()
            for screen in screens
        )
        qt_frame = widget.frameGeometry()
        native_frame = window.frame()
        native_height = float(native_frame.size.height)
        native_y = (
            virtual_bottom
            - (qt_frame.top() - virtual_top)
            - native_height
        )
        window.setFrameOrigin_((float(qt_frame.left()), native_y))
        return True
    except Exception:
        logger.exception("Failed to synchronize Qt and Cocoa window frames")
        return False


def raise_window_above_panel(widget, level: Optional[int] = None) -> bool:
    """Lift a window's NSWindow above the floating panel's status level.

    The main panel sits at ``NS_STATUS_WINDOW_LEVEL`` (25); dialogs spawned by
    it default to the normal window level (0) and would otherwise render *below*
    the panel. Bumping the dialog one level higher keeps it visible and clickable.
    """
    if not _IS_DARWIN or not _PYOBJC_AVAILABLE:
        return False
    window = _ns_window_from_qt(widget)
    if window is None:
        return False
    target_level = NS_STATUS_WINDOW_LEVEL + 1 if level is None else level
    try:
        window.setLevel_(target_level)
        window.orderFront_(None)
        return True
    except Exception:
        logger.exception("Failed to raise window above panel via pyobjc")
        return False


def set_window_level_pinned(widget, pinned: bool) -> bool:
    """Toggle a window's always-on-top behaviour without recreating it.

    Pinned -> NSStatusWindowLevel (floats above normal windows); unpinned ->
    NSNormalWindowLevel (other apps' windows can cover it). Changing the NSWindow
    level in place avoids the native-window rebuild (and visible flicker) that
    toggling Qt's WindowStaysOnTopHint causes on macOS.
    """
    if not _IS_DARWIN or not _PYOBJC_AVAILABLE:
        return False
    window = _ns_window_from_qt(widget)
    if window is None:
        return False
    try:
        window.setLevel_(
            NS_STATUS_WINDOW_LEVEL if pinned else NS_NORMAL_WINDOW_LEVEL
        )
        return True
    except Exception:
        logger.exception("Failed to set window pin level via pyobjc")
        return False


def capture_frontmost_app():
    """Return the currently frontmost application, or None.

    Captured right before our panel takes key focus so we can hand focus back to
    the user's original app when pasting. The returned object is an
    NSRunningApplication; callers should treat it as an opaque token.
    """
    if not _IS_DARWIN or not _PYOBJC_AVAILABLE:
        return None
    try:
        app = NSWorkspace.sharedWorkspace().frontmostApplication()
        # Don't capture ourselves (e.g. when the panel was already frontmost).
        if app is not None and app.processIdentifier() == os.getpid():
            return None
        return app
    except Exception:
        logger.exception("Failed to capture frontmost application")
        return None


def restore_app_focus(app) -> bool:
    """Reactivate a previously captured frontmost application.

    Used before sending a synthetic paste keystroke so the paste lands in the
    user's original app rather than nowhere.
    """
    if app is None or not _IS_DARWIN or not _PYOBJC_AVAILABLE:
        return False
    try:
        return bool(app.activateWithOptions_(NS_APP_ACTIVATE_IGNORING_OTHER_APPS))
    except Exception:
        logger.exception("Failed to restore application focus")
        return False


def install_command_q_hold_filter(app, on_press, on_release) -> bool:
    """Intercept macOS Command+Q before Cocoa turns it into a close request."""
    if not _IS_DARWIN or not _PYOBJC_AVAILABLE:
        return False

    from PyQt6.QtCore import QAbstractNativeEventFilter

    class _CommandQHoldFilter(QAbstractNativeEventFilter):
        _KEY_DOWN = 10
        _KEY_UP = 11
        _COMMAND_FLAG = 1 << 20
        _COMMAND_KEY = 55
        _Q_KEY = 12

        def __init__(self):
            super().__init__()
            self._tracking = False

        def nativeEventFilter(self, event_type, message):
            normalized_type = (
                event_type.encode()
                if isinstance(event_type, str)
                else bytes(event_type)
            )
            if normalized_type != b"mac_generic_NSEvent":
                return False, 0

            try:
                event = objc.objc_object(c_void_p=int(message))
                event_kind = int(event.type())
                if event_kind not in (self._KEY_DOWN, self._KEY_UP):
                    return False, 0
                key_code = int(event.keyCode())

                if (
                    event_kind == self._KEY_DOWN
                    and key_code == self._Q_KEY
                    and int(event.modifierFlags()) & self._COMMAND_FLAG
                ):
                    if not self._tracking:
                        self._tracking = True
                        on_press()
                    return True, 0

                if (
                    event_kind == self._KEY_UP
                    and self._tracking
                    and key_code in (self._Q_KEY, self._COMMAND_KEY)
                ):
                    self._tracking = False
                    on_release()
                    return True, 0
            except Exception:
                logger.exception("Command+Q native event filter failed")

            return False, 0

    event_filter = _CommandQHoldFilter()
    app.installNativeEventFilter(event_filter)
    # Keep the filter alive for the lifetime of the QApplication.
    app._command_q_hold_filter = event_filter
    return True


def install_dialog_raiser(app) -> bool:
    """Install an app-wide filter that lifts modal dialogs above the panel.

    Installing the filter on the QApplication object means it observes events
    for every object in the app, so it covers ``DiffDialog``, the inline
    settings/MFA dialogs, ``QInputDialog`` and every ``QMessageBox`` (including
    the static helpers) without having to subclass each one.
    """
    if not _IS_DARWIN or not _PYOBJC_AVAILABLE:
        return False

    from PyQt6.QtCore import QEvent, QObject, QTimer
    from PyQt6.QtWidgets import QDialog

    class _DialogRaiser(QObject):
        def eventFilter(self, obj, event):
            try:
                if event.type() == QEvent.Type.Show and isinstance(obj, QDialog):
                    # Defer until the native NSWindow exists and is ordered in.
                    QTimer.singleShot(0, lambda d=obj: raise_window_above_panel(d))
            except Exception:
                logger.exception("DialogRaiser event filter failed")
            return False

    raiser = _DialogRaiser(app)
    app.installEventFilter(raiser)
    # Keep a reference on the app so the filter is not garbage-collected.
    app._dialog_raiser = raiser
    return True


def is_supported() -> bool:
    return _IS_DARWIN and _PYOBJC_AVAILABLE
