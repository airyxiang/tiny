import shutil
from datetime import datetime

import pytest

from core.database.db import DB
from core.database.models import (
    ClipboardItem,
    ImageTextExtraction,
    TwoFactorSecret,
)


@pytest.fixture()
def db(tmp_path, monkeypatch):
    db_path = tmp_path / "devbox.db"
    monkeypatch.setenv("CLIP_PANEL_DB_PATH", str(db_path))
    instance = DB()
    yield instance
    instance.close()


def test_settings_roundtrip(db):
    assert db.get_setting("missing") is None
    db.set_setting("max_items", "250")
    assert db.get_setting("max_items") == "250"
    db.set_setting("max_items", "300")
    assert db.get_setting("max_items") == "300"


def test_save_and_load_items_orders_pinned_first(db):
    first = ClipboardItem(content="alpha", content_type="text")
    second = ClipboardItem(content="beta", content_type="text", pinned=True)
    db.save_item(first)
    db.save_item(second)

    items = db.load_items()
    assert [i.content for i in items] == ["beta", "alpha"]
    assert items[0].pinned is True


def test_update_and_remove_item(db):
    item = ClipboardItem(content="hello", content_type="text")
    item.id = db.save_item(item)

    item.content = "world"
    item.pinned = True
    db.update_item(item)
    reloaded = db.load_items()[0]
    assert reloaded.content == "world"
    assert reloaded.pinned is True

    db.remove_item(item.id)
    assert db.load_items() == []


def test_favorites_lifecycle(db):
    item = ClipboardItem(content="fav-content", content_type="text")
    item.id = db.save_item(item)

    db.save_favorite(item.id, ["work"])
    favorites = db.load_favorites()
    assert len(favorites) == 1
    fav = favorites[0]
    assert fav.content == "fav-content"
    assert fav.tags == ["work"]

    db.update_favorite_tag_by_id(fav.id, ["personal"])
    assert db.load_favorites()[0].tags == ["personal"]

    db.remove_favorite(fav.id)
    assert db.load_favorites() == []


def test_legacy_string_favorite_tag_is_normalized_to_list(db):
    with db._lock, db._conn as conn:
        conn.execute(
            """
            INSERT INTO favorite_items
            (content, content_type, timestamp, tags, pinned, encrypted)
            VALUES ('legacy-favorite', 'text', '2024-01-01T00:00:00',
                    '"legacy"', 0, 0)
            """
        )

    assert db.load_favorites()[0].tags == ["legacy"]


def test_two_factor_codes(db):
    db.add_code("github", "JBSWY3DPEHPK3PXP", "GitHub")
    db.add_code("aws", "JBSWY3DPEHPK3PXP", "AWS")

    all_codes = db.load_codes()
    assert {c.name for c in all_codes} == {"github", "aws"}

    filtered = db.load_codes(name="git")
    assert len(filtered) == 1
    assert filtered[0].name == "github"

    db.remove_code(filtered[0].id)
    assert {c.name for c in db.load_codes()} == {"aws"}


def test_encrypted_item_is_ciphertext_at_rest(tmp_path, monkeypatch):
    from cryptography.fernet import Fernet
    from core.security import crypto

    monkeypatch.setenv("CLIP_PANEL_DB_PATH", str(tmp_path / "devbox.db"))
    monkeypatch.setenv("CLIP_PANEL_ENC_KEY", Fernet.generate_key().decode())
    crypto.reset()

    instance = DB()
    try:
        plaintext = "api_key=SUPER_SECRET_VALUE"
        item = ClipboardItem(content=plaintext, content_type="text", encrypted=True)
        item.id = instance.save_item(item)

        raw = instance._conn.execute(
            "SELECT content, encrypted FROM clipboard_items WHERE id = ?",
            (item.id,),
        ).fetchone()
        assert raw[1] == 1
        assert raw[0] != plaintext  # stored value is ciphertext

        loaded = instance.load_items()[0]
        assert loaded.content == plaintext  # decrypted transparently
        assert loaded.encrypted is True
    finally:
        instance.close()
        crypto.reset()


def test_plaintext_item_unchanged(tmp_path, monkeypatch):
    monkeypatch.setenv("CLIP_PANEL_DB_PATH", str(tmp_path / "devbox.db"))
    instance = DB()
    try:
        item = ClipboardItem(content="not secret", content_type="text")
        item.id = instance.save_item(item)
        raw = instance._conn.execute(
            "SELECT content, encrypted FROM clipboard_items WHERE id = ?",
            (item.id,),
        ).fetchone()
        assert raw == ("not secret", 0)
    finally:
        instance.close()


def test_image_payload_stored_in_blob_table_not_hot_row(db):
    payload = "rawrgba:1:1:4:" + "A" * 64
    item = ClipboardItem(content=payload, content_type="image")
    item.content_hash = "deadbeef"
    item.id = db.save_item(item)

    raw = db._conn.execute(
        "SELECT content FROM clipboard_items WHERE id = ?", (item.id,)
    ).fetchone()
    assert raw[0] == ""  # hot row carries no image bytes

    blob = db._conn.execute(
        "SELECT payload FROM clipboard_blobs WHERE item_id = ?", (item.id,)
    ).fetchone()
    assert blob[0] == payload

    # Lazy load: in-memory content is empty, payload fetched on demand.
    loaded = db.load_items()[0]
    assert loaded.content == ""
    assert loaded.content_type == "image"
    assert loaded.content_hash == "deadbeef"
    assert db.get_image_payload(item.id) == payload


