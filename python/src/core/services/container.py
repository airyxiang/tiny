"""Composition container for repositories and application services."""

from dataclasses import dataclass
from typing import Optional

from app.constants import DEFAULT_MAX_ITEMS
from core.database.db import DB
from core.repositories.sqlite import SQLiteRepositories
from core.services.history import ClipboardHistoryService
from core.services.mfa import MFAService
from core.services.sensitive import SensitiveContentService
from core.services.settings import SettingsService


@dataclass(frozen=True)
class ServiceContainer:
    db: DB
    repositories: SQLiteRepositories
    settings: SettingsService
    sensitive: SensitiveContentService
    history: ClipboardHistoryService
    mfa: MFAService


def build_service_container(
    db: DB,
    max_items: Optional[int] = None,
    repositories: Optional[SQLiteRepositories] = None,
) -> ServiceContainer:
    repository_container = (
        repositories
        if repositories is not None
        else SQLiteRepositories.from_db(db)
    )
    settings = SettingsService(repository_container.settings)
    stored_max_items = settings.max_items
    effective_max_items = (
        max_items
        if max_items is not None
        else (
            stored_max_items
            if stored_max_items is not None
            else DEFAULT_MAX_ITEMS
        )
    )
    return ServiceContainer(
        db=db,
        repositories=repository_container,
        settings=settings,
        sensitive=SensitiveContentService(settings),
        history=ClipboardHistoryService(
            repository_container.clipboard,
            repository_container.favorites,
            effective_max_items,
        ),
        mfa=MFAService(repository_container.mfa),
    )
