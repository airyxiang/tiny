import sys
from types import SimpleNamespace

import pytest

import core.hotkey as hotkey


def test_macos_trust_check_uses_hiservices(monkeypatch):
    monkeypatch.setattr(hotkey.sys, "platform", "darwin")
    monkeypatch.setitem(
        sys.modules,
        "HIServices",
        SimpleNamespace(AXIsProcessTrusted=lambda: True),
    )

    assert hotkey._is_macos_process_trusted() is True


def test_macos_trust_check_returns_unknown_on_failure(monkeypatch):
    def fail_trust_check():
        raise RuntimeError("trust API unavailable")

    monkeypatch.setattr(hotkey.sys, "platform", "darwin")
    monkeypatch.setitem(
        sys.modules,
        "HIServices",
        SimpleNamespace(AXIsProcessTrusted=fail_trust_check),
    )

    assert hotkey._is_macos_process_trusted() is None


@pytest.mark.parametrize("trusted", [True, False])
def test_macos_listener_excludes_system_defined_events(monkeypatch, trusted):
    system_defined = 14
    system_defined_mask = 1 << system_defined

    class FakeListener:
        _EVENTS = 0b111 | system_defined_mask

    class FakeGlobalHotKeys(FakeListener):
        def __init__(self, callbacks):
            self.callbacks = callbacks
            self.started = False

        def start(self):
            self.started = True

    fake_keyboard = SimpleNamespace(
        Listener=FakeListener,
        GlobalHotKeys=FakeGlobalHotKeys,
    )
    monkeypatch.setattr(hotkey.sys, "platform", "darwin")
    monkeypatch.setattr(hotkey, "_is_macos_process_trusted", lambda: trusted)
    monkeypatch.setitem(
        sys.modules,
        "pynput",
        SimpleNamespace(keyboard=fake_keyboard),
    )
    monkeypatch.setitem(
        sys.modules,
        "Quartz",
        SimpleNamespace(
            CGEventMaskBit=lambda event_type: 1 << event_type,
            NSSystemDefined=system_defined,
        ),
    )

    global_hotkey = hotkey.GlobalHotkey("ctrl+alt+cmd+i")
    result = global_hotkey.register()

    assert result.success is True
    assert global_hotkey._listener.started is True
    assert global_hotkey._listener._EVENTS == 0b111