def test_remove_image_item_drops_blob(db):
    item = ClipboardItem(content="base64data", content_type="image")
    item.id = db.save_item(item)
    assert db.get_image_payload(item.id) == "base64data"

    db.remove_item(item.id)
    assert db.get_image_payload(item.id) is None
    assert db.count_items() == 0


def test_image_text_extraction_roundtrip_and_empty_result(db):
    assert db.get_image_text_extraction("image-hash") is None

    updated_at = datetime(2026, 7, 31, 12, 30, 0)
    db.save_image_text_extraction(
        ImageTextExtraction(
            content_hash="image-hash",
            text="first line\n第二行",
            engine="apple-vision",
            engine_version="revision-3",
            updated_at=updated_at,
        )
    )

    stored = db.get_image_text_extraction("image-hash")
    assert stored is not None
    assert stored.text == "first line\n第二行"
    assert stored.engine == "apple-vision"
    assert stored.updated_at == updated_at

    db.save_image_text_extraction(
        ImageTextExtraction(
            content_hash="image-hash",
            text="",
            engine="apple-vision",
            engine_version="revision-3",
            updated_at=updated_at,
        )
    )
    empty = db.get_image_text_extraction("image-hash")
    assert empty is not None
    assert empty.text == ""


def test_image_favorite_keeps_payload_inline(db):
    item = ClipboardItem(content="img-bytes", content_type="image")
    item.id = db.save_item(item)

    db.save_favorite(item.id, ["pic"])
    fav = db.load_favorites()[0]
    assert fav.content_type == "image"
    assert fav.content == "img-bytes"  # self-contained, no blob lookup needed
    assert fav.tags == ["pic"]


def test_feature_flags_defaults_and_override(db):
    from core.clipboard.manager import ClipboardManager
    from core.repositories.sqlite import SQLiteSettingsRepository
    from core.services.settings import SettingsService

    # Construct without __init__ (which needs Qt/clipboard); only settings are used.
    mgr = ClipboardManager.__new__(ClipboardManager)
    mgr.settings_service = SettingsService(SQLiteSettingsRepository(db))

    assert mgr.is_feature_enabled("calculator") is False  # off by default
    assert mgr.is_feature_enabled("mfa") is True
    assert mgr.is_feature_enabled("favorites") is True

    mgr.set_feature_enabled("calculator", True)
    assert mgr.is_feature_enabled("calculator") is True
    mgr.set_feature_enabled("mfa", False)
    assert mgr.is_feature_enabled("mfa") is False


def test_shift_enter_plain_setting_roundtrip(db):
    from core.clipboard.manager import ClipboardManager
    from core.repositories.sqlite import SQLiteSettingsRepository
    from core.services.settings import SettingsService

    mgr = ClipboardManager.__new__(ClipboardManager)
    mgr.settings_service = SettingsService(SQLiteSettingsRepository(db))
    assert mgr.shift_enter_plain is True  # default on

    mgr.set_shift_enter_plain(False)
    assert mgr.shift_enter_plain is False


def test_pagination_limit_offset_and_count(db):
    for n in range(5):
        db.save_item(ClipboardItem(content=f"text-{n}", content_type="text"))

    assert db.count_items() == 5

    first_page = db.load_items(limit=2, offset=0)
    second_page = db.load_items(limit=2, offset=2)
    assert [i.content for i in first_page] == ["text-4", "text-3"]
    assert [i.content for i in second_page] == ["text-2", "text-1"]

    assert len(db.load_items()) == 5  # no limit returns everything


def test_inline_image_migrated_to_blob_on_open(tmp_path, monkeypatch):
    db_path = tmp_path / "devbox.db"
    monkeypatch.setenv("CLIP_PANEL_DB_PATH", str(db_path))
    instance = DB()
    # Simulate a legacy row: image bytes inline in the hot table.
    with instance._lock, instance._conn as conn:
        conn.execute(
            "INSERT INTO clipboard_items "
            "(content, content_type, timestamp, tags, pinned, encrypted) "
            "VALUES (?, 'image', '2024-01-01T00:00:00', '[]', 0, 0)",
            ("legacy-image-bytes",),
        )
    instance.close()

    # Reopening triggers _migrate_image_blobs.
    reopened = DB()
    try:
        row = reopened._conn.execute(
            "SELECT content FROM clipboard_items WHERE content_type='image'"
        ).fetchone()
        assert row[0] == ""
        item = reopened.load_items()[0]
        assert reopened.get_image_payload(item.id) == "legacy-image-bytes"
    finally:
        reopened.close()


def test_legacy_db_is_migrated(tmp_path, monkeypatch):
    legacy_dir = tmp_path / "legacy"
    legacy_dir.mkdir()
    legacy_path = legacy_dir / "devbox.db"
    monkeypatch.setenv("CLIP_PANEL_DB_PATH", str(legacy_path))
    legacy_db = DB()
    legacy_db.set_setting("marker", "from-legacy")
    legacy_db.close()

    target_dir = tmp_path / "current"
    monkeypatch.delenv("CLIP_PANEL_DB_PATH", raising=False)
    monkeypatch.setenv("CLIP_PANEL_DATA_DIR", str(target_dir))

    import core.database.db as db_module

    monkeypatch.setattr(db_module, "_resolve_legacy_db_paths", lambda: [legacy_path])

    new_db = DB()
    try:
        assert new_db.get_setting("marker") == "from-legacy"
    finally:
        new_db.close()
