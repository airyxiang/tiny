"""Clipboard history and favorites business rules."""

import hashlib
from collections.abc import Callable
from datetime import datetime
from typing import Optional

from app.constants import CONTENT_TYPE_IMAGE
from core.database.models import ClipboardItem, ImageTextExtraction
from core.repositories.contracts import ClipboardRepository, FavoriteRepository


class ClipboardHistoryService:
    def __init__(
        self,
        clipboard_repository: ClipboardRepository,
        favorite_repository: FavoriteRepository,
        max_items: int,
    ):
        self.clipboard_repository = clipboard_repository
        self.favorite_repository = favorite_repository
        self.max_items = max_items
        self.items: list[ClipboardItem] = []
        self.favorite_items: list[ClipboardItem] = []
        self.reload()

    @staticmethod
    def hash_content(content: Optional[str]) -> str:
        return hashlib.sha256((content or "").encode("utf-8")).hexdigest()

    def _effective_hash(self, item: ClipboardItem) -> Optional[str]:
        if item.content_hash:
            return item.content_hash
        if item.content_type == CONTENT_TYPE_IMAGE:
            return None
        return self.hash_content(item.content)

    def record(
        self,
        item: ClipboardItem,
        prepare_new: Optional[Callable[[ClipboardItem], None]] = None,
    ) -> tuple[ClipboardItem, bool]:
        item.content_hash = self.hash_content(item.content)
        for existing in self.items:
            if existing.content_type != item.content_type:
                continue
            existing_hash = self._effective_hash(existing)
            if existing_hash is None or existing_hash != item.content_hash:
                continue
            existing.timestamp = datetime.now()
            existing.content_hash = existing_hash
            self.clipboard_repository.update(existing)
            self.items.remove(existing)
            self.items.insert(0, existing)
            return existing, False

        if prepare_new is not None:
            prepare_new(item)
        item.id = self.clipboard_repository.save(item)
        self.items.insert(0, item)
        self._trim_to_limit()
        return item, True

    def reload(self) -> None:
        self.items = self.clipboard_repository.load(limit=self.max_items)
        self.favorite_items = self.favorite_repository.load()

    def load_more(self, count: Optional[int] = None) -> int:
        page_size = count if count is not None else self.max_items
        existing_ids = {item.id for item in self.items}
        more = self.clipboard_repository.load(
            limit=page_size,
            offset=len(self.items),
        )
        added = [item for item in more if item.id not in existing_ids]
        self.items.extend(added)
        return len(added)

    def has_more_items(self) -> bool:
        return self.clipboard_repository.count() > len(self.items)

    def get_image_payload(self, item_id: int) -> Optional[str]:
        return self.clipboard_repository.get_image_payload(item_id)

    def get_image_text_extraction(
        self,
        content_hash: str,
    ) -> Optional[ImageTextExtraction]:
        return self.clipboard_repository.get_image_text_extraction(content_hash)

    def save_image_text_extraction(
        self,
        extraction: ImageTextExtraction,
    ) -> None:
        self.clipboard_repository.save_image_text_extraction(extraction)

    def update(self, item: ClipboardItem) -> None:
        self.clipboard_repository.update(item)

    def remove(self, item_id: int) -> None:
        self.clipboard_repository.remove(item_id)

    def _trim_to_limit(self) -> None:
        while len(self.items) > self.max_items:
            removable_index = None
            for index in range(len(self.items) - 1, -1, -1):
                if not self.items[index].pinned:
                    removable_index = index
                    break
            if removable_index is None:
                return
            removable_item = self.items.pop(removable_index)
            self.clipboard_repository.remove(removable_item.id)

    def set_max_items(self, max_items: int) -> None:
        self.max_items = max_items
        self._trim_to_limit()

    def search(
        self,
        query: str,
        tags: Optional[list[str]] = None,
    ) -> list[ClipboardItem]:
        normalized_query = query.lower()
        results = []
        for item in self.items:
            if normalized_query not in item.content.lower():
                continue
            if tags and not any(tag in item.tags for tag in tags):
                continue
            results.append(item)
        return results

    def pin_item(self, item_id: int) -> None:
        for item in self.items:
            if item.id != item_id:
                continue
            item.pinned = True
            self.clipboard_repository.update(item)
            return

    def touch_item(self, item_id: int) -> Optional[ClipboardItem]:
        for index, item in enumerate(self.items):
            if item.id != item_id:
                continue
            item.timestamp = datetime.now()
            self.clipboard_repository.update(item)
            self.items.pop(index)
            pinned_count = sum(1 for current in self.items if current.pinned)
            if item.pinned:
                self.items.insert(0, item)
            else:
                self.items.insert(pinned_count, item)
            return item
        return None

    def add_favorite(self, item_id: int, tags: list[str]) -> None:
        self.favorite_repository.save_from_clipboard(item_id, tags)
        self.reload()

    def remove_favorite(self, item_id: int) -> None:
        self.favorite_repository.remove(item_id)
        self.reload()

    def update_favorite_tags(self, item_id: int, tags: list[str]) -> None:
        self.favorite_repository.update_tags(item_id, tags)
        self.reload()
