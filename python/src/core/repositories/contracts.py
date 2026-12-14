"""Persistence contracts consumed by the service layer."""

from typing import Optional, Protocol

from core.database.models import ClipboardItem, ImageTextExtraction, TwoFactorSecret


class ClipboardRepository(Protocol):
    def save(self, item: ClipboardItem) -> int:
        ...

    def update(self, item: ClipboardItem) -> None:
        ...

    def remove(self, item_id: int) -> None:
        ...

    def load(
        self,
        limit: Optional[int] = None,
        offset: int = 0,
    ) -> list[ClipboardItem]:
        ...

    def count(self) -> int:
        ...

    def get_image_payload(self, item_id: int) -> Optional[str]:
        ...

    def get_image_text_extraction(
        self,
        content_hash: str,
    ) -> Optional[ImageTextExtraction]:
        ...

    def save_image_text_extraction(
        self,
        extraction: ImageTextExtraction,
    ) -> None:
        ...


class FavoriteRepository(Protocol):
    def save_from_clipboard(self, item_id: int, tags: list[str]) -> None:
        ...

    def load(self) -> list[ClipboardItem]:
        ...

    def remove(self, item_id: int) -> None:
        ...

    def update_tags(self, item_id: int, tags: list[str]) -> None:
        ...


class SettingsRepository(Protocol):
    def get(self, key: str) -> Optional[str]:
        ...

    def set(self, key: str, value: str) -> None:
        ...


class MFARepository(Protocol):
    def load(
        self,
        code_id: Optional[int] = None,
        name: Optional[str] = None,
        issuer: Optional[str] = None,
    ) -> list[TwoFactorSecret]:
        ...

    def add(self, name: str, secret: str, issuer: Optional[str]) -> None:
        ...

    def remove(self, code_id: int) -> None:
        ...
