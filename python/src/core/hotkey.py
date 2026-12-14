from __future__ import annotations

import logging
import sys
from dataclasses import dataclass
from typing import Optional

from PyQt6.QtCore import QObject, pyqtSignal


logger = logging.getLogger(__name__)


def _is_macos_process_trusted() -> Optional[bool]:
    """Return whether the current process is trusted for Accessibility on macOS.

    When the app is not trusted, starting pynput's global keyboard listener can
    crash the process on some macOS versions. We prefer to fail fast and ask the
    user to grant permissions instead of risking a hard crash.
    """
    if sys.platform != "darwin":
        return None

    try:
        from HIServices import AXIsProcessTrusted
    except Exception:
        logger.exception("Unable to load the macOS Accessibility trust API")
        return None

    try:
        return bool(AXIsProcessTrusted())
    except Exception:
        logger.exception("Unable to check macOS Accessibility permission")
        return None


def _macos_keyboard_event_mask(default_events: int) -> int:
    """Exclude system/media events that require AppKit handling on macOS."""
    from Quartz import CGEventMaskBit, NSSystemDefined

    return default_events & ~CGEventMaskBit(NSSystemDefined)


@dataclass
class HotkeyRegistrationResult:
    """Represents the outcome of attempting to register the hotkey."""
    success: bool
    error: Optional[str] = None
    normalized_shortcut: Optional[str] = None


class GlobalHotkey(QObject):
    """Registers a system-wide hotkey using pynput and emits on activation."""

    triggered = pyqtSignal()

    def __init__(self, shortcut: str, parent: Optional[QObject] = None) -> None:
        super().__init__(parent)
        self._shortcut = shortcut
        self._listener = None
        self._normalized_shortcut: Optional[str] = None

    def _normalize_shortcut(self, shortcut: str) -> str:
        """Translate config shortcut into pynput format."""
        mapping = {
            "ctrl": "<ctrl>",
            "control": "<ctrl>",
            "alt": "<alt>",
            "option": "<alt>",
            "shift": "<shift>",
            "cmd": "<cmd>",
            "command": "<cmd>",
            "super": "<cmd>",
            "win": "<cmd>",
        }
        normalized = []
        for section in shortcut.split("+"):
            clean = section.strip().lower()
            if not clean:
                continue
            normalized.append(mapping.get(clean, clean))
        return "+".join(normalized)

    def register(self) -> HotkeyRegistrationResult:
        """Register the hotkey globally."""
        normalized = self._normalize_shortcut(self._shortcut)
        self._normalized_shortcut = normalized
        if not normalized:
            return HotkeyRegistrationResult(
                False,
                "Empty shortcut definition",
                normalized_shortcut=normalized,
            )

        trusted = _is_macos_process_trusted()
        if trusted is False:
            logger.warning(
                "macOS Accessibility permission missing; continuing with "
                "the input-monitoring-only global hotkey listener"
            )

        try:
            from pynput import keyboard
        except Exception as exc:  # pragma: no cover - import failure is logged
            return HotkeyRegistrationResult(
                False,
                f"Unable to import pynput: {exc}",
                normalized_shortcut=normalized,
            )

        class _PatchedGlobalHotKeys(keyboard.GlobalHotKeys):
            # Work around older darwin backends that may call `_on_press/_on_release`
            # without the `injected` argument (observed as TypeError in logs).
            def _on_press(self, key, injected=None):  # type: ignore[override]
                return super()._on_press(key, bool(injected))

            def _on_release(self, key, injected=None):  # type: ignore[override]
                return super()._on_release(key, bool(injected))

        if sys.platform == "darwin":
            try:
                _PatchedGlobalHotKeys._EVENTS = _macos_keyboard_event_mask(
                    keyboard.Listener._EVENTS
                )
            except Exception as exc:
                return HotkeyRegistrationResult(
                    False,
                    f"Unable to configure safe macOS keyboard events: {exc}",
                    normalized_shortcut=normalized,
                )

        try:
            self._listener = _PatchedGlobalHotKeys(
                {normalized: self.triggered.emit}
            )
            self._listener.start()
        except Exception as exc:  # pragma: no cover - runtime error
            return HotkeyRegistrationResult(
                False,
                f"Unable to register hotkey: {exc}",
                normalized_shortcut=normalized,
            )

        return HotkeyRegistrationResult(True, normalized_shortcut=normalized)

    def is_listening(self) -> bool:
        listener = self._listener
        if listener is None:
            return False

        try:
            return bool(listener.running)
        except Exception:
            thread = getattr(listener, "_thread", None)
            return bool(thread is not None and thread.is_alive())

    def ensure_registered(self) -> HotkeyRegistrationResult:
        if self.is_listening():
            return HotkeyRegistrationResult(
                True,
                normalized_shortcut=self._normalized_shortcut,
            )

        self.unregister()
        return self.register()

    def unregister(self) -> None:
        """Stop listening for the hotkey."""
        if self._listener is not None:
            self._listener.stop()
            self._listener = None
