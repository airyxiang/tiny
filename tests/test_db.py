import shutil

import pytest

from core.database.db import DB
from core.database.models import ClipboardItem, TwoFactorSecret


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
