"""At-rest encryption for sensitive clipboard content.

Uses Fernet (AES-128-CBC + HMAC-SHA256) from the ``cryptography`` package.
The symmetric key is stored in the macOS Keychain via ``keyring`` so it never
sits next to the database file. Resolution order for the key:

1. ``CLIP_PANEL_ENC_KEY`` environment variable (tests / power users)
2. macOS Keychain (service ``DevBox``)
3. A ``0600`` file in the data directory (fallback when keyring is unavailable)

If none exist a fresh key is generated and persisted (keyring first, file
otherwise). All heavy imports are lazy so the rest of the app keeps working
even when the optional crypto dependencies are missing.
"""
import logging
import os
from pathlib import Path
from typing import Optional

logger = logging.getLogger(__name__)

SERVICE = "DevBox"
KEY_NAME = "clipboard-encryption-key"
_ENV_KEY = "CLIP_PANEL_ENC_KEY"

_fernet = None  # cached Fernet instance


def reset() -> None:
    """Drop the cached cipher. Mainly for tests that swap the key."""
    global _fernet
    _fernet = None


def _key_from_keyring() -> Optional[str]:
    try:
        import keyring

        return keyring.get_password(SERVICE, KEY_NAME)
    except Exception:
        logger.debug("keyring lookup failed", exc_info=True)
        return None


def _store_in_keyring(key: str) -> bool:
    try:
        import keyring

        keyring.set_password(SERVICE, KEY_NAME, key)
        return True
    except Exception:
        logger.debug("keyring store failed", exc_info=True)
        return False


def _fallback_key_path() -> Path:
    from core.database.db import _resolve_data_dir

    return _resolve_data_dir() / "enc.key"


def _get_or_create_key() -> bytes:
    env = os.environ.get(_ENV_KEY)
    if env:
        return env.encode("ascii")

    existing = _key_from_keyring()
    if existing:
        return existing.encode("ascii")

    path = _fallback_key_path()
    if path.exists():
        try:
            data = path.read_bytes().strip()
            if data:
                return data
        except OSError:
            logger.exception("Failed to read fallback key file")

    from cryptography.fernet import Fernet

    key = Fernet.generate_key()
    if not _store_in_keyring(key.decode("ascii")):
        try:
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(key)
            os.chmod(path, 0o600)
            logger.warning(
                "Encryption key stored in file fallback (keyring unavailable): %s",
                path,
            )
        except OSError:
            logger.exception("Failed to persist fallback encryption key")
    return key


def _get_fernet():
    global _fernet
    if _fernet is None:
        from cryptography.fernet import Fernet

        _fernet = Fernet(_get_or_create_key())
    return _fernet


def is_available() -> bool:
    """Whether content can actually be encrypted/decrypted right now."""
    try:
        _get_fernet()
        return True
    except Exception:
        logger.debug("Encryption unavailable", exc_info=True)
        return False


def encrypt(text: str) -> str:
    token = _get_fernet().encrypt((text or "").encode("utf-8"))
    return token.decode("ascii")


def decrypt(token: str) -> str:
    plain = _get_fernet().decrypt((token or "").encode("ascii"))
    return plain.decode("utf-8")
