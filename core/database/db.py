import json
import logging
import os
import shutil
import sqlite3
import sys
import threading
from datetime import datetime
from pathlib import Path
from typing import List, Optional

from core.database.models import ClipboardItem, TwoFactorSecret

logger = logging.getLogger(__name__)

APP_NAME = "DevBox"
DB_FILENAME = "devbox.db"
# Data-directory names used by previous builds; kept so existing user data is
# migrated to the current location on first launch.
LEGACY_APP_NAMES = ("clip-panel",)


def _platform_data_dir(app_name: str) -> Path:
    home = Path.home()
    if sys.platform == "darwin":
        return home / "Library" / "Application Support" / app_name
    if sys.platform.startswith("win"):
        appdata = os.environ.get("APPDATA")
        return Path(appdata) / app_name if appdata else home / app_name

    state_home = os.environ.get("XDG_STATE_HOME")
    if state_home:
        return Path(state_home) / app_name
    return home / ".local" / "state" / app_name


def _resolve_data_dir() -> Path:
    custom_dir = os.environ.get("CLIP_PANEL_DATA_DIR")
    if custom_dir:
        return Path(custom_dir).expanduser()
    return _platform_data_dir(APP_NAME)


def _resolve_instance_db_path() -> Path:
    if getattr(sys, "frozen", False):
        app_root = Path(sys.executable).resolve().parents[2]
    else:
        app_root = Path(__file__).resolve().parents[2]
    return app_root.parent / "instance" / DB_FILENAME


def _resolve_legacy_db_paths() -> List[Path]:
    paths = [_platform_data_dir(name) / DB_FILENAME for name in LEGACY_APP_NAMES]
    paths.append(_resolve_instance_db_path())
    return paths


