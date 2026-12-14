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

from core.database.models import ClipboardItem, ImageTextExtraction, TwoFactorSecret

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
        # Keep the legacy instance directory relative to the repository root.
        app_root = Path(__file__).resolve().parents[4]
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
        if item.encrypted:
            from core.security import crypto

            return crypto.encrypt(item.content or "")
        return item.content

    @staticmethod
    def _decode_tags(tags: Optional[str]) -> list[str]:
        if not tags:
            return []
        decoded = json.loads(tags)
        if isinstance(decoded, str):
            return [decoded]
        if isinstance(decoded, list) and all(
            isinstance(tag, str)
            for tag in decoded
        ):
            return decoded
        raise ValueError("Stored tags must be a string or a list of strings")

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
            conn.execute("""
                CREATE TABLE IF NOT EXISTS clipboard_blobs (
                    item_id INTEGER PRIMARY KEY,
                    payload TEXT NOT NULL
                );
            """)
            conn.execute("""
                CREATE TABLE IF NOT EXISTS image_text_extractions (
                    content_hash TEXT PRIMARY KEY,
                    extracted_text TEXT NOT NULL,
                    engine TEXT NOT NULL,
                    engine_version TEXT NOT NULL,
                    updated_at TEXT NOT NULL
                );
            """)
            # Migrate pre-existing databases that lack the newer columns.
            self._ensure_column(
                conn, "clipboard_items", "encrypted", "encrypted INTEGER DEFAULT 0"
            )
            self._ensure_column(
                conn, "favorite_items", "encrypted", "encrypted INTEGER DEFAULT 0"
            )
            self._ensure_column(
                conn, "clipboard_items", "content_hash", "content_hash TEXT"
            )
            self._ensure_column(
                conn, "favorite_items", "content_hash", "content_hash TEXT"
            )
            self._migrate_image_blobs(conn)

    @staticmethod
    def _migrate_image_blobs(conn) -> None:
        """One-time move of inline image payloads into ``clipboard_blobs``.

        Historically image data was stored as a (large) base64/raw string in
        ``clipboard_items.content``, which bloated the hot table and forced every
        image into memory on load. We relocate it to a side table keyed by id and
        blank the main column so lists/searches stay cheap. Pure SQL, so it does
        not pull payloads through Python; safe to re-run (idempotent).
        """
        pending = conn.execute(
            "SELECT COUNT(*) FROM clipboard_items "
            "WHERE content_type='image' AND content <> ''"
        ).fetchone()[0]
        if not pending:
            return
        logger.info("Migrating %d inline image payloads to blob table", pending)
        conn.execute(
            "INSERT OR IGNORE INTO clipboard_blobs (item_id, payload) "
            "SELECT id, content FROM clipboard_items "
            "WHERE content_type='image' AND content <> ''"
        )
        conn.execute(
            "UPDATE clipboard_items SET content='' "
            "WHERE content_type='image' AND content <> ''"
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
        is_image = item.content_type == "image"
        # Image payloads live in the side table; the hot row stores no content.
        stored_content = "" if is_image else self._encode_content(item)
        payload = (item.content or "") if is_image else None
        with self._lock, self._conn as conn:
            if item.id is None:
                cursor = conn.execute(
                    """
                    INSERT INTO clipboard_items
                    (content, content_type, timestamp, tags, pinned, encrypted,
                     content_hash)
                    VALUES (?, ?, ?, ?, ?, ?, ?)
                    """,
                    (
                        stored_content,
                        item.content_type,
                        item.timestamp.isoformat(),
                        json.dumps(item.tags),
                        1 if item.pinned else 0,
                        1 if item.encrypted else 0,
                        item.content_hash,
                    ),
                )
                new_id = int(cursor.lastrowid)
            else:
                conn.execute(
                    """
                    INSERT INTO clipboard_items
                    (id, content, content_type, timestamp, tags, pinned, encrypted,
                     content_hash)
                    VALUES (?, ?, ?, ?, ?, ?, ?, ?)
                    """,
                    (
                        item.id,
                        stored_content,
                        item.content_type,
                        item.timestamp.isoformat(),
                        json.dumps(item.tags),
                        1 if item.pinned else 0,
                        1 if item.encrypted else 0,
                        item.content_hash,
                    ),
                )
                new_id = int(item.id)

            if is_image:
                conn.execute(
                    "INSERT OR REPLACE INTO clipboard_blobs (item_id, payload) "
                    "VALUES (?, ?)",
                    (new_id, payload),
                )
            return new_id

    def load_items(
        self, limit: Optional[int] = None, offset: int = 0
    ) -> List[ClipboardItem]:
        query = """
            SELECT id, content, content_type, timestamp, tags, pinned, encrypted,
                   content_hash
            FROM clipboard_items
            ORDER BY CASE WHEN pinned = 1 THEN 0 ELSE 1 END, timestamp DESC
        """
        params: list = []
        if limit is not None:
            query += " LIMIT ? OFFSET ?"
            params.extend([int(limit), int(offset)])
        with self._lock, self._conn as conn:
            cursor = conn.execute(query, params)
            items = []
            for row in cursor.fetchall():
                encrypted = bool(row[6])
                # Image content is loaded lazily via get_image_payload(); the
                # in-memory item keeps an empty content string.
                content = (
                    "" if row[2] == "image"
                    else self._decode_content(row[1], encrypted)
                )
                items.append(ClipboardItem(
                    id=row[0],
                    content=content,
                    content_type=row[2],
                    timestamp=datetime.fromisoformat(row[3]),
                    tags=self._decode_tags(row[4]),
                    pinned=bool(row[5]),
                    encrypted=encrypted,
                    content_hash=row[7],
                ))
            return items

    def count_items(self) -> int:
        with self._lock, self._conn as conn:
            return int(
                conn.execute("SELECT COUNT(*) FROM clipboard_items").fetchone()[0]
            )

    def get_image_payload(self, item_id) -> Optional[str]:
        """Return the (lazily-loaded) image payload string for an item, if any."""
        with self._lock, self._conn as conn:
            row = conn.execute(
                "SELECT payload FROM clipboard_blobs WHERE item_id = ?",
                (item_id,),
            ).fetchone()
            return row[0] if row else None

    def get_image_text_extraction(
        self,
        content_hash: str,
    ) -> Optional[ImageTextExtraction]:
        if not content_hash:
            return None
        with self._lock, self._conn as conn:
            row = conn.execute(
                """
                SELECT content_hash, extracted_text, engine, engine_version,
                       updated_at
                FROM image_text_extractions
                WHERE content_hash = ?
                """,
                (content_hash,),
            ).fetchone()
        if row is None:
            return None
        return ImageTextExtraction(
            content_hash=row[0],
            text=row[1],
            engine=row[2],
            engine_version=row[3],
            updated_at=datetime.fromisoformat(row[4]),
        )

    def save_image_text_extraction(
        self,
        extraction: ImageTextExtraction,
    ) -> None:
        if not extraction.content_hash:
            raise ValueError("Image text extraction requires a content hash")
        with self._lock, self._conn as conn:
            conn.execute(
                """
                INSERT INTO image_text_extractions
                (content_hash, extracted_text, engine, engine_version, updated_at)
                VALUES (?, ?, ?, ?, ?)
                ON CONFLICT(content_hash) DO UPDATE SET
                    extracted_text = excluded.extracted_text,
                    engine = excluded.engine,
                    engine_version = excluded.engine_version,
                    updated_at = excluded.updated_at
                """,
                (
                    extraction.content_hash,
                    extraction.text,
                    extraction.engine,
                    extraction.engine_version,
                    extraction.updated_at.isoformat(),
                ),
            )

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
        is_image = item.content_type == "image"
        stored_content = "" if is_image else self._encode_content(item)
        with self._lock, self._conn as conn:
            conn.execute("""
                UPDATE clipboard_items 
                SET content=?, content_type=?, timestamp=?, tags=?, pinned=?,
                    encrypted=?, content_hash=?
                WHERE id=?
            """, (
                stored_content,
                item.content_type,
                item.timestamp.isoformat(),
                json.dumps(item.tags),
                1 if item.pinned else 0,
                1 if item.encrypted else 0,
                item.content_hash,
                item.id
            ))
            if is_image and item.content:
                conn.execute(
                    "INSERT OR REPLACE INTO clipboard_blobs (item_id, payload) "
                    "VALUES (?, ?)",
                    (item.id, item.content),
                )

    def remove_item(self, item_id):
        with self._lock, self._conn as conn:
            conn.execute("DELETE FROM clipboard_items WHERE id=?", (item_id,))
            conn.execute("DELETE FROM clipboard_blobs WHERE item_id=?", (item_id,))

    def save_favorite(self, item_id: int, tags: list[str]) -> None:
        with self._lock, self._conn as conn:
            row = conn.execute(
                """
                SELECT content, content_type, timestamp, pinned, encrypted,
                       content_hash
                FROM clipboard_items WHERE id = ?
                """,
                (item_id,),
            ).fetchone()
            if not row:
                return
            content, content_type, timestamp, pinned, encrypted, content_hash = row
            # Favorites store their content inline (they are few and curated).
            # For images, pull the payload out of the blob side table so the
            # favorite remains self-contained.
            if content_type == "image":
                blob = conn.execute(
                    "SELECT payload FROM clipboard_blobs WHERE item_id = ?",
                    (item_id,),
                ).fetchone()
                content = blob[0] if blob else ""
            conn.execute(
                """
                INSERT INTO favorite_items
                (content, content_type, timestamp, tags, pinned, encrypted,
                 content_hash)
                VALUES (?, ?, ?, ?, ?, ?, ?)
                """,
                (
                    content,
                    content_type,
                    timestamp,
                    json.dumps(tags),
                    pinned,
                    encrypted,
                    content_hash,
                ),
            )

    def load_favorites(self) -> list:
        with self._lock, self._conn as conn:
            cursor = conn.execute("""
                SELECT id, content, content_type, timestamp, tags, pinned, encrypted,
                       content_hash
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
                    tags=self._decode_tags(row[4]),
                    pinned=bool(row[5]),
                    encrypted=encrypted,
                    content_hash=row[7],
                ))
            return items

    def remove_favorite(self, item_id):
        """通过标签删除收藏项"""
        with self._lock, self._conn as conn:
            conn.execute("""
                DELETE FROM favorite_items 
                WHERE id = ?
            """, (item_id,))

    def update_favorite_tag_by_id(
        self,
        item_id: int,
        tags: list[str],
    ) -> None:
        """更新收藏标签"""
        with self._lock, self._conn as conn:
            conn.execute("""
                UPDATE favorite_items
                SET tags = ?
                WHERE id = ?
            """, (json.dumps(tags), item_id))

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
