from datetime import datetime

import pyotp

from core.database.models import ClipboardItem, TwoFactorSecret


def test_clipboard_item_defaults():
    item = ClipboardItem(content="x", content_type="text")
    assert item.id is None
    assert item.tags == []
    assert item.pinned is False
    assert isinstance(item.timestamp, datetime)


def test_clipboard_item_to_dict_roundtrip():
    ts = datetime(2024, 1, 2, 3, 4, 5)
    item = ClipboardItem(
        id=7,
        content="hello",
        content_type="text",
        timestamp=ts,
        tags=["a", "b"],
        pinned=True,
    )
    data = item.to_dict()
    assert data == {
        "id": 7,
        "content": "hello",
        "content_type": "text",
        "timestamp": ts.isoformat(),
        "tags": ["a", "b"],
        "pinned": True,
        "encrypted": False,
        "content_hash": None,
    }


def test_two_factor_secret_code_matches_pyotp():
    secret = "JBSWY3DPEHPK3PXP"
    code = TwoFactorSecret(id=1, name="demo", secret=secret, issuer=None)
    assert code.code == pyotp.TOTP(secret).now()
    assert len(code.code) == 6
