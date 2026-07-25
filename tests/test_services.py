from core.database.db import DB
from core.database.models import ClipboardItem
from core.repositories.sqlite import SQLiteRepositories
from core.services.container import build_service_container
from core.services.history import ClipboardHistoryService
from core.services.mfa import MFAService
from core.services.sensitive import SensitiveContentService
from core.services.settings import SettingsService


def _build_repositories(tmp_path, monkeypatch) -> tuple[DB, SQLiteRepositories]:
    db_path = tmp_path / "services.db"
    monkeypatch.setenv("CLIP_PANEL_DB_PATH", str(db_path))
    db = DB()
    return db, SQLiteRepositories.from_db(db)


def test_settings_service_owns_typed_defaults_and_persistence(
    tmp_path,
    monkeypatch,
):
    db, repositories = _build_repositories(tmp_path, monkeypatch)
    try:
        service = SettingsService(repositories.settings)

        assert service.max_items is None
        assert service.paste_on_enter is True
        assert service.shift_enter_plain is True
        assert service.window_pinned is True
        assert service.is_feature_enabled("calculator") is False

        service.max_items = 250
        service.paste_on_enter = False
        service.window_pinned = False

        assert service.max_items == 250
        assert service.paste_on_enter is False
        assert service.window_pinned is False
    finally:
        db.close()


def test_history_service_preserves_dedup_order_and_limit(
    tmp_path,
    monkeypatch,
):
    db, repositories = _build_repositories(tmp_path, monkeypatch)
    try:
        service = ClipboardHistoryService(
            repositories.clipboard,
            repositories.favorites,
            max_items=2,
        )
        alpha, alpha_created = service.record(
            ClipboardItem(content="alpha", content_type="text")
        )
        beta, beta_created = service.record(
            ClipboardItem(content="beta", content_type="text")
        )

        duplicate, duplicate_created = service.record(
            ClipboardItem(content="alpha", content_type="text")
        )

        assert alpha_created is True
        assert beta_created is True
        assert duplicate_created is False
        assert duplicate.id == alpha.id
        assert [item.content for item in service.items] == ["alpha", "beta"]

        service.record(ClipboardItem(content="gamma", content_type="text"))

        assert [item.content for item in service.items] == ["gamma", "alpha"]
        assert repositories.clipboard.count() == 2
    finally:
        db.close()


def test_history_service_only_prepares_new_items(tmp_path, monkeypatch):
    db, repositories = _build_repositories(tmp_path, monkeypatch)
    try:
        service = ClipboardHistoryService(
            repositories.clipboard,
            repositories.favorites,
            max_items=10,
        )
        prepared = []

        service.record(
            ClipboardItem(content="same", content_type="text"),
            prepare_new=lambda item: prepared.append(item.content),
        )
        service.record(
            ClipboardItem(content="same", content_type="text"),
            prepare_new=lambda item: prepared.append(item.content),
        )

        assert prepared == ["same"]
    finally:
        db.close()


def test_history_service_never_trims_pinned_item(tmp_path, monkeypatch):
    db, repositories = _build_repositories(tmp_path, monkeypatch)
    try:
        service = ClipboardHistoryService(
            repositories.clipboard,
            repositories.favorites,
            max_items=2,
        )
        pinned, _ = service.record(
            ClipboardItem(content="keep", content_type="text", pinned=True)
        )
        service.record(ClipboardItem(content="old", content_type="text"))
        service.record(ClipboardItem(content="new", content_type="text"))

        assert pinned.id in {item.id for item in service.items}
        assert [item.content for item in service.items] == ["new", "keep"]
    finally:
        db.close()


def test_sensitive_service_normalizes_at_settings_entry(
    tmp_path,
    monkeypatch,
):
    db, repositories = _build_repositories(tmp_path, monkeypatch)
    try:
        settings = SettingsService(repositories.settings)
        service = SensitiveContentService(settings)
        service.save_settings(
            keywords=[" token ", "", "PASSWORD"],
            panel_hidden=True,
            indicator_enabled=False,
            indicator_corner="top-left",
        )

        hidden = ClipboardItem(
            content="contains Token value",
            content_type="text",
        )
        image = ClipboardItem(
            content="contains Token value",
            content_type="image",
        )

        assert service.keywords == ["token", "PASSWORD"]
        assert service.is_panel_hidden(hidden) is True
        assert service.is_panel_hidden(image) is False
        assert service.indicator_enabled is False
        assert service.indicator_corner == "top-left"
    finally:
        db.close()


def test_mfa_service_uses_injected_repository(tmp_path, monkeypatch):
    db, repositories = _build_repositories(tmp_path, monkeypatch)
    try:
        service = MFAService(repositories.mfa)
        created = service.add_secret(
            "github",
            "JBSWY3DPEHPK3PXP",
            "GitHub",
        )

        assert created is not None
        assert created.name == "github"
        assert [code.name for code in service.get_all_codes()] == ["github"]

        service.delete_secret(created.id)
        assert service.get_all_codes() == []
    finally:
        db.close()


def test_service_container_reuses_one_database(tmp_path, monkeypatch):
    db, repositories = _build_repositories(tmp_path, monkeypatch)
    try:
        services = build_service_container(
            db,
            max_items=100,
            repositories=repositories,
        )

        assert services.db is db
        assert services.repositories is repositories
        assert services.history.clipboard_repository.db is db
        assert services.history.favorite_repository.db is db
        assert services.settings.repository.db is db
        assert services.mfa.repository.db is db
    finally:
        db.close()


def test_service_container_uses_persisted_history_limit(
    tmp_path,
    monkeypatch,
):
    db, repositories = _build_repositories(tmp_path, monkeypatch)
    try:
        settings = SettingsService(repositories.settings)
        settings.max_items = 37

        services = build_service_container(
            db,
            repositories=repositories,
        )

        assert services.history.max_items == 37
    finally:
        db.close()
