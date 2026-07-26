from types import SimpleNamespace

import ui.panel_setup_macos as panel_setup


class _RunningApplication:
    def __init__(self, process_id):
        self.process_id = process_id
        self.activation_options = []

    def processIdentifier(self):
        return self.process_id

    def activateWithOptions_(self, options):
        self.activation_options.append(options)
        return True


class _NativeWindow:
    def __init__(self):
        self.make_key_and_order_front_calls = []

    def makeKeyAndOrderFront_(self, sender):
        self.make_key_and_order_front_calls.append(sender)


def _enable_macos_panel(monkeypatch):
    monkeypatch.setattr(panel_setup, "_IS_DARWIN", True)
    monkeypatch.setattr(panel_setup, "_PYOBJC_AVAILABLE", True)


def test_capture_frontmost_app_uses_process_id_without_querying_nsapp(
    monkeypatch,
):
    _enable_macos_panel(monkeypatch)
    frontmost = _RunningApplication(process_id=91)
    workspace = SimpleNamespace(frontmostApplication=lambda: frontmost)
    monkeypatch.setattr(
        panel_setup,
        "NSWorkspace",
        SimpleNamespace(sharedWorkspace=lambda: workspace),
    )
    monkeypatch.setattr(
        panel_setup,
        "os",
        SimpleNamespace(getpid=lambda: 42),
        raising=False,
    )
    assert panel_setup.capture_frontmost_app() is frontmost


def test_capture_frontmost_app_ignores_current_process(monkeypatch):
    _enable_macos_panel(monkeypatch)
    frontmost = _RunningApplication(process_id=42)
    workspace = SimpleNamespace(frontmostApplication=lambda: frontmost)
    monkeypatch.setattr(
        panel_setup,
        "NSWorkspace",
        SimpleNamespace(sharedWorkspace=lambda: workspace),
    )
    monkeypatch.setattr(
        panel_setup,
        "os",
        SimpleNamespace(getpid=lambda: 42),
        raising=False,
    )

    assert panel_setup.capture_frontmost_app() is None


def test_activate_window_activates_process_before_ordering_window(monkeypatch):
    _enable_macos_panel(monkeypatch)
    calls = []
    running_app = _RunningApplication(process_id=42)
    running_app.activateWithOptions_ = lambda options: calls.append(
        ("activate", options)
    ) or True
    native_window = _NativeWindow()
    native_window.makeKeyAndOrderFront_ = lambda sender: calls.append(
        ("make_key", sender)
    )
    monkeypatch.setattr(
        panel_setup,
        "NSRunningApplication",
        SimpleNamespace(currentApplication=lambda: running_app),
    )
    monkeypatch.setattr(
        panel_setup,
        "_ns_window_from_qt",
        lambda _widget: native_window,
    )

    assert panel_setup.activate_window(object()) is True
    assert calls == [
        ("activate", panel_setup.NS_APP_ACTIVATE_IGNORING_OTHER_APPS),
        ("make_key", None),
    ]
