import pytest

from cryptography.fernet import Fernet

from core.security import crypto


@pytest.fixture()
def enc_key(monkeypatch):
    key = Fernet.generate_key().decode()
    monkeypatch.setenv("CLIP_PANEL_ENC_KEY", key)
    crypto.reset()
    yield key
    crypto.reset()


def test_is_available(enc_key):
    assert crypto.is_available() is True


def test_roundtrip(enc_key):
    token = crypto.encrypt("super secret value")
    assert token != "super secret value"
    assert crypto.decrypt(token) == "super secret value"


def test_unicode_roundtrip(enc_key):
    secret = "密码 P@ss-w0rd 🗝"
    assert crypto.decrypt(crypto.encrypt(secret)) == secret


def test_distinct_tokens_for_same_plaintext(enc_key):
    # Fernet embeds a random IV/timestamp, so ciphertexts differ.
    assert crypto.encrypt("repeat") != crypto.encrypt("repeat")


def test_existing_fallback_key_is_used_without_keyring(
    tmp_path,
    monkeypatch,
):
    key_path = tmp_path / "enc.key"
    key_path.write_bytes(Fernet.generate_key())
    monkeypatch.delenv("CLIP_PANEL_ENC_KEY", raising=False)
    monkeypatch.setattr(crypto, "_fallback_key_path", lambda: key_path)

    def fail_if_keyring_is_read():
        raise AssertionError("Keychain must not be read when enc.key exists")

    monkeypatch.setattr(crypto, "_key_from_keyring", fail_if_keyring_is_read)
    crypto.reset()
    try:
        token = crypto.encrypt("fallback-secret")
        assert crypto.decrypt(token) == "fallback-secret"
    finally:
        crypto.reset()
