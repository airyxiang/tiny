"""Sensitive-content policy and typed settings."""

import logging
from collections.abc import Callable
from typing import Optional

from app.constants import SENSITIVE_TEXT_CONTENT_TYPES
from core.database.models import ClipboardItem
from core.security import crypto
from core.services.settings import SettingsService

logger = logging.getLogger(__name__)


class SensitiveContentService:
    def __init__(self, settings: SettingsService):
        self.settings = settings
        self._patterns: list[str] = []
        self.reload()

    def reload(self) -> None:
        try:
            self._patterns = self.settings.sensitive_keywords
        except (TypeError, ValueError):
            logger.warning(
                "Failed to parse sensitive_keywords; resetting to empty"
            )
            self._patterns = []

    @property
    def keywords(self) -> list[str]:
        return list(self._patterns)

    @property
    def panel_hidden(self) -> bool:
        return self.settings.sensitive_panel_hidden

    @property
    def indicator_enabled(self) -> bool:
        return self.settings.sensitive_indicator_enabled

    @property
    def indicator_corner(self) -> str:
        return self.settings.sensitive_indicator_corner

    def save_settings(
        self,
        keywords: list[str],
        panel_hidden: bool,
        indicator_enabled: bool,
        indicator_corner: str,
    ) -> None:
        cleaned = [
            item.strip()
            for item in keywords
            if isinstance(item, str) and item.strip()
        ]
        self.settings.sensitive_keywords = cleaned
        self.settings.sensitive_panel_hidden = panel_hidden
        self.settings.sensitive_indicator_enabled = indicator_enabled
        self.settings.sensitive_indicator_corner = indicator_corner
        self.reload()

    def is_sensitive(self, text: Optional[str]) -> bool:
        if not text or not self._patterns:
            return False
        normalized = text.lower()
        return any(pattern.lower() in normalized for pattern in self._patterns)

    def is_panel_hidden(self, item: ClipboardItem) -> bool:
        if not self.panel_hidden:
            return False
        if item.content_type not in SENSITIVE_TEXT_CONTENT_TYPES:
            return False
        return self.is_sensitive(item.content or "")

    def apply_encryption_flag(self, item: ClipboardItem) -> None:
        should_encrypt = (
            item.content_type in SENSITIVE_TEXT_CONTENT_TYPES
            and self.is_sensitive(item.content or "")
        )
        if should_encrypt and not crypto.is_available():
            logger.warning(
                "Sensitive clipboard item could not be encrypted "
                "(crypto unavailable); storing without encryption."
            )
            item.encrypted = False
            return
        item.encrypted = should_encrypt

    def encrypt_existing(
        self,
        items: list[ClipboardItem],
        update: Callable[[ClipboardItem], None],
    ) -> None:
        if not self._patterns or not crypto.is_available():
            return
        for item in items:
            if item.encrypted:
                continue
            if item.content_type not in SENSITIVE_TEXT_CONTENT_TYPES:
                continue
            if not self.is_sensitive(item.content or ""):
                continue
            item.encrypted = True
            try:
                update(item)
            except Exception:
                logger.exception("Failed to encrypt existing sensitive item")
                item.encrypted = False
