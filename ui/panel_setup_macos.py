"""macOS-specific NSWindow customization for a floating, non-activating panel.

Lifts the Qt window above fullscreen Spaces and prevents focus theft.
On non-Darwin platforms `configure_floating_panel` is a no-op that returns False.
"""
import logging
import platform

logger = logging.getLogger(__name__)

_IS_DARWIN = platform.system() == "Darwin"

if _IS_DARWIN:
    try:
        import objc  # type: ignore
        from AppKit import (  # type: ignore
            NSApp,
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


def make_key_window(widget) -> bool:
    """Make the widget's NSWindow the key window WITHOUT activating the app.

    Qt's widget.activateWindow() calls [NSApp activateIgnoringOtherApps:YES],
    which steals focus from the frontmost app even when this window is a
    nonactivating panel. This helper avoids that path entirely: it only sends
    -makeKeyWindow to the NSWindow, so the panel can receive keystrokes while
    the previously-frontmost app keeps focus.
    """
    if not _IS_DARWIN or not _PYOBJC_AVAILABLE:
        return False
    window = _ns_window_from_qt(widget)
    if window is None:
        return False
    try:
        window.makeKeyWindow()
        return True
    except Exception:
        logger.exception("Failed to makeKeyWindow via pyobjc")
        return False


def is_supported() -> bool:
    return _IS_DARWIN and _PYOBJC_AVAILABLE