class DB:
    def __init__(self):
        custom_db_path = os.environ.get("CLIP_PANEL_DB_PATH")
        if custom_db_path:
            db_path = Path(custom_db_path).expanduser()
            db_path.parent.mkdir(parents=True, exist_ok=True)
        else:
            data_dir = _resolve_data_dir()
            data_dir.mkdir(parents=True, exist_ok=True)
            db_path = data_dir / DB_FILENAME
            if not db_path.exists():
                self._migrate_legacy_db(db_path)

        self.db_path = str(db_path)
        self._lock = threading.RLock()
        self._conn = sqlite3.connect(self.db_path, check_same_thread=False)

        self._init_db()

    @staticmethod
    def _migrate_legacy_db(target: Path) -> None:
        for legacy_path in _resolve_legacy_db_paths():
            if legacy_path.exists():
                try:
                    shutil.copy2(legacy_path, target)
                except OSError:
                    continue
                return

    def close(self) -> None:
        with self._lock:
            try:
                self._conn.close()
            except Exception:
                pass

    @staticmethod
    def _encode_content(item) -> str:
        """Return the content to persist, encrypting it for sensitive items."""
        if getattr(item, "encrypted", False):
            from core.security import crypto

            return crypto.encrypt(item.content or "")
        return item.content

    @staticmethod
    def _decode_content(content, encrypted) -> str:
        if encrypted:
            from core.security import crypto

            try:
                return crypto.decrypt(content or "")
            except Exception:
                logger.exception("Failed to decrypt stored content")
                return ""
        return content

    @staticmethod
    def _ensure_column(conn, table: str, column: str, ddl: str) -> None:
        cols = [r[1] for r in conn.execute(f"PRAGMA table_info({table})").fetchall()]
        if column not in cols:
            conn.execute(f"ALTER TABLE {table} ADD COLUMN {ddl}")

    def _init_db(self):
        with self._lock, self._conn as conn:
            conn.execute("""
                CREATE TABLE IF NOT EXISTS clipboard_items (
                    id INTEGER PRIMARY KEY,
                    content TEXT NOT NULL,
                    content_type TEXT NOT NULL,
                    timestamp TEXT NOT NULL,
                    tags TEXT,
                    pinned INTEGER DEFAULT 0,
                    encrypted INTEGER DEFAULT 0
                );
            """)
            conn.execute("""
                CREATE TABLE IF NOT EXISTS favorite_items (
                    id INTEGER PRIMARY KEY,
                    content TEXT NOT NULL,
                    content_type TEXT NOT NULL,
                    timestamp TEXT NOT NULL,
                    tags TEXT,
                    pinned INTEGER DEFAULT 0,
                    encrypted INTEGER DEFAULT 0
                );
            """)
            conn.execute("""
                CREATE TABLE IF NOT EXISTS two_factor_secrets (
                    id INTEGER PRIMARY KEY,
                    name TEXT NOT NULL,
                    secret TEXT NOT NULL,
                    issuer TEXT,
                    create_at DATETIME DEFAULT CURRENT_TIMESTAMP
                );
            """)
            conn.execute("""
                CREATE TABLE IF NOT EXISTS app_settings (
                    key TEXT PRIMARY KEY,
                    value TEXT NOT NULL
                );
            """)
            # Migrate pre-existing databases that lack the encryption column.
            self._ensure_column(
                conn, "clipboard_items", "encrypted", "encrypted INTEGER DEFAULT 0"
            )
            self._ensure_column(
                conn, "favorite_items", "encrypted", "encrypted INTEGER DEFAULT 0"
            )

    def get_setting(self, key: str) -> Optional[str]:
        with self._lock, self._conn as conn:
            cursor = conn.execute(
                "SELECT value FROM app_settings WHERE key = ?",
                (key,),
            )
            row = cursor.fetchone()
            if not row:
                return None
            return row[0]

    def set_setting(self, key: str, value: str) -> None:
        with self._lock, self._conn as conn:
            conn.execute(
                """
                INSERT INTO app_settings (key, value)
                VALUES (?, ?)
                ON CONFLICT(key) DO UPDATE SET value = excluded.value
                """,
                (key, value),
            )

    def save_item(self, item) -> int:
        stored_content = self._encode_content(item)
        with self._lock, self._conn as conn:
            if item.id is None:
                cursor = conn.execute(
                    """
                    INSERT INTO clipboard_items
                    (content, content_type, timestamp, tags, pinned, encrypted)
                    VALUES (?, ?, ?, ?, ?, ?)
                    """,
                    (
                        stored_content,
                        item.content_type,
                        item.timestamp.isoformat(),
                        json.dumps(item.tags),
                        1 if item.pinned else 0,
                        1 if item.encrypted else 0,
                    ),
                )
                return int(cursor.lastrowid)

            conn.execute(
                """
                INSERT INTO clipboard_items
                (id, content, content_type, timestamp, tags, pinned, encrypted)
                VALUES (?, ?, ?, ?, ?, ?, ?)
                """,
                (
                    item.id,
                    stored_content,
                    item.content_type,
                    item.timestamp.isoformat(),
                    json.dumps(item.tags),
                    1 if item.pinned else 0,
                    1 if item.encrypted else 0,
                ),
            )
            return int(item.id)

    def load_items(self) -> List[ClipboardItem]:
        with self._lock, self._conn as conn:
            cursor = conn.execute("""
                SELECT id, content, content_type, timestamp, tags, pinned, encrypted
                FROM clipboard_items
                ORDER BY CASE WHEN pinned = 1 THEN 0 ELSE 1 END, timestamp DESC
            """)
            items = []
            for row in cursor.fetchall():
                encrypted = bool(row[6])
                items.append(ClipboardItem(
                    id=row[0],
                    content=self._decode_content(row[1], encrypted),
                    content_type=row[2],
                    timestamp=datetime.fromisoformat(row[3]),
                    tags=json.loads(row[4]) if row[4] else [],
                    pinned=bool(row[5]),
                    encrypted=encrypted
                ))
            return items

    def load_codes(self, code_id=None, name=None, issuer=None) -> List[TwoFactorSecret]:
        with self._lock, self._conn as conn:
            query = "SELECT * FROM two_factor_secrets WHERE 1=1"
            params = []

            if code_id is not None:
                query += " AND id = ?"
                params.append(code_id)
            if name is not None:
                query += " AND name LIKE ?"
                params.append(f"%{name}%")
            if issuer is not None:
                query += " AND issuer LIKE ?"
                params.append(f"%{issuer}%")

            query += " ORDER BY name ASC"

            cursor = conn.execute(query, params)
            codes = []
            for row in cursor.fetchall():
                codes.append(TwoFactorSecret(
                    id=row[0],
                    name=row[1],
                    secret=row[2],
                    issuer=row[3]
                ))
            return codes

    def update_item(self, item):
        stored_content = self._encode_content(item)
        with self._lock, self._conn as conn:
            conn.execute("""
                UPDATE clipboard_items 
                SET content=?, content_type=?, timestamp=?, tags=?, pinned=?, encrypted=?
                WHERE id=?
            """, (
                stored_content,
                item.content_type,
                item.timestamp.isoformat(),
                json.dumps(item.tags),
                1 if item.pinned else 0,
                1 if item.encrypted else 0,
                item.id
            ))

    def remove_item(self, item_id):
        with self._lock, self._conn as conn:
            conn.execute("DELETE FROM clipboard_items WHERE id=?", (item_id,))

    def save_favorite(self, item_id, tag):
        with self._lock, self._conn as conn:
            # Copies content verbatim from the source row; if it was encrypted
            # the favorite keeps the ciphertext and the encrypted flag.
            conn.execute("""
                INSERT INTO favorite_items 
                (content, content_type, timestamp, tags, pinned, encrypted)
                select content, content_type, timestamp, ?, pinned, encrypted
                from clipboard_items WHERE id = ?
            """, (
                json.dumps(tag), item_id
            ))

    def load_favorites(self) -> list:
        with self._lock, self._conn as conn:
            cursor = conn.execute("""
                SELECT id, content, content_type, timestamp, tags, pinned, encrypted
                FROM favorite_items
                ORDER BY timestamp DESC
            """)
            items = []
            for row in cursor.fetchall():
                encrypted = bool(row[6])
                items.append(ClipboardItem(
                    id=row[0],
                    content=self._decode_content(row[1], encrypted),
                    content_type=row[2],
                    timestamp=datetime.fromisoformat(row[3]),
                    tags=json.loads(row[4]) if row[4] else [],
                    pinned=bool(row[5]),
                    encrypted=encrypted
                ))
            return items

    def remove_favorite(self, item_id):
        """通过标签删除收藏项"""
        with self._lock, self._conn as conn:
            conn.execute("""
                DELETE FROM favorite_items 
                WHERE id = ?
            """, (item_id,))

    def update_favorite_tag_by_id(self, item_id, new_tag):
        """更新收藏标签"""
        with self._lock, self._conn as conn:
            conn.execute("""
                UPDATE favorite_items
                SET tags = ?
                WHERE id = ?
            """, (json.dumps(new_tag), item_id))

    def save_code(self, code: TwoFactorSecret):
        with self._lock, self._conn as conn:
            conn.execute("""
                INSERT INTO two_factor_secrets
                (name, secret, issuer)
                VALUES (?,?,?)
            """, (
                code.name,
                code.secret,
                code.issuer
            ))

    def add_code(self, name, secret, issuer):
        with self._lock, self._conn as conn:
            conn.execute("""
                INSERT INTO two_factor_secrets
                (name, secret, issuer)
                VALUES (?,?,?)
            """, (
                name,
                secret,
                issuer
            ))

    def remove_code(self, code_id):
        with self._lock, self._conn as conn:
            conn.execute("DELETE FROM two_factor_secrets WHERE id=?", (code_id,))
