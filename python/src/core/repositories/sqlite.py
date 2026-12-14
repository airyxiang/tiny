"""SQLite repository adapters around the existing database implementation."""

from dataclasses import dataclass
from typing import Optional

from core.database.db import DB
from core.database.models import ClipboardItem, ImageTextExtraction, TwoFactorSecret


class SQLiteClipboardRepository:
    def __init__(self, db: DB):
        self.db = db

    def save(self, item: ClipboardItem) -> int:
        return self.db.save_item(item)

    def update(self, item: ClipboardItem) -> None:
        self.db.update_item(item)

    def remove(self, item_id: int) -> None:
        self.db.remove_item(item_id)

    def load(
        self,
        limit: Optional[int] = None,
        offset: int = 0,
    ) -> list[ClipboardItem]:
        return self.db.load_items(limit=limit, offset=offset)

    def count(self) -> int:
        return self.db.count_items()

    def get_image_payload(self, item_id: int) -> Optional[str]:
        return self.db.get_image_payload(item_id)

    def get_image_text_extraction(
        self,
        content_hash: str,
    ) -> Optional[ImageTextExtraction]:
        return self.db.get_image_text_extraction(content_hash)

    def save_image_text_extraction(
        self,
        extraction: ImageTextExtraction,
    ) -> None:
        self.db.save_image_text_extraction(extraction)


class SQLiteFavoriteRepository:
    def __init__(self, db: DB):
        self.db = db

    def save_from_clipboard(self, item_id: int, tags: list[str]) -> None:
        self.db.save_favorite(item_id, tags)

    def load(self) -> list[ClipboardItem]:
        return self.db.load_favorites()

    def remove(self, item_id: int) -> None:
        self.db.remove_favorite(item_id)

    def update_tags(self, item_id: int, tags: list[str]) -> None:
        self.db.update_favorite_tag_by_id(item_id, tags)


class SQLiteSettingsRepository:
    def __init__(self, db: DB):
        self.db = db

    def get(self, key: str) -> Optional[str]:
        return self.db.get_setting(key)

    def set(self, key: str, value: str) -> None:
        self.db.set_setting(key, value)


class SQLiteMFARepository:
    def __init__(self, db: DB):
        self.db = db

    def load(
        self,
        code_id: Optional[int] = None,
        name: Optional[str] = None,
        issuer: Optional[str] = None,
    ) -> list[TwoFactorSecret]:
        return self.db.load_codes(
            code_id=code_id,
            name=name,
            issuer=issuer,
        )

    def add(self, name: str, secret: str, issuer: Optional[str]) -> None:
        self.db.add_code(name, secret, issuer)

    def remove(self, code_id: int) -> None:
        self.db.remove_code(code_id)


@dataclass(frozen=True)
class SQLiteRepositories:
    clipboard: SQLiteClipboardRepository
    favorites: SQLiteFavoriteRepository
    settings: SQLiteSettingsRepository
    mfa: SQLiteMFARepository

    @classmethod
    def from_db(cls, db: DB) -> "SQLiteRepositories":
        return cls(
            clipboard=SQLiteClipboardRepository(db),
            favorites=SQLiteFavoriteRepository(db),
            settings=SQLiteSettingsRepository(db),
            mfa=SQLiteMFARepository(db),
        )
