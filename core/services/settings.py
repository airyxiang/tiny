"""Typed access to application settings."""

import json
from typing import Optional

from app.constants import (
    DEFAULT_FEATURE_FLAGS,
    DEFAULT_PASTE_ON_ENTER,
    DEFAULT_SENSITIVE_CORNER,
    DEFAULT_SENSITIVE_INDICATOR_ENABLED,
    DEFAULT_SENSITIVE_PANEL_HIDDEN,
    DEFAULT_SHIFT_ENTER_PLAIN,
    DEFAULT_WINDOW_PINNED,
    FEATURE_NAMES,
    SENSITIVE_CORNERS,
    SETTING_MAX_ITEMS,
    SETTING_ONBOARDING_SHOWN,
    SETTING_PASTE_ON_ENTER,
    SETTING_SENSITIVE_INDICATOR_CORNER,
    SETTING_SENSITIVE_INDICATOR_ENABLED,
    SETTING_SENSITIVE_KEYWORDS,
    SETTING_SENSITIVE_PANEL_HIDDEN,
    SETTING_SHIFT_ENTER_PLAIN,
    SETTING_SHOW_HOTKEY,
    SETTING_WINDOW_PINNED,
)
from core.repositories.contracts import SettingsRepository


class SettingsService:
    def __init__(self, repository: SettingsRepository):
        self.repository = repository

    @staticmethod
    def _decode_bool(value: Optional[str], default: bool) -> bool:
        if value is None:
            return default
        return value != "0"

    @staticmethod
    def _encode_bool(value: bool) -> str:
        return "1" if value else "0"

    @property
    def max_items(self) -> Optional[int]:
        value = self.repository.get(SETTING_MAX_ITEMS)
        return int(value) if value is not None else None

    @max_items.setter
    def max_items(self, value: int) -> None:
        self.repository.set(SETTING_MAX_ITEMS, str(value))

    @property
    def show_hotkey(self) -> Optional[str]:
        return self.repository.get(SETTING_SHOW_HOTKEY)

    @show_hotkey.setter
    def show_hotkey(self, value: str) -> None:
        self.repository.set(SETTING_SHOW_HOTKEY, value)

    @property
    def onboarding_shown(self) -> bool:
        return self.repository.get(SETTING_ONBOARDING_SHOWN) is not None

    def mark_onboarding_shown(self) -> None:
        self.repository.set(SETTING_ONBOARDING_SHOWN, "1")

    @property
    def sensitive_keywords(self) -> list[str]:
        value = self.repository.get(SETTING_SENSITIVE_KEYWORDS)
        if value is None:
            return []
        data = json.loads(value)
        return [
            item.strip()
            for item in data
            if isinstance(item, str) and item.strip()
        ]

    @sensitive_keywords.setter
    def sensitive_keywords(self, values: list[str]) -> None:
        self.repository.set(
            SETTING_SENSITIVE_KEYWORDS,
            json.dumps(values, ensure_ascii=False),
        )

    @property
    def sensitive_panel_hidden(self) -> bool:
        value = self.repository.get(SETTING_SENSITIVE_PANEL_HIDDEN)
        return self._decode_bool(value, DEFAULT_SENSITIVE_PANEL_HIDDEN)

    @sensitive_panel_hidden.setter
    def sensitive_panel_hidden(self, value: bool) -> None:
        self.repository.set(
            SETTING_SENSITIVE_PANEL_HIDDEN,
            self._encode_bool(value),
        )

    @property
    def sensitive_indicator_enabled(self) -> bool:
        value = self.repository.get(SETTING_SENSITIVE_INDICATOR_ENABLED)
        return self._decode_bool(value, DEFAULT_SENSITIVE_INDICATOR_ENABLED)

    @sensitive_indicator_enabled.setter
    def sensitive_indicator_enabled(self, value: bool) -> None:
        self.repository.set(
            SETTING_SENSITIVE_INDICATOR_ENABLED,
            self._encode_bool(value),
        )

    @property
    def sensitive_indicator_corner(self) -> str:
        value = self.repository.get(SETTING_SENSITIVE_INDICATOR_CORNER)
        if value is None:
            return DEFAULT_SENSITIVE_CORNER
        if value not in SENSITIVE_CORNERS:
            return DEFAULT_SENSITIVE_CORNER
        return value

    @sensitive_indicator_corner.setter
    def sensitive_indicator_corner(self, value: str) -> None:
        if value not in SENSITIVE_CORNERS:
            value = DEFAULT_SENSITIVE_CORNER
        self.repository.set(SETTING_SENSITIVE_INDICATOR_CORNER, value)

    @property
    def paste_on_enter(self) -> bool:
        value = self.repository.get(SETTING_PASTE_ON_ENTER)
        return self._decode_bool(value, DEFAULT_PASTE_ON_ENTER)

    @paste_on_enter.setter
    def paste_on_enter(self, value: bool) -> None:
        self.repository.set(SETTING_PASTE_ON_ENTER, self._encode_bool(value))

    @property
    def shift_enter_plain(self) -> bool:
        value = self.repository.get(SETTING_SHIFT_ENTER_PLAIN)
        return self._decode_bool(value, DEFAULT_SHIFT_ENTER_PLAIN)

    @shift_enter_plain.setter
    def shift_enter_plain(self, value: bool) -> None:
        self.repository.set(SETTING_SHIFT_ENTER_PLAIN, self._encode_bool(value))

    @property
    def window_pinned(self) -> bool:
        value = self.repository.get(SETTING_WINDOW_PINNED)
        return self._decode_bool(value, DEFAULT_WINDOW_PINNED)

    @window_pinned.setter
    def window_pinned(self, value: bool) -> None:
        self.repository.set(SETTING_WINDOW_PINNED, self._encode_bool(value))

    def is_feature_enabled(self, name: str) -> bool:
        if name not in FEATURE_NAMES:
            return False
        value = self.repository.get(f"feature_{name}")
        if value is None:
            return DEFAULT_FEATURE_FLAGS[name]
        return value != "0"

    def set_feature_enabled(self, name: str, enabled: bool) -> None:
        if name not in FEATURE_NAMES:
            return
        self.repository.set(f"feature_{name}", self._encode_bool(enabled))
